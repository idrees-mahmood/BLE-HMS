// test/mesh/scenarios/tombstone_test.dart
@Tags(['simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/testing/test_mesh.dart';

void main() {
  group('Scenario C: Tombstone Propagation', () {
    late TestMesh mesh;

    setUp(() async {
      mesh = TestMesh(virtualPhoneCount: 2, useRelay: true);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('tombstone with mismatched parent queues as branch (no auto-win)',
        () async {
      // Parent-match conflict handling means tombstones are no longer "always
      // win" under LWW. An incoming `is_deleted=true` row travels
      // through the same parent-match gate as any other edit; if the
      // local row has diverged (here: phone-1 wrote a new firstName
      // concurrently), the deletion is queued as a branch, not applied
      // silently. A human must resolve the divergence via the Phase B
      // inbox.

      // Phone-0 creates patient, sync to phone-1.
      final patient = await mesh.phone(0).createPatient(
            firstName: 'Doomed',
            lastName: 'Patient',
          );
      await mesh.syncAll();
      await mesh.syncAll();

      // Phone-0 deletes (low Lamport).
      await mesh.phone(0).deletePatient(patient.patientId);

      // Phone-1 edits (high Lamport — tick many times). Under the OLD
      // LWW model the tombstone would have beaten this edit regardless
      // of Lamport. Under parent-match, both writes have stale parent
      // pointers w.r.t. the other, so neither overwrites the other.
      for (var i = 0; i < 50; i++) {
        mesh.phone(1).clock.tick();
      }
      await mesh.phone(1).editPatient(patient.patientId, firstName: 'Updated');

      // Sync.
      await mesh.syncAll();
      await mesh.syncAll();

      // On phone-1: local edit lives; the incoming tombstone is queued
      // as a branch. Row is still present (not soft-deleted), conflict
      // flag flipped, one branch with isDeleted=true sitting in the
      // inbox.
      final p1Row = await mesh.phone(1).patientRepo.findById(patient.patientId);
      expect(p1Row, isNotNull, reason: 'row preserved, tombstone not applied');
      expect(p1Row!.isDeleted, isFalse);
      expect(p1Row.firstName, 'Updated');
      expect(p1Row.conflictPending, isTrue);

      final branches1 = await mesh
          .phone(1)
          .db
          .conflictBranchesDao
          .branchesFor('patients', patient.patientId);
      // The mesh harness re-broadcasts on every `syncAll`, so the
      // exact count is harness-dependent; what matters is that the
      // tombstone is among the queued branches (not silently applied).
      expect(branches1, isNotEmpty);
      expect(branches1.any((b) => b.isDeleted), isTrue,
          reason: 'the tombstone must appear as a branch entry');
    });
  });
}
