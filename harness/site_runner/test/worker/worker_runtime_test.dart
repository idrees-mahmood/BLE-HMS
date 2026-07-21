// harness/site_runner/test/worker/worker_runtime_test.dart
//
// Tests the IPC dispatch loop in isolation. Uses a FakeRuntimeFacade
// + FakeSimPhoneNodeStreams to drive WorkerRuntime without spawning
// real BLE. The actual SimPhoneNode wiring is exercised end-to-end
// in the manual hardware smoke.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';
import 'package:harness_site_runner/src/worker/worker_runtime.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';

import '../dispatch/_fakes.dart';

void main() {
  group('WorkerRuntime', () {
    test('forwards ActionCmd to runtime and emits ActionResp', () async {
      final fake = FakeRuntimeFacade();
      final tetherCtrl = StreamController<TetherStatus>.broadcast();
      final lwCtrl = StreamController<LocalWriteEvent>.broadcast();
      final duCtrl = StreamController<DataUpdateEvent>.broadcast();
      final daCtrl = StreamController<DigestAnnouncedEvent>.broadcast();
      addTearDown(tetherCtrl.close);
      addTearDown(lwCtrl.close);
      addTearDown(duCtrl.close);
      addTearDown(daCtrl.close);

      final inCtrl = StreamController<IpcMessage>();
      final out = <IpcMessage>[];
      final runtime = WorkerRuntime(
        runtime: fake,
        tetherStatusStream: tetherCtrl.stream,
        localWritesStream: lwCtrl.stream,
        dataUpdatesAppliedStream: duCtrl.stream,
        digestAnnouncedStream: daCtrl.stream,
        site: 'A',
        incoming: inCtrl.stream,
        send: out.add,
      );
      final done = runtime.run();

      inCtrl.add(const ActionCmd(
        correlationId: 'c-1',
        kind: 'CreatePatient',
        params: {'patient_id': 'P1', 'first_name': 'A'},
      ));
      await Future<void>.delayed(Duration.zero);

      expect(out, hasLength(1));
      final resp = out.single as ActionResp;
      expect(resp.correlationId, 'c-1');
      expect(resp.ok, isTrue);
      expect(resp.result?['row_id'], 'P1');

      await inCtrl.close();
      await done;
    });

    test('Tethered status flows out as TetherStatusEvent', () async {
      final fake = FakeRuntimeFacade();
      final tetherCtrl = StreamController<TetherStatus>.broadcast();
      final lwCtrl = StreamController<LocalWriteEvent>.broadcast();
      final duCtrl = StreamController<DataUpdateEvent>.broadcast();
      final daCtrl = StreamController<DigestAnnouncedEvent>.broadcast();
      addTearDown(lwCtrl.close);
      addTearDown(duCtrl.close);
      addTearDown(daCtrl.close);

      final inCtrl = StreamController<IpcMessage>();
      final out = <IpcMessage>[];
      final runtime = WorkerRuntime(
        runtime: fake,
        tetherStatusStream: tetherCtrl.stream,
        localWritesStream: lwCtrl.stream,
        dataUpdatesAppliedStream: duCtrl.stream,
        digestAnnouncedStream: daCtrl.stream,
        site: 'A',
        incoming: inCtrl.stream,
        send: out.add,
      );
      final done = runtime.run();

      tetherCtrl.add(const Tethered(
        deviceId: 'esp-XX', deviceName: 'ESP', rssi: -55, lastSyncAt: null));
      await Future<void>.delayed(Duration.zero);

      final tethered =
          out.whereType<TetherStatusEvent>().single;
      expect(tethered.status, 'tethered');
      expect(tethered.peerId, 'esp-XX');
      expect(tethered.rssi, -55);

      await tetherCtrl.close();
      await inCtrl.close();
      await done;
    });

    test('local write event arrives as EventBatchMsg', () async {
      final fake = FakeRuntimeFacade();
      final tetherCtrl = StreamController<TetherStatus>.broadcast();
      final lwCtrl = StreamController<LocalWriteEvent>.broadcast();
      final duCtrl = StreamController<DataUpdateEvent>.broadcast();
      final daCtrl = StreamController<DigestAnnouncedEvent>.broadcast();
      addTearDown(tetherCtrl.close);
      addTearDown(duCtrl.close);
      addTearDown(daCtrl.close);

      final inCtrl = StreamController<IpcMessage>();
      final out = <IpcMessage>[];
      final runtime = WorkerRuntime(
        runtime: fake,
        tetherStatusStream: tetherCtrl.stream,
        localWritesStream: lwCtrl.stream,
        dataUpdatesAppliedStream: duCtrl.stream,
        digestAnnouncedStream: daCtrl.stream,
        site: 'A',
        incoming: inCtrl.stream,
        send: out.add,
      );
      final done = runtime.run();

      lwCtrl.add(const LocalWriteEvent(
        table: 'patient', rowId: 'P1', lamport: 1, wallTimeMs: 1234));
      await Future<void>.delayed(Duration.zero);

      final batch = out.whereType<EventBatchMsg>().single;
      expect(batch.events.single['event_type'], 'local_write');
      expect(batch.events.single['device_id'], fake.deviceId);

      await lwCtrl.close();
      await inCtrl.close();
      await done;
    });

    test('ShutdownCmd causes run() future to complete cleanly', () async {
      final fake = FakeRuntimeFacade();
      final tetherCtrl = StreamController<TetherStatus>.broadcast();
      final lwCtrl = StreamController<LocalWriteEvent>.broadcast();
      final duCtrl = StreamController<DataUpdateEvent>.broadcast();
      final daCtrl = StreamController<DigestAnnouncedEvent>.broadcast();
      addTearDown(tetherCtrl.close);
      addTearDown(lwCtrl.close);
      addTearDown(duCtrl.close);
      addTearDown(daCtrl.close);

      final inCtrl = StreamController<IpcMessage>();
      final out = <IpcMessage>[];
      final runtime = WorkerRuntime(
        runtime: fake,
        tetherStatusStream: tetherCtrl.stream,
        localWritesStream: lwCtrl.stream,
        dataUpdatesAppliedStream: duCtrl.stream,
        digestAnnouncedStream: daCtrl.stream,
        site: 'A',
        incoming: inCtrl.stream,
        send: out.add,
      );
      final done = runtime.run();

      inCtrl.add(const ShutdownCmd());
      await done.timeout(const Duration(seconds: 1));
      // No assertion needed — completing without timing out is the test.
    });
  });
}
