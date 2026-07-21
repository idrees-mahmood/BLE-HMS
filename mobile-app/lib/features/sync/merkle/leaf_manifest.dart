/// Leaf-manifest reconciliation (2026-06-03).
///
/// Two peers reconcile a table by exchanging the full set of
/// `(rowId, leafHash)` pairs — the *manifest* — and set-diffing them,
/// rather than walking the per-table Merkle tree. The tree is balanced by
/// rank over PK-sorted (random-UUID) leaves, so the same tree path covers
/// different key intervals on two differently-sized trees; that makes any
/// `leafCount`-at-path divergence heuristic unreliable (see the bulk-walk
/// review, 2026-06-03). A manifest set-diff compares the *actual rows*, so
/// it is immune to that, with volume bounded by table size rather than by
/// the (unpredictable) divergence pattern.
library;

/// One row's identity + content fingerprint on the wire. `leafHash` is the
/// row's cached `row_leaf_hash` (32 hex chars), which already folds in the
/// `isDeleted` tombstone flag, so a delete shows up as a hash change and
/// reconciles like any other divergence.
class LeafManifestEntry {
  final String rowId;
  final String leafHash;

  const LeafManifestEntry({required this.rowId, required this.leafHash});

  Map<String, dynamic> toJson() => {'id': rowId, 'h': leafHash};

  factory LeafManifestEntry.fromJson(Map<String, dynamic> j) =>
      LeafManifestEntry(
        rowId: j['id'] as String,
        leafHash: j['h'] as String,
      );

  @override
  String toString() => 'LeafManifestEntry($rowId, $leafHash)';
}

/// The rowIds the local side must pull from the peer: every entry in the
/// peer's manifest that the local side lacks, or holds with a different
/// leaf hash. Rows the local side has that the peer lacks are intentionally
/// NOT returned — the peer's own (reciprocal) manifest sync pulls those
/// from us, so each direction ships only what its initiator is missing.
///
/// Order follows [peerManifest] so the caller can page the pull
/// deterministically.
List<String> manifestRowsToPull({
  required Map<String, String> localHashes,
  required List<LeafManifestEntry> peerManifest,
}) {
  final want = <String>[];
  for (final entry in peerManifest) {
    final localHash = localHashes[entry.rowId];
    if (localHash == null || localHash != entry.leafHash) {
      want.add(entry.rowId);
    }
  }
  return want;
}

// ── Wire messages (2026-06-03) ──────────────────────────────────────────
//
// Cursor pagination by `rowId`, not page index: the responder is stateless
// and rebuilds its tree per request, so a page *number* would shift its
// boundary if rows changed between pages. `afterId` + `baseRoot` keep the
// assembled manifest consistent (abort/restart if the root moves). Every
// request carries `targetDeviceId` because the ESP relay fans metadata to
// all phones except the sender — without a target, any phone could answer.

/// Initiator → responder: "send me your manifest for [table], the page of
/// up to [limit] entries with rowId > [afterId]". [afterId] null = first
/// page.
class ManifestRequest {
  final String requestId;
  final String table;
  final String? afterId;
  final int limit;
  final String targetDeviceId;

  const ManifestRequest({
    required this.requestId,
    required this.table,
    required this.afterId,
    required this.limit,
    required this.targetDeviceId,
  });

  Map<String, dynamic> toJson() => {
        'request_id': requestId,
        'table': table,
        'after_id': afterId,
        'limit': limit,
        'target_device_id': targetDeviceId,
      };

  factory ManifestRequest.fromJson(Map<String, dynamic> j) => ManifestRequest(
        requestId: j['request_id'] as String,
        table: j['table'] as String,
        afterId: j['after_id'] as String?,
        limit: j['limit'] as int,
        targetDeviceId: j['target_device_id'] as String,
      );
}

/// Responder → initiator: one page of the manifest. [baseRoot] is the
/// responder's current root hash for the table; the initiator records it
/// from the first page and restarts the pull if a later page reports a
/// different root (the dataset changed mid-pull). [hasMore] + [nextAfterId]
/// drive the cursor.
class ManifestPage {
  final String requestId;
  final String table;
  final String baseRoot;
  final String? afterId;
  final String? nextAfterId;
  final bool hasMore;
  final List<LeafManifestEntry> entries;

  const ManifestPage({
    required this.requestId,
    required this.table,
    required this.baseRoot,
    required this.afterId,
    required this.nextAfterId,
    required this.hasMore,
    required this.entries,
  });

  Map<String, dynamic> toJson() => {
        'request_id': requestId,
        'table': table,
        'base_root': baseRoot,
        'after_id': afterId,
        'next_after_id': nextAfterId,
        'has_more': hasMore,
        'entries': entries.map((e) => e.toJson()).toList(),
      };

  factory ManifestPage.fromJson(Map<String, dynamic> j) => ManifestPage(
        requestId: j['request_id'] as String,
        table: j['table'] as String,
        baseRoot: j['base_root'] as String,
        afterId: j['after_id'] as String?,
        nextAfterId: j['next_after_id'] as String?,
        hasMore: j['has_more'] as bool,
        entries: (j['entries'] as List)
            .map((e) =>
                LeafManifestEntry.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
      );
}

/// Initiator → responder: "send me exactly these rows". Capped at ≤40 ids
/// by the caller so each request yields at most a few `data_update` batches.
class BatchRowRequest {
  final String requestId;
  final String table;
  final List<String> rowIds;
  final String targetDeviceId;

  const BatchRowRequest({
    required this.requestId,
    required this.table,
    required this.rowIds,
    required this.targetDeviceId,
  });

  Map<String, dynamic> toJson() => {
        'request_id': requestId,
        'table': table,
        'row_ids': List<String>.from(rowIds),
        'target_device_id': targetDeviceId,
      };

  factory BatchRowRequest.fromJson(Map<String, dynamic> j) => BatchRowRequest(
        requestId: j['request_id'] as String,
        table: j['table'] as String,
        rowIds: (j['row_ids'] as List).cast<String>(),
        targetDeviceId: j['target_device_id'] as String,
      );
}

/// Responder → initiator: completion signal for a [BatchRowRequest]. The
/// initiator retries the request if this never arrives. [missingIds] are
/// rowIds the responder no longer holds (e.g. hard-deleted) so the
/// initiator can stop asking for them.
class BatchRowDone {
  final String requestId;
  final String table;
  final List<String> sentIds;
  final List<String> missingIds;

  const BatchRowDone({
    required this.requestId,
    required this.table,
    required this.sentIds,
    required this.missingIds,
  });

  Map<String, dynamic> toJson() => {
        'request_id': requestId,
        'table': table,
        'sent_ids': List<String>.from(sentIds),
        'missing_ids': List<String>.from(missingIds),
      };

  factory BatchRowDone.fromJson(Map<String, dynamic> j) => BatchRowDone(
        requestId: j['request_id'] as String,
        table: j['table'] as String,
        sentIds: (j['sent_ids'] as List).cast<String>(),
        missingIds: (j['missing_ids'] as List).cast<String>(),
      );
}
