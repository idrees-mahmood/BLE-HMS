import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/features/sync/merkle/merkle_message.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';

/// Dormant legacy-compatibility coordinator for the positional Merkle walk.
/// Live reconciliation uses `ManifestSyncCoordinator` instead.
///
/// **Stateless on both sides.** Every `merkle_walk_request` is
/// self-contained (table + binary path); the responder rebuilds its
/// Merkle tree from disk on each request and replies — no per-walk
/// state is persisted. On the initiator side, the coordinator only
/// holds the in-memory bookkeeping needed to route inbound
/// `merkle_walk_response` messages back into the right `Future`
/// (mostly for tests/telemetry); a process restart simply abandons any
/// in-flight walk; a legacy peer may restart it from scratch.
///
/// Three entry points:
///
/// - [start]: kick off a walk against the peer when local root != remote
///   root.
/// - [onWalkResponse]: handle a peer reply — compare against the local
///   tree at the response's path and either recurse (internal mismatch)
///   or emit a `row_request` (leaf mismatch).
/// - [onWalkRequest]: peer asks for the node at a path — recompute and
///   reply.
///
/// The coordinator is intentionally short-lived in scope: one logical
/// instance per `(table, peer)` is created on demand by the engine.
/// Because it's stateless, no cleanup is required when the walk
/// terminates.
class MerkleWalkCoordinator {
  final MerkleTreeBuilder _builder;
  final SyncTransport _transport;
  final String peerDeviceId;
  final String localDeviceId;

  /// Tables this coordinator has issued an outbound `merkle_walk_request`
  /// for since construction. Used by tests to verify that no walk was
  /// kicked off when roots already agreed. Phase D will replace this
  /// with the telemetry emitter.
  final Set<String> _activeWalks = <String>{};

  /// Phase D test-harness hook. Nullable so production builds and most
  /// unit tests leave this off; the harness wires one in via
  /// [setDebugEmitter] on the parent [SyncEngine] which forwards a
  /// reference here. Used to surface `merkle_walk_request_sent`,
  /// `merkle_walk_response_received`, `row_request_sent`, and the
  /// aggregate `merkle_walk_round` envelope per peer.
  DebugEventEmitter? _debugEmitter;
  // ignore: use_setters_to_change_properties
  void setDebugEmitter(DebugEventEmitter? emitter) {
    _debugEmitter = emitter;
  }

  /// Per-peer walk-round bookkeeping. Walks are stateless
  /// on the wire so there's no explicit "round end" frame. We treat a
  /// round as bounded by N seconds of silence on this peer after the
  /// last walk-related message — when the timer fires we emit
  /// `merkle_walk_round` with the aggregated counters and reset.
  _WalkRound? _currentRound;
  Timer? _roundCompletionTimer;

  /// Visible for testing — how long the round-complete timer waits for
  /// further activity before flushing the aggregate event. Defaults
  /// to two seconds; tests override to a shorter value to keep the
  /// suite fast.
  final Duration roundQuietWindow;

  /// Per-request retransmit budget for the un-acknowledged phone↔ESP leg
  /// (root cause of the 2026-06-02 `medical_records` backfill stall). The
  /// walk frames ride best-effort BLE notify with no app-layer ACK; the
  /// walk used to be fire-and-forget, so a single dropped
  /// `merkle_walk_request`/`response` silently wedged a subtree until the
  /// next eligible digest round (cooldown-throttled to minutes).
  /// [walkRetryTimeout] is how long to wait for a response at a given
  /// `(table, path)` before resending; [walkMaxRetries] caps the resends
  /// so a genuinely unreachable peer cannot drive an unbounded send loop.
  /// Production defaults are conservative; tests inject a short timeout
  /// and a small budget. Set [walkRetryTimeout] to `Duration.zero` to
  /// disable retransmit entirely (restores the legacy fire-and-forget
  /// behaviour).
  final Duration walkRetryTimeout;
  final int walkMaxRetries;

