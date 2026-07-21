/// End-to-end mesh-simulation tests for the digest-driven anti-entropy
/// round (docs/sync-design-evolution.md §3). These run two virtual phones
/// plus a virtual ESP32 in-process and exercise the live
/// `digest_announce` → `manifest_request/page` → `batch_row_request` →
/// `data_update` flow.
@Tags(['mesh'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/testing/test_mesh.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

/// Force `lastAcked[peer] = high` on a phone so the incremental path
/// will exclude every locally-existing row whose lamport ≤ high. This
/// constructs the *exact* production trap that anti-entropy is meant
/// to recover from — any pre-existing data on this phone now becomes
/// invisible to outbound sync until the digest round detects the
/// divergence and manifest set-diff pulls the missing rows over.
Future<void> _trapWatermark(
    VirtualPhone phone, String peer, int watermark) async {
  await phone.syncRepo.updateLastAckedLamport(peer, watermark);
}

/// Register every phone with the relay so that subsequent broadcasts
/// (notably `digest_announce`) actually fan out. The relay only adds a
/// phone to its routing table on `sync_request`; without this the
/// digest_announce would arrive at a relay that doesn't know any other
/// phone exists, and never reach a peer.
///
/// In production this corresponds to the `performSync` call the
/// `TetherSession` listener does immediately on Tethered, which always
/// runs before the first `announceDigest`.
Future<void> _registerAllPhones(TestMesh mesh, String relayId) async {
  for (final p in mesh.phones) {
    await p.syncEngine.performSync(relayId);
  }
  for (final p in mesh.phones) {
    await p.drainPendingUpdates();
  }
}

/// Drive a digest round: the announcer transmits Merkle roots, then a
/// receiver with a mismatched table pages the announcer's leaf manifest,
/// set-diffs it, and pulls divergent rows in bounded batches.
///
/// Because the in-process `MessageBus` delivers events synchronously
/// via microtasks, by the time `drainPendingUpdates` returns on every
/// phone, the full manifest exchange has completed for this round.
Future<void> _digestRound(
    TestMesh mesh, int announcerIndex, String relayId) async {
  final announcer = mesh.phone(announcerIndex);
  await announcer.syncEngine.announceDigest(relayId);
  // The manifest pipeline is multi-step: announce → manifest pages →
  // batch_row_request → data_update → batch_row_done. Each leg fires a handler on the
  // counterparty. A single drain pass only waits for the handlers on each
  // phone at the moment we ask; we must loop until every phone is quiet
  // simultaneously to let the full round complete.
  await _drainUntilQuiet(mesh);
}

Future<void> _drainUntilQuiet(TestMesh mesh) async {
  // Bound the loop to defend against pathological non-convergence; in
  // practice 3-4 passes suffices.
  for (var i = 0; i < 32; i++) {
    for (final p in mesh.phones) {
      await p.drainPendingUpdates();
    }
    final anyPending = mesh.phones.any((p) => p.pendingUpdatesCount > 0);
    if (!anyPending) return;
  }
}

void main() {
  group('anti-entropy mesh scenarios', () {
    test('digest_announce on a converged mesh is a no-op', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      await _registerAllPhones(mesh, mesh.relay!.deviceId);

      // Both phones empty: digests already match.
      await _digestRound(mesh, 0, mesh.relay!.deviceId);

      // No data appeared on either side; both digests are still equal.
      final d0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final d1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(d0, d1);
    });

    test('symmetric divergence converges via manifest set-diff', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Each phone has rows the other does not know about. We do NOT
      // call `mesh.syncAll()` after creating the data — we want the
      // digest round to be the convergence mechanism, not the
      // incremental path.
      await mesh.phone(0).createPatient(firstName: 'Alice', lastName: 'A');
      await mesh.phone(0).createPatient(firstName: 'Anna', lastName: 'A');
      await mesh.phone(1).createPatient(firstName: 'Bob', lastName: 'B');

      // Digests must disagree before the round — pre-condition check.
      final pre0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final pre1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(pre0[DigestTable.patients], isNot(pre1[DigestTable.patients]));

      // Each phone announces in turn; the receiver set-diffs the announcer's
      // manifest and pulls the rows it lacks.
      await _digestRound(mesh, 0, relayId);
      await _digestRound(mesh, 1, relayId);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }

      // Both phones must have the same set of patients.
      final ids0 =
          (await mesh.phone(0).allPatients()).map((p) => p.patientId).toSet();
      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids0, ids1);
      expect(ids0, hasLength(3));

      // Digests must agree post-round.
      final post0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final post1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(post0, post1);
    });

    test('the watermark trap is recovered by anti-entropy', () async {
      // Reproduces the production bug whose discovery motivated the
      // anti-entropy work (see docs/sync-design-evolution.md §2.3).
      // Phone 0 has rows whose lamports sit *below* its lastAcked
      // watermark, so the incremental path will not re-send them. The
      // Manifest reconciliation must detect the divergence and recover.
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Three rows on phone 0, all with low lamports. Phone 1 is empty.
      await mesh.phone(0).createPatient(firstName: 'Eve', lastName: 'O');
      await mesh.phone(0).createPatient(firstName: 'Frank', lastName: 'O');
      await mesh.phone(0).createPatient(firstName: 'Gus', lastName: 'O');

      // Force the trap: pretend ESP32's global watermark is way above
      // any of phone 0's row lamports. Now the incremental filter
      // will exclude every row.
      await _trapWatermark(mesh.phone(0), relayId, 9999);

      // Sanity: the incremental path indeed sends nothing.
      final summary = await mesh.phone(0).syncEngine.performSync(relayId);
      expect(summary.recordsSent, 0);
      // Phone 1's database is still empty.
      expect(await mesh.phone(1).allPatients(), isEmpty);

      // Phone 0 announces; phone 1 sees a patient-root mismatch, set-diffs
      // phone 0's manifest, and requests the three missing rows in a batch.
      await _digestRound(mesh, 0, relayId);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }

      // Phone 1 now has all three trapped rows.
      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids1, hasLength(3));

      // Digests now agree.
      final post0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final post1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(post0[DigestTable.patients], post1[DigestTable.patients]);
    });

    test('mismatch in multiple tables triggers manifest sync for each',
        () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Phone 0 has a patient and a vital that phone 1 does not know
      // about.
      final p =
          await mesh.phone(0).createPatient(firstName: 'Ivy', lastName: 'O');
      await mesh.phone(0).createVital(
            patientId: p.patientId,
            heartRate: 70,
          );

      // Trap the watermark so the incremental path can't help.
      await _trapWatermark(mesh.phone(0), relayId, 9999);

      // Verify multiple tables differ.
      final pre0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final pre1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(pre0[DigestTable.patients], isNot(pre1[DigestTable.patients]));
      expect(pre0[DigestTable.vitalSigns], isNot(pre1[DigestTable.vitalSigns]));

      await _digestRound(mesh, 0, relayId);
      for (final ph in mesh.phones) {
        await ph.drainPendingUpdates();
      }

      // Both tables converge in this single round.
      expect((await mesh.phone(1).allPatients()).length, 1,
          reason: 'phone 1 should hold Ivy after manifest reconciliation');
      expect((await mesh.phone(1).allVitals()).length, 1,
          reason:
              'phone 1 should hold the vital after manifest reconciliation');

      final post0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final post1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(post0, post1);
    });

    test('cooldown bounds reconciliation work to one round per period',
        () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Phone 0 has a row phone 1 lacks; trap the watermark.
      await mesh.phone(0).createPatient(firstName: 'Karen', lastName: 'O');
      await _trapWatermark(mesh.phone(0), relayId, 9999);

      // First mismatch: phone 1 sees the mismatched root, set-diffs the
      // manifest, and pulls Karen. After this round both sides should have one
      // patient.
      await _digestRound(mesh, 0, relayId);
      expect((await mesh.phone(1).allPatients()), hasLength(1));

      // Second announce immediately afterwards: by now digests agree
      // (the manifest sync completed), so this is a no-op regardless of the
      // cooldown. The cooldown's job is to prevent a second sync on a
      // still-mismatched table; we cover that contract in
      // sync_engine_merkle_wiring_test.dart and the unit tests for the
      // coordinator. Here we simply assert no new patient appears.
      await _digestRound(mesh, 0, relayId);
      expect((await mesh.phone(1).allPatients()), hasLength(1));
    });
  });
}
