// test/mesh/scenarios/conflict_test.dart
@Tags(['simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/testing/test_mesh.dart';

void main() {
  group('Scenario B: Conflict Resolution', () {
    late TestMesh mesh;

    setUp(() async {
      mesh = TestMesh(virtualPhoneCount: 2, useRelay: true);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('higher Lamport edit queues as branch (no silent LWW)', () async {
      // The legacy `ConflictResolver` that picked a deterministic LWW
      // winner on the receiver has been replaced by parent matching. An edit
      // whose `parent_row_hash` does not descend from the receiver's
      // local content hash MUST be queued in `conflict_branches`, not
      // silently overwrite the local row. Test name + assertions
      // reflect the new model.

      // Phone-0 creates a patient and syncs to phone-1.
      final patient = await mesh.phone(0).createPatient(
            firstName: 'Original',
            lastName: 'Name',
          );
      await mesh.syncAll();
      await mesh.syncAll();

      // Both phones now have the patient.
      // Record each phone's clock after sync.
      final clock1AfterSync = mesh.phone(1).lamportClockValue;

      // Phone-0: tick well past phone-1's clock so under the OLD model
      // it would have been the winner (higher Lamport). Under the new
      // model the lamport ordering no longer matters — only the parent
      // hash does, and `editPatient` doesn't set one, so this becomes a
      // branch on the receiver regardless of clock skew.
      for (var i = 0; i < clock1AfterSync + 20; i++) {
        mesh.phone(0).clock.tick();
      }
      await mesh.phone(0).editPatient(patient.patientId, firstName: 'Alice');

      // Phone-1 edits with its current (lower) clock.
      await mesh.phone(1).editPatient(patient.patientId, firstName: 'Bob');

      // Sync.
      await mesh.syncAll();
      await mesh.syncAll();

      // On phone-1 (the receiver of phone-0's higher-lamport edit), the
      // incoming edit's parent does not match the local row — phone-1
      // just wrote 'Bob' locally — so 'Alice' lands in conflict_branches
      // and the local row is untouched.
      final p1 = (await mesh.phone(1).allPatients())
          .firstWhere((p) => p.patientId == patient.patientId);
      expect(p1.firstName, 'Bob',
          reason: 'local row preserved under parent-match');
      expect(p1.conflictPending, isTrue,
          reason: 'incoming edit raised a branch, flag must flip');

      final branches1 = await mesh
          .phone(1)
          .db
          .conflictBranchesDao
          .branchesFor('patients', patient.patientId);
      // The mesh harness re-broadcasts on every `syncAll`, so the
      // exact branch count is harness-dependent; what we care about is
      // that the rejected high-lamport edit *is* among the queued
      // branches (it was not silently allowed to overwrite 'Bob').
      expect(branches1, isNotEmpty,
          reason: 'incoming edit must be parked as a branch');
      expect(
        branches1.any((b) => b.payloadJson.contains('"firstName":"Alice"')),
        isTrue,
        reason: 'the rejected edit\'s payload is preserved verbatim',
      );
    });
  });
}