  /// Bulk-pull trigger. When our local subtree under a divergent path is
  /// empty and the peer's subtree there holds more than this many leaves,
  /// fetch the whole subtree with one `bulk_subtree_request` instead of
  /// bisecting it leaf-by-leaf. An internal node always covers ≥2 leaves,
  /// so the default of 1 bulks every wholly-missing subtree; raise it to
  /// keep small missing subtrees on the precise walk.
  final int walkBulkThreshold;

  /// In-flight walk requests awaiting a response, keyed by
  /// `"$table|$path"`. Each holds a one-shot retransmit timer that is
  /// cancelled the moment a matching [onWalkResponse] arrives, and that
  /// re-arms itself up to [walkMaxRetries] times before giving up.
  final Map<String, _PendingWalk> _pendingWalks = <String, _PendingWalk>{};

  /// Invoked once a walk has fully settled — every outstanding request
  /// has been answered or has exhausted its retransmit budget. The engine
  /// uses this to stamp its per-peer reconciliation cooldown at walk
  /// *completion* rather than at walk start, so a stalled walk cannot
  /// block its own recovery.
  final void Function()? _onWalksSettled;

  /// True between the first walk_request of a round and the moment the
  /// pending set next drains to empty. Guards [_maybeSettled] so the
  /// settle callback fires exactly once per round.
  bool _walkInFlight = false;

  MerkleWalkCoordinator({
    required MerkleTreeBuilder builder,
    required SyncTransport transport,
    required this.peerDeviceId,
    this.localDeviceId = '',
    DebugEventEmitter? debugEmitter,
    this.roundQuietWindow = const Duration(seconds: 2),
    this.walkRetryTimeout = const Duration(seconds: 3),
    this.walkMaxRetries = 3,
    this.walkBulkThreshold = 1,
    void Function()? onWalksSettled,
  })  : _builder = builder,
        _transport = transport,
        _debugEmitter = debugEmitter,
        _onWalksSettled = onWalksSettled;

  /// Whether a bisection walk is currently in flight for this peer — i.e.
  /// at least one walk_request is still awaiting a response or retransmit.
  /// The engine checks this to avoid starting a duplicate concurrent walk
  /// for the same peer.
  bool get isWalkActive => _pendingWalks.isNotEmpty;

  /// Visible for testing: which tables this coordinator has sent at
  /// least one walk_request for. Drained when no walks have been
  /// triggered.
  Set<String> get activeWalks => Set.unmodifiable(_activeWalks);

  /// Initiator entrypoint. Called by [SyncEngine.handleDigestAnnounce]
  /// when the peer's root for [table] differs from ours. No-op when
  /// the roots agree (defence-in-depth — the caller already checks
  /// this, but a redundant guard here keeps the coordinator safe to
  /// call from misbehaving wiring).
  Future<void> start({
    required String table,
    required String remoteRoot,
  }) async {
    final tree = await _builder.buildFromTable(table);
    if (tree.rootHash == remoteRoot) {
      debugPrint('[MERKLE_WALK] start($table, peer=$peerDeviceId): roots '
          'already agree — no walk needed');
      return;
    }
    // Phase D telemetry: a non-trivial round is starting on this peer
    // for this table. Lazily create the round bookkeeping and stamp the
    // start so the eventual `merkle_walk_round` can report duration_ms.
    _beginOrExtendRound(table);
    _activeWalks.add(table);
    await _sendWalkRequest(
      table: table,
      path: const <int>[],
      expectedNodeHash: remoteRoot,
    );
  }

