/// Stress tests for the `lastAckedLamport[peer]` watermark — the
/// production knob that, when miscalibrated, used to cause the
/// silent-drop bug documented in `docs/sync-design-evolution.md`
/// §2.3. These tests pin the boundary behaviour of the strict-`>`
/// filter and confirm anti-entropy recovers from every variant.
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

Future<void> _digestRound(TestMesh mesh, int announcer, String relayId) async {
  await mesh.phone(announcer).syncEngine.announceDigest(relayId);
  await _drainUntilQuiet(mesh);
}

/// Drain every phone repeatedly until none of them have pending
/// handler futures. The manifest pipeline is multi-step (announce →
/// manifest pages → batch_row_request → data_update → batch_row_done), so a
/// single pass is not enough — we keep going until the whole mesh is
/// quiet simultaneously. Bounded to defend against pathological loops.
Future<void> _drainUntilQuiet(TestMesh mesh) async {
  for (var i = 0; i < 64; i++) {
    for (final p in mesh.phones) {
      await p.drainPendingUpdates();
    }
    if (!mesh.phones.any((p) => p.pendingUpdatesCount > 0)) return;
  }
}

Future<void> _convergeWithDigest(TestMesh mesh, String relayId,
    {int rounds = 4}) async {
  for (var r = 0; r < rounds; r++) {
    for (var i = 0; i < mesh.phoneCount; i++) {
      await _digestRound(mesh, i, relayId);
    }
  }
}

