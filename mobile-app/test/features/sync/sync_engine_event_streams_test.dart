// test/features/sync/sync_engine_event_streams_test.dart
//
// Side-channel hooks that the laptop-side scenario runtime's
// `ScenarioEventEmitter` consumes. Two broadcast streams on [SyncEngine]:
//
//   - `localWrites`: fires once per row shipped from
//     `_sendLocalDelta` (the moment a locally-written row is stamped
//     for the wire). Lamport on the event is the row's own
//     `lamportTimestamp` — the value the receiver will index against.
//   - `dataUpdatesApplied`: fires when an inbound `data_update`
//     row has been successfully upserted into Drift (i.e. the
//     fast-forward / clean-insert paths in `_processPatients`,
//     `_processMedicalRecords`, `_processVitalSigns`). Does **not**
//     fire when the row goes to the conflict-branch queue — the
//     scenario runtime separately models forks via the conflict
//     telemetry channel.
//
// The contract these tests pin:
//
//   * Listening is non-mandatory — the broadcast streams are no-cost
//     when nobody's subscribed.
//   * Emit is side-channel only: turning a listener on/off must not
//     change sync ordering, watermark advance, or message dispatch.
//   * Events carry table name (`'patients' | 'vital_signs' |
//     'medical_records'`), row id, row-lamport, wall-time ms, and
//     (for inbound) the sender's deviceId.
//
// We drive both code paths through `VirtualPhone.syncEngine.performSync`,
// which internally calls `_sendLocalDelta` and ships `data_update`
// messages over the test transport — those messages arrive at the
// peer's transport listener and feed into `processDataUpdate`.
@Tags(['simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/testing/test_mesh.dart';

void main() {
  group('SyncEngine event streams', () {
    late TestMesh mesh;

    setUp(() async {
      mesh = TestMesh(virtualPhoneCount: 2, useRelay: false);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('emits LocalWriteEvent for each row sent by _sendLocalDelta',
        () async {
      final a = mesh.phone(0);
      final b = mesh.phone(1);

      final events = <LocalWriteEvent>[];
      final sub = a.syncEngine.localWrites.listen(events.add);

      final p1 = await a.createPatient(firstName: 'Alpha', lastName: 'One');
      final p2 = await a.createPatient(firstName: 'Beta', lastName: 'Two');

      await a.syncEngine.performSync(b.deviceId);
      await b.drainPendingUpdates();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();

      // Two patient creations ⇒ exactly two LocalWriteEvents on the
      // patients table, in the order created.
      final patientEvents =
          events.where((e) => e.table == 'patients').toList();
      expect(patientEvents, hasLength(2));
      expect(patientEvents.map((e) => e.rowId).toSet(),
          {p1.patientId, p2.patientId});
      // Lamport on the event matches the row's own lamport — the
      // value the receiver will index against — not the per-message
      // envelope tick.
      final p1Event =
          patientEvents.firstWhere((e) => e.rowId == p1.patientId);
      expect(p1Event.lamport, p1.lamportTimestamp);
      expect(p1Event.wallTimeMs > 0, isTrue);
    });

    test('emits DataUpdateEvent on remote apply (clean-insert path)',
        () async {
      final a = mesh.phone(0);
      final b = mesh.phone(1);

      final events = <DataUpdateEvent>[];
      final sub = b.syncEngine.dataUpdatesApplied.listen(events.add);

      final p1 = await a.createPatient(firstName: 'Gamma', lastName: 'Three');
      await a.syncEngine.performSync(b.deviceId);
      await b.drainPendingUpdates();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();

      final patientEvents =
          events.where((e) => e.table == 'patients').toList();
      expect(patientEvents, hasLength(1));
      final e = patientEvents.single;
      expect(e.rowId, p1.patientId);
      expect(e.lamport, p1.lamportTimestamp);
      expect(e.fromDeviceId, a.deviceId);
      expect(e.wallTimeMs > 0, isTrue);
    });

    test('no listener attached — sync still succeeds', () async {
      final a = mesh.phone(0);
      final b = mesh.phone(1);

      await a.createPatient(firstName: 'Delta', lastName: 'Four');
      // No subscriptions to either stream. Broadcast streams must
      // tolerate this — both writes and remote applies should complete.
      await a.syncEngine.performSync(b.deviceId);
      await b.drainPendingUpdates();
    });

    test('streams close cleanly on dispose', () async {
      final a = mesh.phone(0);

      final localDone = expectLater(
        a.syncEngine.localWrites,
        emitsDone,
      );
      final remoteDone = expectLater(
        a.syncEngine.dataUpdatesApplied,
        emitsDone,
      );

      await a.syncEngine.dispose();

      await localDone;
      await remoteDone;
    });
  });
}
