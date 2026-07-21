import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/features/sync/merkle/leaf_manifest.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

/// Initiator side of manifest-exchange reconciliation (2026-06-03).
///
/// For one peer + table it pulls the peer's `(rowId, leafHash)` manifest
/// page by page (cursor by `afterId`, guarded by `baseRoot` so a dataset
/// change mid-pull restarts cleanly), set-diffs the assembled manifest
/// against the local tree, and pulls exactly the divergent rows in bounded
/// `batch_row_request`s. It settles — invoking [onSettled] so the engine
/// can stamp its per-peer cooldown — once every `batch_row_done` returns
/// (or a request gives up after exhausting retransmits). Replaces the
/// Merkle walk for divergent tables; the walk's path-vs-key fragility (a
/// rank-balanced tree over random UUIDs) is what the set-diff sidesteps.
///
/// One session at a time per coordinator (page one table at
/// a time to protect the single shared relay). Every request is
/// retransmitted on silence up to [maxRetries] — the phone↔ESP leg has no
/// app-layer ACK, and fire-and-forget would let a single lost frame stall
/// backfill until the next digest round.
class ManifestSyncCoordinator {
  final MerkleTreeBuilder _builder;
  final SyncTransport _transport;

  final String peerDeviceId;
  final String localDeviceId;

  /// Entries requested per manifest page. Kept conservatively below the
  /// ESP's 4096-byte reassembly/parse buffer (a 40-entry page is ~3.9 KB,
  /// with no headroom), so 32 by default. The responder
  /// also clamps independently.
  final int manifestPageLimit;

  /// Max rowIds per `batch_row_request`.
  final int maxBatchIds;

  /// How long to wait for a response (manifest_page / batch_row_done)
  /// before retransmitting the request. `Duration.zero` disables retry.
  final Duration requestTimeout;

  /// Max retransmits per request before giving up on the session.
  final int maxRetries;

  /// Max baseRoot-triggered restarts before the session aborts. A peer under
  /// sustained writes can change its dataset between every page, restarting
  /// the pull from page 0 indefinitely so it never settles — the per-peer
  /// cooldown never applies and the single shared relay is monopolised. This
  /// caps restarts; once exceeded the session settles and the next digest
  /// round retries when writes have quiesced.
  final int maxBaseRootRestarts;

  final void Function(String table)? onSettled;

  _Session? _active;
  final List<String> _queue = [];
  String _queueTarget = '';

  ManifestSyncCoordinator({
    required MerkleTreeBuilder builder,
    required SyncTransport transport,
    required this.peerDeviceId,
    this.localDeviceId = '',
    this.manifestPageLimit = 32,
    this.maxBatchIds = 32,
    this.requestTimeout = const Duration(seconds: 4),
    this.maxRetries = 3,
    this.maxBaseRootRestarts = 5,
    this.onSettled,
  })  : _builder = builder,
        _transport = transport;

  /// Whether a manifest session is in flight or queued for this peer.
  bool get isActive => _active != null || _queue.isNotEmpty;

  /// Sync each of [tables] against [targetDeviceId], one at a time.
  Future<void> startTables(List<String> tables, String targetDeviceId) async {
    _queueTarget = targetDeviceId;
    for (final t in tables) {
      if (t != _active?.table && !_queue.contains(t)) _queue.add(t);
    }
    if (_active == null) await _startNext();
  }

  Future<void> _startNext() async {
    if (_queue.isEmpty) return;
    final table = _queue.removeAt(0);
    await start(table: table, targetDeviceId: _queueTarget);
  }

  /// Begin pulling [table]'s manifest from the peer whose app device id is
  /// [targetDeviceId].
  Future<void> start({
    required String table,
    required String targetDeviceId,
  }) async {
    _active = _Session(
      table: table,
      targetDeviceId: targetDeviceId,
      requestId: UuidGenerator.generate(),
    );
    await _requestPage(afterId: null);
  }

