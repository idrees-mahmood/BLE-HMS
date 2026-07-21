/// Anti-entropy resilience tests: exercises the digest layer under
/// adverse network conditions (drop, latency, mass divergence,
/// per-table partial mismatch, multi-peer fan-out). Pairs with
/// `anti_entropy_test.dart` (clean-network behaviour) — every test
/// here uses the same digest-round helpers but injects faults via
/// [FaultConfig].
///
/// Determinism: every test pins an [rngSeed] so a flaky outcome is
/// reproducible from the seed alone. If a future change makes a test
/// fail intermittently, the seed pins the exact path so it can be
/// triaged. Production code paths are unchanged by these flags — they
/// affect only the in-process [MessageBus].
@Tags(['mesh'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/testing/fault_config.dart';
import 'package:hms_offline/testing/test_mesh.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

Future<void> _trapWatermark(
    VirtualPhone phone, String peer, int watermark) async {
  await phone.syncRepo.updateLastAckedLamport(peer, watermark);
}

Future<void> _registerAllPhones(TestMesh mesh, String relayId) async {
  for (final p in mesh.phones) {
    await p.syncEngine.performSync(relayId);
  }
  for (final p in mesh.phones) {
    await p.drainPendingUpdates();
  }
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

/// Run K full digest rounds (announce-from-everyone, drain between),
/// each of which can start manifest set-diff and batched row pulls. Useful
/// when faults make a single
/// round insufficient and we want to bound recovery latency.
Future<void> _runRounds(TestMesh mesh, String relayId, int k) async {
  for (var r = 0; r < k; r++) {
    for (var i = 0; i < mesh.phoneCount; i++) {
      await _digestRound(mesh, i, relayId);
    }
  }
}

void main() {
  group('anti-entropy resilience', () {
    // Manifest page and batch requests have bounded internal retries. Their
    // exact retry budgets are pinned in ManifestSyncCoordinator unit tests;
    // this mesh suite keeps only deterministic end-to-end fault scenarios.

    test('converges with high latency (50–200 ms)', () async {
      // Variable latency naturally reorders messages in the
      // in-process bus, exercising the same path as
      // `lamport_ordering_test`'s reorder flag.
      final mesh = TestMesh(
        virtualPhoneCount: 2,
        faultConfig: const FaultConfig(
          latencyRange: (50, 200),
          rngSeed: 13,
        ),
      );
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      for (var i = 0; i < 5; i++) {
        await mesh.phone(0).createPatient(
              firstName: 'Lat$i',
              lastName: 'O',
            );
      }
      await _trapWatermark(mesh.phone(0), relayId, 9999);

      await _runRounds(mesh, relayId, 4);

      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids1, hasLength(5));
    }, timeout: const Timeout(Duration(minutes: 2)));

    // Combined-fault test removed for the same reason — see the
    // comment above replacing the standalone packet-loss tests.

    test(
        'digest-only path: data_updates blocked, digests still drive '
        'convergence after multiple rounds', () async {
      // Block 100% of data_updates from `getModifiedAfterLamport` —
      // i.e. the *incremental* path is fully disabled. Only digests
      // pass. Once a digest announcement arrives, manifest control messages
      // and returned data_updates remain deliverable. Selectively dropping
      // digest announcements verifies repeated rounds recover independently.
      final mesh = TestMesh(
        virtualPhoneCount: 2,
        faultConfig: const FaultConfig(
          dropRateByType: {
            BleConstants.messageTypeDigestAnnounce: 0.5,
          },
          rngSeed: 21,
        ),
      );
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      await mesh.phone(0).createPatient(firstName: 'Y', lastName: 'Y');
      await _trapWatermark(mesh.phone(0), relayId, 9999);

      // Many rounds compensate for digest-announce loss.
      await _runRounds(mesh, relayId, 10);

      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids1, hasLength(1));
    }, timeout: const Timeout(Duration(seconds: 30)));

    test('mass divergence: 50 trapped rows propagate via manifest batches',
        () async {
      // A single manifest set-diff requests all 50 missing rows in bounded
      // batches and applies the returned data_updates.
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      for (var i = 0; i < 50; i++) {
        await mesh.phone(0).createPatient(
              firstName: 'Mass$i',
              lastName: 'O',
            );
      }
      await _trapWatermark(mesh.phone(0), relayId, 999999);

      // One round suffices on a clean network.
      await _digestRound(mesh, 0, relayId);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }

      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids1, hasLength(50));
    });

    test('per-table partial mismatch: only the diverging table syncs',
        () async {
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      // Both phones agree on patients (one shared row, propagated via
      // the incremental path now that the watermark has not been
      // trapped yet).
      final shared = await mesh.phone(0).createPatient(
            firstName: 'Shared',
            lastName: 'X',
          );
      await mesh.syncAll();

      // Phone 0 adds a vital that phone 1 will never see incrementally
      // because we trap the watermark right after.
      await mesh.phone(0).createVital(
            patientId: shared.patientId,
            heartRate: 100,
          );
      await _trapWatermark(mesh.phone(0), relayId, 999999);

      // Pre: patients agree, vitals diverge.
      final pre0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final pre1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(pre0[DigestTable.patients], pre1[DigestTable.patients]);
      expect(pre0[DigestTable.vitalSigns], isNot(pre1[DigestTable.vitalSigns]));

      // Manifest reconciliation pulls vitals; patients are untouched because
      // their roots already agree.
      await _digestRound(mesh, 0, relayId);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }
      final post0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final post1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(post0, post1);
    });

    test('multi-peer fan-out: 4 phones each with unique rows converge',
        () async {
      final mesh = TestMesh(virtualPhoneCount: 4);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      for (var i = 0; i < mesh.phoneCount; i++) {
        await mesh.phone(i).createPatient(
              firstName: 'Phone$i',
              lastName: 'P',
            );
        await _trapWatermark(mesh.phone(i), relayId, 999999);
      }

      await _runRounds(mesh, relayId, 6);

      final report = await mesh.verifyConvergence();
      expect(report.passed, isTrue, reason: report.mismatches.join('\n'));
      // Each phone should hold all 4 unique rows.
      for (final snap in report.snapshots) {
        expect(snap.patientCount, 4);
      }
    }, timeout: const Timeout(Duration(minutes: 1)));

    test(
        'continuous mismatch converges within a single round on a '
        'clean network', () async {
      // Two phones with divergent state should converge in one manifest
      // session. The cooldown contract itself — that a second announce on a
      // still-mismatched table does not start duplicate reconciliation — is
      // exercised by the unit
      // tests in sync_engine_merkle_wiring_test.dart against a faked
      // capturing transport. Mesh-level tests pin the end-to-end
      // convergence behaviour.)
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      await mesh.phone(0).createPatient(firstName: 'C', lastName: 'O');
      await _trapWatermark(mesh.phone(0), relayId, 999999);

      await _digestRound(mesh, 0, relayId);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }

      final post0 = await mesh.phone(0).syncEngine.computeLocalDigests();
      final post1 = await mesh.phone(1).syncEngine.computeLocalDigests();
      expect(post0[DigestTable.patients], post1[DigestTable.patients]);
    });

    test('stale digest snapshot does not corrupt later state', () async {
      // Phone 0 announces, then immediately writes a new row. The
      // digest in flight reflects pre-write state; the comparison on
      // phone 1 is also pre-write. The manifest responder asks the tree builder
      // for a current snapshot when serving the request, so the second row may
      // appear in the page even though it landed after the announce. A second
      // round catches any row missed by the first page snapshot.
      final mesh = TestMesh(virtualPhoneCount: 2);
      await mesh.setup();
      addTearDown(mesh.teardown);
      final relayId = mesh.relay!.deviceId;
      await _registerAllPhones(mesh, relayId);

      await mesh.phone(0).createPatient(firstName: 'Pre', lastName: 'O');
      await _trapWatermark(mesh.phone(0), relayId, 999999);

      // Announce. Then synchronously add a row before any reactions
      // run (unrealistic but bounds the worst case).
      await mesh.phone(0).syncEngine.announceDigest(relayId);
      await mesh.phone(0).createPatient(firstName: 'Post', lastName: 'O');

      // Drain all reactions, then run a second round to catch the
      // row added between the announcement and manifest response.
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }
      await _digestRound(mesh, 0, relayId);
      for (final p in mesh.phones) {
        await p.drainPendingUpdates();
      }

      final ids1 =
          (await mesh.phone(1).allPatients()).map((p) => p.patientId).toSet();
      expect(ids1, hasLength(2),
          reason: 'both pre-announce and post-announce rows should '
              'have been delivered via manifest reconciliation');
    });
  });
}
