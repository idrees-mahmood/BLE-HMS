/// Race-condition scenarios for the sync subsystem. Each test uses
/// `Future.wait` (or careful microtask interleaving) to provoke
/// genuine concurrency in Dart's single-threaded event loop. These
/// pin the parent-match conflict-detection invariants and
/// the digest-layer contracts under racy access patterns that are
/// hard to reproduce on real hardware.
@Tags(['mesh'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/testing/test_mesh.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

Future<void> _registerAllPhones(TestMesh mesh, String relayId) async {
  for (final p in mesh.phones) {
    await p.syncEngine.performSync(relayId);
  }
  for (final p in mesh.phones) {
    await p.drainPendingUpdates();
  }
}

Future<void> _trapWatermark(
    VirtualPhone phone, String peer, int watermark) async {
  await phone.syncRepo.updateLastAckedLamport(peer, watermark);
}

void main() {
  group('race conditions', () {
    test(
        'two phones simultaneously announce digests — both reconcile and '
        'converge', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Each phone has unique data; both are trapped.
      await mesh.phone(0).createPatient(firstName: 'A', lastName: 'A');
      await mesh.phone(1).createPatient(firstName: 'B', lastName: 'B');
      await _trapWatermark(mesh.phone(0), relayId, 999999);
      await _trapWatermark(mesh.phone(1), relayId, 999999);

      // Concurrent announcements; each starts manifest reconciliation with
      // the other.
      await Future.wait([
        mesh.phone(0).syncEngine.announceDigest(relayId),
        mesh.phone(1).syncEngine.announceDigest(relayId),
      ]);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }

      // Both phones converged via manifest set-diff.
      final ids0 =
          (await mesh.phone(0).allPatients()).map((p) => p.patientId).toSet();
      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids0, ids1);
      expect(ids0, hasLength(2));
    });

    test(
        'three phones write to the same patient simultaneously — all '
        'non-local edits become branches', () async {
      // parent-match conflict handling: with `ConflictResolver` removed, there is no
      // longer a deterministic LWW winner. Each phone applies its own
      // edit locally; the two edits arriving from the other phones land
      // in `conflict_branches` because their `parent_row_hash` does not
      // match the local row (`editPatient` in the simulation does not
      // set a parent pointer, and the local row has already diverged).
      // The point is preservation of divergence, not silent merge.
      final mesh = TestMesh(virtualPhoneCount: 3);
      await mesh.setup();
      addTearDown(mesh.teardown);

      // Seed: shared patient created on phone 0 then propagated.
      final p =
          await mesh.phone(0).createPatient(firstName: 'Init', lastName: 'O');
      await mesh.syncAll();
      await mesh.syncAll();

      // Three concurrent updates to the same patient. With Dart's
      // single-threaded event loop, the actual order is determined by
      // microtask scheduling — but each phone's local row must reflect
      // its OWN write, and the remote writes must be parked as branches.
      await Future.wait([
        mesh.phone(0).editPatient(p.patientId, firstName: 'A0', lastName: 'A0'),
        mesh.phone(1).editPatient(p.patientId, firstName: 'B1', lastName: 'B1'),
        mesh.phone(2).editPatient(p.patientId, firstName: 'C2', lastName: 'C2'),
      ]);

      await mesh.syncAll();
      await mesh.syncAll();
      await mesh.syncAll();

      final p0 = await mesh.phone(0).patientRepo.findById(p.patientId);
      final p1 = await mesh.phone(1).patientRepo.findById(p.patientId);
      final p2 = await mesh.phone(2).patientRepo.findById(p.patientId);

      // Each phone preserves its own write as the live state.
      expect(p0!.firstName, 'A0');
      expect(p1!.firstName, 'B1');
      expect(p2!.firstName, 'C2');

      // All three have the conflict flag flipped, with two branches —
      // one for each of the other two phones' edits.
      expect(p0.conflictPending, isTrue);
      expect(p1.conflictPending, isTrue);
      expect(p2.conflictPending, isTrue);

      final branches0 = await mesh
          .phone(0)
          .db
          .conflictBranchesDao
          .branchesFor('patients', p.patientId);
      final branches1 = await mesh
          .phone(1)
          .db
          .conflictBranchesDao
          .branchesFor('patients', p.patientId);
      final branches2 = await mesh
          .phone(2)
          .db
          .conflictBranchesDao
          .branchesFor('patients', p.patientId);

      // The harness re-broadcasts on each `syncAll`, so duplicate
      // branch entries are expected; the invariant we pin is that on
      // every phone, at least one branch exists for each of the OTHER
      // phones' edits (i.e. the divergence is preserved, not silently
      // collapsed by an LWW winner-takes-all).
      bool hasName(List branches, String name) =>
          branches.any((b) => b.payloadJson.contains('"firstName":"$name"'));
      expect(hasName(branches0, 'B1'), isTrue);
      expect(hasName(branches0, 'C2'), isTrue);
      expect(hasName(branches1, 'A0'), isTrue);
      expect(hasName(branches1, 'C2'), isTrue);
      expect(hasName(branches2, 'A0'), isTrue);
      expect(hasName(branches2, 'B1'), isTrue);
    });

    test('local write during inbound sync is preserved', () async {
      // Phone 1 is mid-applying inbound data_updates from phone 0,
      // and a local write happens on phone 1 in the same window.
      // The local write must NOT be lost.
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);

      // Phone 0 builds up data while phone 1 is "offline".
      mesh.partition([0], [1]);
      for (var i = 0; i < 5; i++) {
        await mesh.phone(0).createPatient(
              firstName: 'Inbound$i',
              lastName: 'O',
            );
      }
      mesh.healPartition();

      // Concurrently: phone 0 syncs (delivers all 5 to phone 1) AND
      // phone 1 creates a local row. The local row's lamport may
      // race with the inbound rows, but it must persist.
      await Future.wait([
        mesh.phone(0).syncWith(mesh.relay!.deviceId),
        () async {
          await mesh.phone(1).createPatient(
                firstName: 'LocalDuringSync',
                lastName: 'O',
              );
        }(),
      ]);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }
      await mesh.syncAll();
      await mesh.syncAll();

      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      // 5 inbound + 1 local = 6 total on phone 1.
      expect(ids1.length, 6);
    });

    test(
        'bilateral concurrent announces — both phones absorb the '
        'other\'s data', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      await mesh.phone(0).createPatient(firstName: 'A0', lastName: 'A');
      await mesh.phone(0).createPatient(firstName: 'A1', lastName: 'A');
      await mesh.phone(1).createPatient(firstName: 'B0', lastName: 'B');
      await _trapWatermark(mesh.phone(0), relayId, 999999);
      await _trapWatermark(mesh.phone(1), relayId, 999999);

      // Concurrent announcements start manifest reconciliation in both
      // directions.
      await Future.wait([
        mesh.phone(0).syncEngine.announceDigest(relayId),
        mesh.phone(1).syncEngine.announceDigest(relayId),
      ]);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }

      final ids0 =
          (await mesh.phone(0).allPatients()).map((p) => p.patientId).toSet();
      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids0, ids1);
      expect(ids0, hasLength(3));
    });

    test(
        'tombstone and concurrent edit on the same row — both queue '
        'as branches under parent-match', () async {
      // Phase A: the LWW "tombstone always wins" rule from
      // `services/conflict_resolver.dart` is gone. A concurrent
      // edit+delete on the same parent now appears as TWO branches on
      // each phone — the divergence is preserved, not silently
      // collapsed, and a human must resolve it via the Phase B inbox.
      // The main row on each side stays at its post-local-write state;
      // only `conflict_pending` flips and the branch table grows.
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);

      final p =
          await mesh.phone(0).createPatient(firstName: 'Live', lastName: 'O');
      await mesh.syncAll();
      await mesh.syncAll();

      await Future.wait([
        mesh
            .phone(0)
            .editPatient(p.patientId, firstName: 'Edited', lastName: 'Edited'),
        mesh.phone(1).deletePatient(p.patientId),
      ]);
      await mesh.syncAll();
      await mesh.syncAll();

      // Both phones see their own write as the live state; the peer's
      // conflicting write lives in conflict_branches.
      final p0 = await mesh.phone(0).patientRepo.findById(p.patientId);
      final p1 = await mesh.phone(1).patientRepo.findById(p.patientId);
      expect(p0, isNotNull);
      expect(p1, isNotNull);
      expect(p0!.conflictPending, isTrue);
      expect(p1!.conflictPending, isTrue);
    });
  });
}
