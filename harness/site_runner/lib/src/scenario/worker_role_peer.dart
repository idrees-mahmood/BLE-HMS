// harness/site_runner/lib/src/scenario/worker_role_peer.dart
library;

import 'dart:async';

import '../dispatch/runtime_facade.dart';
import '../ipc/ipc_messages.dart';
import '../worker/worker_handle.dart';
import '../worker/worker_runtime_facade.dart';
import 'role_peer.dart';

class WorkerRolePeer implements RolePeer {
  @override
  final String deviceId;
  @override
  final int roleId;
  final WorkerHandle handle;

  late final WorkerRuntimeFacade _runtime;
  final StreamController<Map<String, Object?>> _eventCtrl =
      StreamController<Map<String, Object?>>.broadcast();
  late final StreamSubscription<EventBatchMsg> _batchSub;

  WorkerRolePeer({
    required this.deviceId,
    required this.roleId,
    required this.handle,
  }) {
    _runtime = WorkerRuntimeFacade(
      roleId: roleId,
      deviceId: deviceId,
      handle: handle,
    );
    _batchSub = handle.eventBatches.listen((batch) {
      for (final e in batch.events) {
        _eventCtrl.add(e);
      }
    });
  }

  @override
  RuntimeFacade get runtime => _runtime;
  @override
  Stream<TetherStatusEvent> get tetherEvents => handle.tetherEvents;
  @override
  Stream<Map<String, Object?>> get eventStream => _eventCtrl.stream;

  @override
  Future<void> beginTether() async {
    // Worker_main kicks beginTether automatically after sending Ready,
    // so this is a no-op for V1. Method exists for interface parity.
  }

  @override
  Future<void> stop() async {
    await _batchSub.cancel();
    if (!_eventCtrl.isClosed) await _eventCtrl.close();
    await handle.shutdown();
  }
}