  /// A manifest page arrived. Assemble it, advance the cursor, or — on the
  /// final page — diff and pull. Stale/mismatched pages are ignored.
  Future<void> onManifestPage(ManifestPage page) async {
    final s = _active;
    if (s == null || page.requestId != s.requestId || page.table != s.table) {
      return;
    }
    // Reject a delayed page from a prior cursor position — folding it in
    // would skip the rows between it and the cursor we're now awaiting.
    // Do not cancel the live page timer for a stale page.
    if (page.afterId != s.pageAfterId) return;
    s.pageTimer?.cancel();

    if (s.baseRoot == null) {
      s.baseRoot = page.baseRoot;
    } else if (s.baseRoot != page.baseRoot) {
      // The responder's dataset changed between pages. Restart from page 0
      // under a FRESH requestId so any old in-flight pages are rejected —
      // unless the restart budget is spent, in which case give up so the
      // session settles (the next digest round retries once writes quiesce).
      if (s.baseRootRestarts >= maxBaseRootRestarts) {
        debugPrint('[MANIFEST] ${s.table}: baseRoot changed on every page past '
            'the $maxBaseRootRestarts-restart budget — aborting, will retry '
            'next digest round');
        _abort(s);
        return;
      }
      s.baseRootRestarts += 1;
      s.entries.clear();
      s.baseRoot = null;
      s.requestId = UuidGenerator.generate();
      await _requestPage(afterId: null);
      return;
    }

    s.entries.addAll(page.entries);

    if (page.hasMore) {
      await _requestPage(afterId: page.nextAfterId);
    } else {
      try {
        await _completePull(s);
      } catch (e) {
        debugPrint('[MANIFEST] completePull failed for ${s.table}: $e '
            '— aborting session');
        _abort(s);
      }
    }
  }

  /// A batch shipment finished. When the last outstanding batch is done the
  /// session settles.
  Future<void> onBatchRowDone(BatchRowDone done) async {
    final s = _active;
    if (s == null || done.table != s.table) return;
    // Ignore a stale/unknown done so it can't prematurely settle the
    // current session.
    if (!s.pendingBatches.contains(done.requestId)) return;
    s.batchRetries.remove(done.requestId)?.timer?.cancel();
    s.pendingBatches.remove(done.requestId);
    if (s.pulling && s.pendingBatches.isEmpty) _settle(s);
  }

  /// Cancel all in-flight timers (peer disconnect / engine shutdown / test
  /// teardown) so no stray retransmit fires into a closed transport.
  void dispose() {
    final s = _active;
    if (s != null) _cancelTimers(s);
    _active = null;
    _queue.clear();
  }

  // ── page pull ──────────────────────────────────────────────────────────

  Future<void> _requestPage({required String? afterId}) async {
    final s = _active!;
    s.pageAfterId = afterId;
    s.pageAttempts = 0;
    await _transmitPage(s);
  }

  Future<void> _transmitPage(_Session s) async {
    final req = ManifestRequest(
      requestId: s.requestId,
      table: s.table,
      afterId: s.pageAfterId,
      limit: manifestPageLimit,
      targetDeviceId: s.targetDeviceId,
    );
    // Arm the retry BEFORE sending so a thrown send still has a pending
    // retransmit; swallow+log the send error rather than leaving an
    // unhandled future (the timer drives recovery).
    _armPageTimer(s);
    try {
      await _send(BleConstants.messageTypeManifestRequest, req.toJson());
    } catch (e) {
      debugPrint('[MANIFEST] manifest_request send failed: $e '
          '— retrying on timeout');
    }
  }

  void _armPageTimer(_Session s) {
    s.pageTimer?.cancel();
    if (requestTimeout <= Duration.zero) return;
    s.pageTimer = Timer(requestTimeout, () {
      if (s.pageAttempts >= maxRetries) {
        s.pageTimer = null;
        _abort(s); // give up — settle so the next digest round retries
        return;
      }
      s.pageAttempts += 1;
      unawaited(_transmitPage(s));
    });
  }

  // ── row pull ───────────────────────────────────────────────────────────

