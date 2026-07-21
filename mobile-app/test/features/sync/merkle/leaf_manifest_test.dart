// Tests for the leaf-manifest set-diff — the core of manifest-exchange
// reconciliation (2026-06-03). Two peers reconcile a table by swapping
// (rowId, leafHash) manifests and pulling exactly the rows that differ,
// instead of walking the rank-balanced Merkle tree (whose path-vs-key
// mismatch makes leafCount heuristics unreliable). This file covers the
// pure diff; transport/pagination live elsewhere.

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/merkle/leaf_manifest.dart';

void main() {
  group('manifestRowsToPull', () {
    test('pulls rows the local side lacks entirely', () {
      final want = manifestRowsToPull(
        localHashes: {'P1': 'aa'},
        peerManifest: const [
          LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
          LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
          LeafManifestEntry(rowId: 'P3', leafHash: 'cc'),
        ],
      );
      expect(want, ['P2', 'P3']);
    });

    test('pulls rows held locally but with a different hash', () {
      final want = manifestRowsToPull(
        localHashes: {'P1': 'aa', 'P2': 'OLD'},
        peerManifest: const [
          LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
          LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
        ],
      );
      expect(want, ['P2']);
    });

    test('does not pull rows already held with a matching hash', () {
      final want = manifestRowsToPull(
        localHashes: {'P1': 'aa', 'P2': 'bb'},
        peerManifest: const [
          LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
          LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
        ],
      );
      expect(want, isEmpty);
    });

    test('local-only rows are not pulled (the peer reciprocates)', () {
      // P9 exists locally but not in the peer manifest → not our job to
      // pull; the peer's own manifest sync will pull it from us.
      final want = manifestRowsToPull(
        localHashes: {'P1': 'aa', 'P9': 'zz'},
        peerManifest: const [
          LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
        ],
      );
      expect(want, isEmpty);
    });

    test('empty local → pulls the entire peer manifest', () {
      final want = manifestRowsToPull(
        localHashes: const {},
        peerManifest: const [
          LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
          LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
        ],
      );
      expect(want, ['P1', 'P2']);
    });

    test('entry JSON round-trips', () {
      final e = LeafManifestEntry(rowId: 'P1', leafHash: 'aa' * 16);
      final back = LeafManifestEntry.fromJson(e.toJson());
      expect(back.rowId, 'P1');
      expect(back.leafHash, 'aa' * 16);
    });
  });

  group('manifest protocol messages round-trip', () {
    test('ManifestRequest (cursor + target)', () {
      const r = ManifestRequest(
        requestId: 'r1',
        table: 'patients',
        afterId: 'P3',
        limit: 40,
        targetDeviceId: 'phB',
      );
      final back = ManifestRequest.fromJson(r.toJson());
      expect(back.requestId, 'r1');
      expect(back.table, 'patients');
      expect(back.afterId, 'P3');
      expect(back.limit, 40);
      expect(back.targetDeviceId, 'phB');
      // afterId null (first page) survives.
      final first = const ManifestRequest(
        requestId: 'r1',
        table: 'patients',
        afterId: null,
        limit: 40,
        targetDeviceId: 'phB',
      );
      expect(ManifestRequest.fromJson(first.toJson()).afterId, isNull);
    });

    test('ManifestPage (baseRoot + cursor + entries)', () {
      final p = ManifestPage(
        requestId: 'r1',
        table: 'patients',
        baseRoot: 'ab' * 16,
        afterId: null,
        nextAfterId: 'P2',
        hasMore: true,
        entries: const [
          LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
          LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
        ],
      );
      final back = ManifestPage.fromJson(p.toJson());
      expect(back.requestId, 'r1');
      expect(back.baseRoot, 'ab' * 16);
      expect(back.afterId, isNull);
      expect(back.nextAfterId, 'P2');
      expect(back.hasMore, isTrue);
      expect(back.entries.map((e) => e.rowId), ['P1', 'P2']);
      expect(back.entries.map((e) => e.leafHash), ['aa', 'bb']);
    });

    test('BatchRowRequest', () {
      const r = BatchRowRequest(
        requestId: 'r2',
        table: 'medical_records',
        rowIds: ['M1', 'M2', 'M3'],
        targetDeviceId: 'phB',
      );
      final back = BatchRowRequest.fromJson(r.toJson());
      expect(back.requestId, 'r2');
      expect(back.table, 'medical_records');
      expect(back.rowIds, ['M1', 'M2', 'M3']);
      expect(back.targetDeviceId, 'phB');
    });

    test('BatchRowDone (sent + missing)', () {
      const d = BatchRowDone(
        requestId: 'r2',
        table: 'medical_records',
        sentIds: ['M1', 'M3'],
        missingIds: ['M2'],
      );
      final back = BatchRowDone.fromJson(d.toJson());
      expect(back.requestId, 'r2');
      expect(back.table, 'medical_records');
      expect(back.sentIds, ['M1', 'M3']);
      expect(back.missingIds, ['M2']);
    });
  });
}