  /// Initiator-side handler: peer answered our walk request. Compare
  /// against our local tree and either recurse, terminate at a leaf, or
  /// note the asymmetric-subtree case for telemetry.
  Future<void> onWalkResponse(MerkleWalkResponse resp) async {
    final key = _walkKey(resp.table, resp.path);
    // Stop retransmitting this request, but keep its pending entry alive
    // until we've decided whether it spawns child requests — otherwise the
    // pending set could look momentarily empty mid-recursion and fire the
    // settle callback before the walk has actually finished.
    _pendingWalks[key]?.cancel();

    // Phase D telemetry: surface the response — its kind and the
    // JSON-encoded byte cost — and refresh the round-completion timer.
    final respBytes = utf8.encode(jsonEncode(resp.toJson())).length;
    _debugEmitter?.emit(
      eventType: 'merkle_walk_response_received',
      lamport: 0,
      payload: {
        'table': resp.table,
        'path': resp.path,
        'kind': resp.isInternal
            ? 'internal'
            : resp.isLeaf
                ? 'leaf'
                : 'empty',
        'byte_size': respBytes,
      },
    );
    _beginOrExtendRound(resp.table, walkBytesDelta: respBytes);

    final tree = await _builder.buildFromTable(resp.table);
    final localHash = tree.nodeAt(resp.path);

    if (resp.isInternal) {
      // If we hold nothing under this divergent subtree while the peer
      // holds a whole subtree there, pull it in one bulk request rather
      // than bisecting into O(leafCount) round-trips — the traffic that
      // overflows the relay queue and the phone RX buffer. Dedup discards
      // any rows we already have.
      final localLeafCount = _leafRange(resp.path, tree).length;
      if (localLeafCount == 0 && resp.leafCount > walkBulkThreshold) {
        await _sendBulkSubtreeRequest(table: resp.table, path: resp.path);
      } else {
        // Internal node: bisect by comparing each child.
        final localLeft = tree.nodeAt([...resp.path, 0]);
        final localRight = tree.nodeAt([...resp.path, 1]);
        final emptyPlaceholder = '0' * 32;
        if (resp.leftHash != localLeft && resp.leftHash != emptyPlaceholder) {
          await _sendWalkRequest(
            table: resp.table,
            path: [...resp.path, 0],
            expectedNodeHash: resp.leftHash!,
          );
        }
        if (resp.rightHash != localRight &&
            resp.rightHash != emptyPlaceholder) {
          await _sendWalkRequest(
            table: resp.table,
            path: [...resp.path, 1],
            expectedNodeHash: resp.rightHash!,
          );
        }
      }
    } else if (resp.isLeaf) {
      // Terminal leaf: the peer has a leaf at this path. Compare with our
      // local hash at the same path. If they disagree (or we have no leaf
      // here), pull the row.
      if (localHash != resp.leafHash) {
        await _sendRowRequest(table: resp.table, rowId: resp.rowId!);
      }
    } else {
      // Empty subtree on the responder. If we have leaves here, we hold
      // rows the peer lacks — but the peer reciprocates by running
      // its own walk against our root, so we
      // need not push anything from this side. Recorded for telemetry.
      debugPrint('[MERKLE_WALK] empty-subtree from $peerDeviceId at '
          '${resp.table}/${resp.path} — peer will reciprocate');
    }

    // Node processed: retire its pending entry and, if nothing else is
    // outstanding, signal that the walk has settled.
    _pendingWalks.remove(key);
    _maybeSettled();
  }

  /// Responder-side handler: peer asked for the node at [req.path].
  /// Rebuild our local tree (stateless: every request gets a fresh
  /// build) and return the node — leaf, internal, or empty.
  Future<MerkleWalkResponse> onWalkRequest(MerkleWalkRequest req) async {
    final tree = await _builder.buildFromTable(req.table);
    return _nodeResponseFor(tree, req.table, req.path);
  }

  /// Same as [onWalkRequest] but accepts an already-built tree — used by
  /// the engine to amortise the tree build across multiple walks in
  /// the same digest round if it ever wants to.
  MerkleWalkResponse responseFromTree(
    MerkleTree tree,
    String table,
    List<int> path,
  ) =>
      _nodeResponseFor(tree, table, path);

