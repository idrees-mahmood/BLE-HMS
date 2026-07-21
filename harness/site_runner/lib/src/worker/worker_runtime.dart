// harness/site_runner/lib/src/worker/worker_runtime.dart
//
// Child-process dispatch loop. Owned by the worker_main entry point.
// Bridges:
//   incoming IpcMessage stream  →  ActionRegistry / QueryRegistry
//   local TetherStatus stream   →  TetherStatusEvent on `send`
//   SyncEngine event streams    →  EventBatchMsg on `send`
//   ShutdownCmd                 →  closes everything, returns
//
// The streams are passed in (not extracted from SimPhoneNode directly)
// so this class is unit-testable without spawning real BLE. The
// production wiring in worker_main constructs the SimPhoneNode and
// hands its streams in.

library;

import 'dart:async';

import 'package:harness_shared/shared.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';

import '../dispatch/action_registry.dart';
import '../dispatch/query_registry.dart';
import '../dispatch/runtime_facade.dart';
import '../dispatch/v1_action_handlers.dart';
import '../dispatch/v1_query_handlers.dart';
import '../ipc/ipc_messages.dart';

class WorkerRuntime {
  final RuntimeFacade runtime;
  final Stream<TetherStatus> tetherStatusStream;
  final Stream<LocalWriteEvent> localWritesStream;
  final Stream<DataUpdateEvent> dataUpdatesAppliedStream;
  final Stream<DigestAnnouncedEvent> digestAnnouncedStream;
  final String site;
  final Stream<IpcMessage> incoming;
  final void Function(IpcMessage) send;
  final ActionRegistry actionRegistry;
  final QueryRegistry queryRegistry;

  WorkerRuntime({
    required this.runtime,
    required this.tetherStatusStream,
    required this.localWritesStream,
    required this.dataUpdatesAppliedStream,
    required this.digestAnnouncedStream,
    required this.site,
    required this.incoming,
    required this.send,
  })  : actionRegistry = ActionRegistry()..let(registerV1ActionHandlers),
        queryRegistry = QueryRegistry()..let(registerV1QueryHandlers);

  /// Runs the dispatch loop until [incoming] closes or a [ShutdownCmd]
  /// is received. Subscribes to all event sources for the lifetime of
  /// run(); subscriptions are cancelled before return.
  Future<void> run() async {
    final completer = Completer<void>();

    final tetherSub = tetherStatusStream.listen((s) => send(_tetherEvent(s)));
    final lwSub = localWritesStream.listen((w) {
      send(EventBatchMsg(events: [
        {
          'event_type': 'local_write',
          'device_id': runtime.deviceId,
          'role_id': runtime.roleId,
          'site': site,
          'table': w.table,
          'row_id': w.rowId,
          'lamport': w.lamport,
          'wall_time_ms': w.wallTimeMs,
        },
      ]));
    });
    final duSub = dataUpdatesAppliedStream.listen((u) {
      send(EventBatchMsg(events: [
        {
          'event_type': 'data_update_applied',
          'device_id': runtime.deviceId,
          'role_id': runtime.roleId,
          'site': site,
          'table': u.table,
          'row_id': u.rowId,
          'lamport': u.lamport,
          'wall_time_ms': u.wallTimeMs,
          'from_device_id': u.fromDeviceId,
        },
      ]));
    });
    final daSub = digestAnnouncedStream.listen((d) {
      send(EventBatchMsg(events: [
        {
          'event_type': 'digest_announced',
          'device_id': runtime.deviceId,
          'role_id': runtime.roleId,
          'site': site,
          'table': d.table,
          'hash': d.hash,
          'lamport': d.lamport,
          'wall_time_ms': d.wallTimeMs,
        },
      ]));
    });

    final inboundSub = incoming.listen(
      (msg) async {
        switch (msg) {
          case BeginTetherCmd():
            // node.beginTether() is called by worker_main BEFORE the
            // dispatch loop starts (so the first TetherStatusEvent
            // reaches the supervisor reliably). BeginTetherCmd is
            // accepted here only as a defensive no-op for symmetry.
            break;
          case ActionCmd():
            final res = await actionRegistry.dispatch(
              WsActionRequest(
                correlationId: msg.correlationId,
                targetDeviceId: runtime.deviceId,
                kind: msg.kind,
                params: msg.params,
              ),
              runtime,
            );
            send(ActionResp(
              correlationId: res.correlationId,
              ok: res.ok,
              result: res.result,
              errorCode: res.error?.code,
              errorMessage: res.error?.message,
            ));
          case QueryCmd():
            final res = await queryRegistry.dispatch(
              WsQueryRequest(
                correlationId: msg.correlationId,
                targetDeviceId: runtime.deviceId,
                kind: msg.kind,
                params: msg.params,
              ),
              runtime,
            );
            send(QueryResp(
              correlationId: res.correlationId,
              ok: res.ok,
              result: res.result,
              errorCode: res.error?.code,
              errorMessage: res.error?.message,
            ));
          case ShutdownCmd():
            if (!completer.isCompleted) completer.complete();
          // Everything else is supervisor-only or worker-only; ignore
          // defensively.
          case HelloCmd():
          case ReadyResp():
          case TetherStatusEvent():
          case ActionResp():
          case QueryResp():
          case EventBatchMsg():
          case LogLine():
            break;
        }
      },
      onDone: () {
        if (!completer.isCompleted) completer.complete();
      },
    );

    try {
      await completer.future;
    } finally {
      await tetherSub.cancel();
      await lwSub.cancel();
      await duSub.cancel();
      await daSub.cancel();
      await inboundSub.cancel();
    }
  }

  TetherStatusEvent _tetherEvent(TetherStatus s) => switch (s) {
        Tethered(:final deviceId, :final rssi) =>
          TetherStatusEvent(status: 'tethered', peerId: deviceId, rssi: rssi),
        Searching() => const TetherStatusEvent(status: 'searching'),
        Reconnecting() => const TetherStatusEvent(status: 'reconnecting'),
        Disconnected() => const TetherStatusEvent(status: 'disconnected'),
        AdapterOff() => const TetherStatusEvent(status: 'adapter_off'),
        PermissionMissing() =>
          const TetherStatusEvent(status: 'permission_missing'),
        Unsupported() => const TetherStatusEvent(status: 'unsupported'),
        Idle() => const TetherStatusEvent(status: 'idle'),
      };
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
