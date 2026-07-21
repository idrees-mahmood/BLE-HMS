// test/mesh/scenarios/merkle_convergence_test.dart
//
// Manifest convergence scenario — two-phone anti-entropy with K divergent
// rows on a 200-row shared baseline. Live reconciliation exchanges the O(N)
// leaf manifest, set-diffs it, then requests only the K divergent rows.
//
// Setup pattern mirrors `parent_match_convergence_test.dart`:
//   - Two virtual phones via `TestMesh` with `useRelay: false`. The
//     relay's queue-eviction / store-and-forward dynamics are out of
//     scope here; we want the manifest protocol observed in isolation so
//     a byte-count assertion is meaningful.
//   - Both phones pre-seed N=200 patients with identical content via
//     `seedIdenticalPatient(id, seed)` so their patient Merkle roots
//     match exactly before the test mutates anything.
//   - One phone (phoneA) calls `injectDivergentPatient` for K∈{1, 5,
//     50} of those IDs, breaking the root hash at exactly K leaves.
//   - A single anti-entropy round (phoneA announces; phoneB set-diffs)
//     converges the state.
//
// What we assert:
//   1. Post-round, both phones' patient sets are identical AND every
//      one of the K divergent rows on phoneB now carries phoneA's
//      content. (Convergence in one round.)
//   2. Total bytes-on-wire stays within an O(N manifest + K row payloads)
//      budget. This guards against duplicate paging or row transfer; it does
//      not claim that manifest exchange is sub-linear in table size.
//
// We do NOT run multiple rounds, do NOT exercise vital_signs or
// medical_records (both empty → their digests already agree → no
// manifest exchange), and do NOT touch the conflict-branch path (the divergent
// rows are direct content overwrites that the receiver fast-forwards
// because the inbound lamport is larger).
@Tags(['mesh', 'simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/testing/test_mesh.dart';

/// Number of identically-seeded patient rows that exist on both phones
/// before the test mutates anything. Chosen as a power-of-two-ish
/// midpoint: large enough to require several manifest pages, small enough
/// that the in-memory DB
/// finishes the round in well under a second.
const int kBaselineRows = 200;

/// Live manifest pages contain at most 32 leaf entries.
const int kManifestPageLimit = 32;

void main() {
  group('Scenario: manifest convergence at K divergent rows', () {
    late TestMesh mesh;

    setUp(() async {
      // Direct delivery — no relay. We want a deterministic byte count
      // for the budget assertion, which means no relay store-and-forward
      // duplication and no relay-side flooding. The mesh class still
      // wires up two fully-functional VirtualPhone instances.
      mesh = TestMesh(virtualPhoneCount: 2, useRelay: false);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    for (final K in const [1, 5, 50]) {
      test('K=$K divergent rows on a 200-row table converges in one round',
          () async {
        final a = mesh.phone(0);
        final b = mesh.phone(1);

        // Identical-baseline seed. Same (id, seed) on both phones →
        // bit-identical rows → identical leaf hashes → identical
        // Merkle root. Pre-condition: the patient digest agrees.
        final ids = <String>[
          for (var i = 0; i < kBaselineRows; i++)
            'P${i.toString().padLeft(4, '0')}'
        ];
        for (var i = 0; i < kBaselineRows; i++) {
          await a.seedIdenticalPatient(id: ids[i], seed: i);
          await b.seedIdenticalPatient(id: ids[i], seed: i);
        }
        final preA = await a.syncEngine.computeLocalDigests();
        final preB = await b.syncEngine.computeLocalDigests();
        expect(
          preA[DigestTable.patients],
          equals(preB[DigestTable.patients]),
          reason: 'baseline seed must produce identical patient roots; '
              'otherwise K-divergence is not isolating what we think',
        );

        // Inject K content-divergences on phoneA only. phoneA's leaf
        // hashes for these K IDs now differ from phoneB's.
        final divergedIds = ids.take(K).toList();
        for (var i = 0; i < K; i++) {
          await a.injectDivergentPatient(id: divergedIds[i], seed: i);
        }
        final midA = await a.syncEngine.computeLocalDigests();
        final midB = await b.syncEngine.computeLocalDigests();
        expect(midA[DigestTable.patients],
            isNot(equals(midB[DigestTable.patients])),
            reason: 'after K=$K divergent injections the patient roots '
                'must disagree, otherwise reconciliation has nothing to do');

        // Reset the byte counter on the bus so the budget assertion is
        // scoped to JUST the anti-entropy round, not the seeding phase.
        mesh.bus.totalBytesRouted = 0;
        mesh.bus.totalMessagesRouted = 0;
        mesh.bus.bytesByMessageType.clear();

        // Single anti-entropy round. phoneA announces its digest; phoneB sees
        // the mismatch, pages phoneA's leaf manifest, set-diffs it, requests
        // the K divergent rows in bounded batches, and applies the returned
        // data_updates. Because the in-process bus delivers events
        // synchronously via microtasks, by the time
        // `_drainUntilQuiet` returns the round is complete.
        await a.syncEngine.announceDigest(b.deviceId);
        await _drainUntilQuiet(mesh);

        // Convergence assertion: phoneB must now hold phoneA's
        // divergent content for every diverged ID.
        for (final id in divergedIds) {
          final aRow = await a.findPatient(id);
          final bRow = await b.findPatient(id);
          expect(aRow, isNotNull);
          expect(bRow, isNotNull);
          expect(
            bRow!.firstName,
            equals(aRow!.firstName),
            reason: 'phoneB row $id must adopt phoneA\'s divergent '
                'firstName after manifest reconciliation',
          );
          expect(bRow.rowLeafHash, equals(aRow.rowLeafHash),
              reason: 'phoneB leaf hash for $id must match phoneA\'s');
        }

        // Rows we did not touch must remain unchanged. Their hashes appear in
        // the manifest, but their full row payloads are not requested.
        for (final id in ids.skip(K)) {
          final aRow = await a.findPatient(id);
          final bRow = await b.findPatient(id);
          expect(bRow!.rowLeafHash, equals(aRow!.rowLeafHash),
              reason: 'untouched row $id must still match');
        }

        // Patient roots must agree post-round; this is the strict
        // compact equivalent of `expect(a, equals(b))` for the whole
        // table.
        final postA = await a.syncEngine.computeLocalDigests();
        final postB = await b.syncEngine.computeLocalDigests();
        expect(postA[DigestTable.patients], equals(postB[DigestTable.patients]),
            reason: 'post-round Merkle roots must agree — '
                'one anti-entropy round suffices for K=$K on N=200');

        // Byte budget: O(N) leaf metadata plus O(K) full row payloads. The
        // generous constants absorb JSON envelopes and the final
        // `batch_row_done`; this catches duplicate paging/transfer storms,
        // not whether manifests beat a full resend for every K.
        final manifestPages =
            (kBaselineRows + kManifestPageLimit - 1) ~/ kManifestPageLimit;
        final budget =
            (kBaselineRows * 160) + (manifestPages * 1500) + (K * 2000) + 3000;
        final used = mesh.bus.totalBytesRouted;
        expect(used, lessThan(budget),
            reason: 'K=$K used $used bytes; budget $budget bytes. '
                'Expected one O(N) manifest plus K=$K row payloads. '
                'By-message-type breakdown: '
                '${mesh.bus.bytesByMessageType}');

        // Sanity: divergent roots triggered the live manifest path.
        expect(
            mesh.bus.bytesByMessageType.containsKey('manifest_request'), isTrue,
            reason: 'K=$K must trigger at least one manifest_request');
      });
    }
  });
}

/// Pump the in-process bus until every phone has zero in-flight
/// handlers. Mirrors `_drainUntilQuiet` in `anti_entropy_test.dart`
/// (which runs the same manifest pipeline through a relay). 32 passes
/// is far above what's needed for one round on N=200 — empirically
/// 4-6 passes suffices — but keeps the bound documented.
Future<void> _drainUntilQuiet(TestMesh mesh) async {
  for (var i = 0; i < 32; i++) {
    for (final p in mesh.phones) {
      await p.drainPendingUpdates();
    }
    final anyPending = mesh.phones.any((p) => p.pendingUpdatesCount > 0);
    if (!anyPending) return;
  }
}