  /// Responder-side: the primary keys of every leaf under [path] in our
  /// local tree for [table], in PK-sorted order. Used to fulfil a
  /// `bulk_subtree_request` by telling the engine exactly which rows to
  /// ship. An out-of-range / empty subtree yields an empty list.
  Future<List<String>> leafRowIdsUnder(String table, List<int> path) async {
    final tree = await _builder.buildFromTable(table);
    final range = _leafRange(path, tree);
    final ids = <String>[];
    for (var i = range.start; i < range.end; i++) {
      final leaf = tree.leafAt(i);
      if (leaf != null) ids.add(leaf.rowId);
    }
    return ids;
  }

  MerkleWalkResponse _nodeResponseFor(
    MerkleTree tree,
    String table,
    List<int> path,
  ) {
    if (tree.leafCount == 0) {
      return MerkleWalkResponse.empty(table: table, path: path);
    }
    final ourHash = tree.nodeAt(path);
    if (ourHash.isEmpty) {
      return MerkleWalkResponse.empty(table: table, path: path);
    }
    // Terminal-at-leaf detection: either we've walked at least
    // `tree.height` steps, or the subtree under `path` contains
    // exactly one leaf. The latter handles the odd-leaf promotion
    // case where `nodeAt(path)` returns a leaf hash before
    // `path.length` reaches `tree.height`.
    final range = _leafRange(path, tree);
    if (range.length == 1) {
      final leaf = tree.leaves[range.start];
      return MerkleWalkResponse.leaf(
        table: table,
        path: path,
        rowId: leaf.rowId,
        leafHash: leaf.leafHash,
      );
    }
    // Internal node — return both children, using a 32-hex-zeros
    // placeholder when the right child is past the end of an
    // odd-width level (so the initiator can recognise the asymmetry).
    final leftHash = tree.nodeAt([...path, 0]);
    final rightHash = tree.nodeAt([...path, 1]);
    return MerkleWalkResponse.internal(
      table: table,
      path: path,
      leftHash: leftHash.isEmpty ? '0' * 32 : leftHash,
      rightHash: rightHash.isEmpty ? '0' * 32 : rightHash,
      leafCount: range.length,
    );
  }

  // ── helpers ────────────────────────────────────────────────────────

  Future<void> _sendWalkRequest({
    required String table,
    required List<int> path,
    required String expectedNodeHash,
  }) async {
    _walkInFlight = true;
    final key = _walkKey(table, path);
    _pendingWalks.remove(key)?.cancel();
    final pending = _PendingWalk(
      table: table,
      path: List<int>.unmodifiable(path),
      expectedNodeHash: expectedNodeHash,
    );
    _pendingWalks[key] = pending;
    await _transmitWalk(pending);
  }

