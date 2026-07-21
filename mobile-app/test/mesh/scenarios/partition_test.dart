// test/mesh/scenarios/partition_test.dart
@Tags(['simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/testing/test_mesh.dart';

Future<void> _drainUntilQuiet(TestMesh mesh) async {
  for (var i = 0; i < 64; i++) {
    for (final p in mesh.phones) {
      await p.drainPendingUpdates();
    }
    if (!mesh.phones.any((p) => p.pendingUpdatesCount > 0)) return;
  }
}

void main() {
  group('Scenario D: Partition Healing', () {
    late TestMesh mesh;

    setUp(() async {
      mesh = TestMesh(virtualPhoneCount: 6, useRelay: true);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('two groups reconverge after partition heals', () async {
      // Partition: [0,1,2] vs [3,4,5].
      mesh.partition([0, 1, 2], [3, 4, 5]);

      // Group A creates data.
      await mesh.phone(0).createPatient(firstName: 'GroupA-1', lastName: 'A');
      await mesh.phone(1).createPatient(firstName: 'GroupA-2', lastName: 'A');

      // Group B creates data.
      await mesh.phone(3).createPatient(firstName: 'GroupB-1', lastName: 'B');
      await mesh.phone(4).createPatient(firstName: 'GroupB-2', lastName: 'B');

      // Sync within partition (only same-group messages get through).
      // Each phone's `lastAcked[esp32]` is now correctly advanced from
      // rows it has shipped — so within-group convergence is reached
      // and post-heal the incremental path will *not* spontaneously
      // re-ship those rows. This is intentional under the
      // post-Step-7 watermark semantics: incremental sync is
      // efficient (no redundant transmission), and convergence after
      // a partition is the explicit job of the anti-entropy round.
      await mesh.syncAll();
      await mesh.syncAll();

      // Heal partition.
      mesh.healPartition();

      // Anti-entropy round: every phone announces its digest. A peer that
      // detects a mismatch pages the announcer's leaf manifest, set-diffs it,
      // and pulls missing rows with `batch_row_request`. This is the production
      // recovery path after a partition heals.
      final relayId = mesh.relay!.deviceId;
      // First, run an incremental syncAll so rows above the
      // per-peer watermark propagate. Within-partition each phone
      // could not actually reach the relay, so its watermark is still
      // at 0 — `syncAll` ships everything on this first post-heal
      // round.
      await mesh.syncAll();
      await _drainUntilQuiet(mesh);
      // Then run anti-entropy rounds to mop up any rows the
      // watermark advance missed (e.g. rows whose lamport was
      // below another phone's already-set watermark).
      for (var r = 0; r < 4; r++) {
        for (var i = 0; i < mesh.phoneCount; i++) {
          await mesh.phone(i).syncEngine.announceDigest(relayId);
          await _drainUntilQuiet(mesh);
        }
      }

      // Verify convergence.
      final report = await mesh.verifyConvergence();
      expect(report.passed, isTrue, reason: report.mismatches.join('\n'));

      for (final snap in report.snapshots) {
        expect(snap.patientCount, 4,
            reason: '${snap.deviceName} should have 4 patients');
      }
    });
  });
}