  Future<void> _completePull(_Session s) async {
    final tree = await _builder.buildFromTable(s.table);
    final localHashes = <String, String>{
      for (final l in tree.leaves) l.rowId: l.leafHash,
    };
    final want = manifestRowsToPull(
      localHashes: localHashes,
      peerManifest: s.entries,
    );
    if (want.isEmpty) {
      _settle(s);
      return;
    }
    s.pulling = true;
    for (var i = 0; i < want.length; i += maxBatchIds) {
      final ids = want.skip(i).take(maxBatchIds).toList();
      final reqId = UuidGenerator.generate();
      final req = BatchRowRequest(
        requestId: reqId,
        table: s.table,
        rowIds: ids,
        targetDeviceId: s.targetDeviceId,
      );
      s.pendingBatches.add(reqId);
      s.batchRetries[reqId] = _BatchRetry(req);
      await _transmitBatch(s, reqId);
    }
  }

  Future<void> _transmitBatch(_Session s, String reqId) async {
    final r = s.batchRetries[reqId];
    if (r == null) return;
    _armBatchTimer(s, reqId);
    try {
      await _send(BleConstants.messageTypeBatchRowRequest, r.req.toJson());
    } catch (e) {
      debugPrint('[MANIFEST] batch_row_request send failed: $e '
          '— retrying on timeout');
    }
  }

  void _armBatchTimer(_Session s, String reqId) {
    final r = s.batchRetries[reqId];
    if (r == null) return;
    r.timer?.cancel();
    if (requestTimeout <= Duration.zero) return;
    r.timer = Timer(requestTimeout, () {
      if (r.attempts >= maxRetries) {
        // Give up on this batch so the session can still settle; the next
        // digest round re-detects any rows it never delivered.
        r.timer = null;
        s.batchRetries.remove(reqId);
        s.pendingBatches.remove(reqId);
        if (s.pulling && s.pendingBatches.isEmpty) _settle(s);
        return;
      }
      r.attempts += 1;
      unawaited(_transmitBatch(s, reqId));
    });
  }

  // ── lifecycle ────────────────────────────────────────────────────────────

  void _abort(_Session s) {
    _cancelTimers(s);
    _settle(s);
  }

  void _settle(_Session s) {
    _cancelTimers(s);
    if (identical(_active, s)) _active = null;
    onSettled?.call(s.table);
    // Advance to the next queued table. `isActive` stays true through this
    // gap (the queue is non-empty), so the engine's duplicate-suppression
    // guard still holds.
    if (_active == null && _queue.isNotEmpty) unawaited(_startNext());
  }

  void _cancelTimers(_Session s) {
    s.pageTimer?.cancel();
    s.pageTimer = null;
    for (final r in s.batchRetries.values) {
      r.timer?.cancel();
    }
    s.batchRetries.clear();
  }

  Future<void> _send(String type, Map<String, dynamic> payload) async {
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: type,
      senderDeviceId: localDeviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: payload,
    );
    await _transport.sendMessage(peerDeviceId, msg);
  }
}

class _Session {
  final String table;
  final String targetDeviceId;

  /// Mutable: minted fresh on a baseRoot-triggered restart so old in-flight
  /// pages (carrying the prior id) are rejected.
  String requestId;

  String? baseRoot;

  /// Count of baseRoot-triggered restarts so far; bounded by
  /// [ManifestSyncCoordinator.maxBaseRootRestarts] to prevent a livelock
  /// when the peer is written to continuously during the pull.
  int baseRootRestarts = 0;

  final List<LeafManifestEntry> entries = [];
  final Set<String> pendingBatches = {};
  bool pulling = false;

  // Retransmit bookkeeping.
  String? pageAfterId;
  int pageAttempts = 0;
  Timer? pageTimer;
  final Map<String, _BatchRetry> batchRetries = {};

  _Session({
    required this.table,
    required this.targetDeviceId,
    required this.requestId,
  });
}

class _BatchRetry {
  final BatchRowRequest req;
  int attempts = 0;
  Timer? timer;
  _BatchRetry(this.req);
}