  /// Emit one `merkle_walk_request` for [pending] and arm its retransmit
  /// timer. Shared by the initial send and every retry so the wire bytes
  /// and telemetry are identical across attempts.
  Future<void> _transmitWalk(_PendingWalk pending) async {
    final req = MerkleWalkRequest(
      table: pending.table,
      path: pending.path,
      expectedNodeHash: pending.expectedNodeHash,
    );
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeMerkleWalkRequest,
      senderDeviceId: localDeviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: req.toJson(),
    );
    // Phase D telemetry: surface the outbound walk request.
    final reqBytes = utf8.encode(jsonEncode(msg.toJson())).length;
    _debugEmitter?.emit(
      eventType: 'merkle_walk_request_sent',
      lamport: 0,
      payload: {
        'table': pending.table,
        'path': pending.path,
        'byte_size': reqBytes,
      },
    );
    _beginOrExtendRound(pending.table, walkBytesDelta: reqBytes);
    _armWalkRetry(pending);
    await _transport.sendMessage(peerDeviceId, msg);
  }

  /// (Re)arm the retransmit timer for [pending]. Each fire resends the
  /// same frame and counts against [walkMaxRetries]; once the budget is
  /// exhausted (or retry is disabled) the entry is dropped so the walk
  /// gives up cleanly rather than looping forever.
  void _armWalkRetry(_PendingWalk pending) {
    pending.timer?.cancel();
    if (walkRetryTimeout <= Duration.zero) {
      // Retry disabled (legacy fire-and-forget) — drop tracking for this
      // request without signalling settlement.
      _pendingWalks.remove(_walkKey(pending.table, pending.path));
      return;
    }
    if (pending.attempts >= walkMaxRetries) {
      debugPrint('[MERKLE_WALK] giving up on ${pending.table}/'
          '${pending.path} after ${pending.attempts} retransmit(s) — '
          'peer $peerDeviceId unresponsive');
      _pendingWalks.remove(_walkKey(pending.table, pending.path));
      // A given-up request counts as settled for cooldown purposes — the
      // engine is then free to retry the whole walk on a later round.
      _maybeSettled();
      return;
    }
    pending.timer = Timer(walkRetryTimeout, () {
      pending.attempts += 1;
      // Fire-and-forget, mirroring the original send semantics.
      _transmitWalk(pending);
    });
  }

  /// Fire [_onWalksSettled] when the pending set drains, exactly once per
  /// round (guarded by [_walkInFlight]).
  void _maybeSettled() {
    if (_pendingWalks.isEmpty && _walkInFlight) {
      _walkInFlight = false;
      _onWalksSettled?.call();
    }
  }

  static String _walkKey(String table, List<int> path) =>
      '$table|${path.join(',')}';

  /// Ask the peer to ship every row under [path] in one shot (returned as
  /// batched `data_update`s). Fire-and-forget — if the response is lost,
  /// the next digest round re-detects the divergence and re-issues it.
  Future<void> _sendBulkSubtreeRequest({
    required String table,
    required List<int> path,
  }) async {
    final req = BulkSubtreeRequest(table: table, path: path);
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeBulkSubtreeRequest,
      senderDeviceId: localDeviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: req.toJson(),
    );
    final reqBytes = utf8.encode(jsonEncode(msg.toJson())).length;
    _debugEmitter?.emit(
      eventType: 'bulk_subtree_request_sent',
      lamport: 0,
      payload: {'table': table, 'path': path, 'byte_size': reqBytes},
    );
    _beginOrExtendRound(table, walkBytesDelta: reqBytes);
    await _transport.sendMessage(peerDeviceId, msg);
  }

  Future<void> _sendRowRequest({
    required String table,
    required String rowId,
  }) async {
    final req = RowRequest(table: table, rowId: rowId);
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeRowRequest,
      senderDeviceId: localDeviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: req.toJson(),
    );
    // Phase D telemetry: surface the outbound row request.
    final reqBytes = utf8.encode(jsonEncode(msg.toJson())).length;
    _debugEmitter?.emit(
      eventType: 'row_request_sent',
      lamport: 0,
      payload: {
        'table': table,
        'row_id': rowId,
        'byte_size': reqBytes,
      },
    );
    _beginOrExtendRound(table, rowBytesDelta: reqBytes);
    await _transport.sendMessage(peerDeviceId, msg);
  }

  /// Round bookkeeping: open the round if not started, record the table
  /// in the round's table set, accumulate byte counters, and (re)arm
  /// the silence timer that flushes the aggregate `merkle_walk_round`.
  void _beginOrExtendRound(
    String table, {
    int walkBytesDelta = 0,
    int rowBytesDelta = 0,
  }) {
    final emitter = _debugEmitter;
    if (emitter == null) return; // No-op when telemetry isn't wired.
    final round = _currentRound ??=
        _WalkRound(startedAtMs: DateTime.now().millisecondsSinceEpoch);
    round.tables.add(table);
    round.walkBytes += walkBytesDelta;
    round.rowBytes += rowBytesDelta;
    _roundCompletionTimer?.cancel();
    _roundCompletionTimer = Timer(roundQuietWindow, _flushRound);
  }

  void _flushRound() {
    final round = _currentRound;
    final emitter = _debugEmitter;
    if (round == null || emitter == null) return;
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    emitter.emit(
      eventType: 'merkle_walk_round',
      lamport: 0,
      payload: {
        'peer_device_id': peerDeviceId,
        'tables': round.tables.toList()..sort(),
        'total_walk_bytes': round.walkBytes,
        'total_row_bytes': round.rowBytes,
        'duration_ms': nowMs - round.startedAtMs,
      },
    );
    _currentRound = null;
  }

  /// Phase D harness hook: flush any pending walk-round aggregate
  /// immediately. The director calls this on test end so we don't have
  /// to wait the full quiet window for the final round to be emitted.
  void flushPendingRound() {
    _roundCompletionTimer?.cancel();
    _flushRound();
  }

  /// Cancel every in-flight retransmit timer and the telemetry round
  /// timer. Call on peer disconnect, engine shutdown, or test teardown so
  /// no stray `merkle_walk_request` fires into a closed transport.
  void dispose() {
    for (final pending in _pendingWalks.values) {
      pending.cancel();
    }
    _pendingWalks.clear();
    _roundCompletionTimer?.cancel();
  }

  /// Compute the (start, end) range of leaf indices under [path]
  /// given the tree's leaf count. Mirrors the level-by-level pairing
  /// performed in [MerkleTree.fromLeaves]: each level has width
  /// `ceil(prev/2)`, with an odd-position trailing node promoted
  /// unchanged. The width of the level a path lands at therefore
  /// dictates which contiguous leaf range that node represents.
  _LeafRange _leafRange(List<int> path, MerkleTree tree) {
    final leafCount = tree.leafCount;
    if (leafCount == 0) return const _LeafRange(0, 0);
    // Compute the width of every level bottom-up, then descend.
    final widths = <int>[leafCount];
    while (widths.last > 1) {
      widths.add((widths.last + 1) >> 1);
    }
    // `widths[0]` = leaf count, `widths.last` = 1 (root). Root level
    // index = widths.length - 1; we descend one bit at a time.
    int level = widths.length - 1;
    int idx = 0;
    int start = 0;
    int end = leafCount;
    for (final bit in path) {
      if (level == 0) break; // already at a leaf
      level -= 1;
      idx = idx * 2 + bit;
      if (idx >= widths[level]) {
        // Descended past the right edge of the level — empty subtree.
        return _LeafRange(end, end);
      }
      // Each node at `level` represents leaves [idx * 2^level,
      // min(end_of_left, leafCount)). Compute by walking back down to
      // L0 with all-zero bits, applied symmetrically for the right edge.
      final span = 1 << level;
      start = idx * span;
      end = (start + span).clamp(0, leafCount);
    }
    return _LeafRange(start, end);
  }
}

class _LeafRange {
  final int start;
  final int end;
  const _LeafRange(this.start, this.end);
  int get length => end - start;
}

/// Phase D walk-round bookkeeping for `merkle_walk_round` telemetry.
/// Mutable counter bag — see `_beginOrExtendRound` / `_flushRound`.
class _WalkRound {
  final int startedAtMs;
  final Set<String> tables = <String>{};
  int walkBytes = 0;
  int rowBytes = 0;
  _WalkRound({required this.startedAtMs});
}

/// One outstanding `merkle_walk_request` awaiting a response, with its
/// retransmit timer and attempt counter. See
/// [MerkleWalkCoordinator._pendingWalks] — the entry is removed when a
/// matching response arrives or the retry budget is exhausted.
class _PendingWalk {
  final String table;
  final List<int> path;
  final String expectedNodeHash;

  /// Number of retransmits sent so far (0 = only the initial send).
  /// Mutated in place by the retry timer; capped at
  /// [MerkleWalkCoordinator.walkMaxRetries].
  int attempts = 0;
  Timer? timer;
  _PendingWalk({
    required this.table,
    required this.path,
    required this.expectedNodeHash,
  });

  void cancel() => timer?.cancel();
}