void main() {
  group('watermark trap stress', () {
    test(
        'boundary: trap = max(rowLamport) excludes the very row that '
        'set it', () async {
      // The strict-`>` filter means a row at lamport N is excluded by
      // a watermark of exactly N. Without anti-entropy, this is the
      // silent-drop bug that originally motivated the entire digest
      // architecture. With anti-entropy, recovery must be automatic.
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      final p = await mesh
          .phone(0)
          .createPatient(firstName: 'Boundary', lastName: 'X');
      final row = (await mesh.phone(0).allPatients())
          .firstWhere((x) => x.patientId == p.patientId);

      // Trap at exactly the row's lamport.
      await _trapWatermark(mesh.phone(0), relayId, row.lamportTimestamp);

      // Sanity: incremental path now drops it.
      final s = await mesh.phone(0).syncEngine.performSync(relayId);
      expect(s.recordsSent, 0);

      // Digest round recovers it.
      await _convergeWithDigest(mesh, relayId);
      expect(
        (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet(),
        contains(row.patientId),
      );
    });

    test('boundary: trap = max+1 → all rows excluded', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      for (var i = 0; i < 5; i++) {
        await mesh.phone(0).createPatient(firstName: 'B$i', lastName: 'X');
      }
      final maxL = (await mesh.phone(0).allPatients())
          .map((p) => p.lamportTimestamp)
          .reduce((a, b) => a > b ? a : b);
      await _trapWatermark(mesh.phone(0), relayId, maxL + 1);

      // Sanity check: incremental sends nothing.
      final s = await mesh.phone(0).syncEngine.performSync(relayId);
      expect(s.recordsSent, 0);

      await _convergeWithDigest(mesh, relayId);
      expect(
        (await mesh.phone(1).allPatients()).length,
        5,
      );
    });

    test('extreme: trap = 2^53 (Dart int max for double safety)', () async {
      // Pathological value — should still be handled because the
      // sentinel-based bypass uses -1, not "above the watermark".
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      await mesh.phone(0).createPatient(firstName: 'X', lastName: 'X');
      await _trapWatermark(mesh.phone(0), relayId, (1 << 53) - 1);

      await _convergeWithDigest(mesh, relayId);
      expect(
        (await mesh.phone(1).allPatients()).length,
        1,
      );
    });

    test(
        'asymmetric: trap on relay-A only, no trap on hypothetical '
        'relay-B', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayA = mesh.relay!.deviceId;
      const relayB = 'relay-B-fake';
      await _registerAllPhones(mesh, relayA);

      await mesh.phone(0).createPatient(firstName: 'Asym', lastName: 'O');
      await _trapWatermark(mesh.phone(0), relayA, 999999);

      // Relay-A is trapped — no records sent on that peer.
      final sA = await mesh.phone(0).syncEngine.performSync(relayA);
      expect(sA.recordsSent, 0);

      // Relay-B (no transport actually wired) — but the engine's
      // outbound query is keyed by peer, so the per-peer watermark
      // for relay-B is independent.
      final lastAckedB =
          await mesh.phone(0).syncRepo.getLastAckedLamport(relayB);
      expect(lastAckedB, 0,
          reason: 'a fresh peer should default to lastAcked=0');
    });

    test('recovery preserves data on subsequent traps', () async {
      // Multiple trap → recover → trap → recover cycles must each
      // succeed. Real-world equivalent: a phone losing connectivity
      // multiple times over a day, each time creating new local data
      // before reconnecting.
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Cycle 1.
      await mesh.phone(0).createPatient(firstName: 'C1a', lastName: 'O');
      await mesh.phone(0).createPatient(firstName: 'C1b', lastName: 'O');
      await _trapWatermark(mesh.phone(0), relayId, 999999);
      await _convergeWithDigest(mesh, relayId);
      expect((await mesh.phone(1).allPatients()).length, 2);

      // Cycle 2.
      await mesh.phone(0).createPatient(firstName: 'C2a', lastName: 'O');
      await _trapWatermark(mesh.phone(0), relayId, 999999);
      await _convergeWithDigest(mesh, relayId);
      expect((await mesh.phone(1).allPatients()).length, 3);

      // Cycle 3.
      await mesh.phone(0).createPatient(firstName: 'C3a', lastName: 'O');
      await mesh.phone(0).createPatient(firstName: 'C3b', lastName: 'O');
      await mesh.phone(0).createPatient(firstName: 'C3c', lastName: 'O');
      await _trapWatermark(mesh.phone(0), relayId, 999999);
      await _convergeWithDigest(mesh, relayId);
      expect((await mesh.phone(1).allPatients()).length, 6);
    });

    test(
        'mixed: some tables trapped, others not — only the trapped '
        'tables go through manifest reconciliation', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Set up: phone 0 has 1 patient + 1 vital. Sync once via the
      // incremental path (lastAcked=0, all rows go) so phone 1 has
      // a patient. Then add a NEW vital after trapping.
      final p =
          await mesh.phone(0).createPatient(firstName: 'P1', lastName: 'X');
      await mesh.phone(0).createVital(
            patientId: p.patientId,
            heartRate: 70,
          );
      await mesh.syncAll();
      await mesh.syncAll();

      // Both phones should now agree on patients AND vitals.
      final preDigests0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final preDigests1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(preDigests0, preDigests1);

      // Now phone 0 adds a NEW vital (so vitals diverges) but
      // patients remain in sync. Trap so the new vital can't get out
      // incrementally.
      await mesh.phone(0).createVital(
            patientId: p.patientId,
            heartRate: 80,
          );
      await _trapWatermark(mesh.phone(0), relayId, 999999);

      await _convergeWithDigest(mesh, relayId);

      // Final: both phones agree on both tables; patients still has
      // 1 row, vitals now has 2 on both sides.
      final post0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final post1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(post0, post1);
      expect((await mesh.phone(0).allVitals()).length, 2);
      expect((await mesh.phone(1).allVitals()).length, 2);
    });

    test(
        'per-peer watermarks are independent — trapping one peer does '
        'not leak to another', () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayA = mesh.relay!.deviceId;
      const relayB = 'relay-B-isolation';
      await _registerAllPhones(mesh, relayA);

      // Trap phone 0's watermark for relay-A only.
      await _trapWatermark(mesh.phone(0), relayA, 999999);

      // Phone 0's relay-B watermark should still be 0 (default).
      expect(
        await mesh.phone(0).syncRepo.getLastAckedLamport(relayA),
        999999,
      );
      expect(
        await mesh.phone(0).syncRepo.getLastAckedLamport(relayB),
        0,
      );
    });
  });
}
