// Tests for the dormant legacy `MerkleWalkCoordinator` compatibility path.
//
// The coordinator drives a stateless Merkle bisection walk against one
// peer. Every test here builds a real in-memory [AppDatabase] so the
// `MerkleTreeBuilder` reads cached row_leaf_hash values from disk (the
// builder's own contract is covered separately by
// `merkle_tree_builder_test.dart` — we only verify the coordinator's
// routing decisions on top of it).
//
// A fake [SyncTransport] captures outbound BleMessages so the tests can
// assert the *sequence* of walk_request / row_request emissions on
// each branch of the protocol.

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/merkle/merkle_message.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/merkle/merkle_walk_coordinator.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

class _CapturingTransport implements SyncTransport {
  final List<({String peer, BleMessage msg})> sent = [];
  final _events = StreamController<TransportEvent>.broadcast();
  @override
  Stream<TransportEvent> get events => _events.stream;
  @override
  Future<void> sendMessage(String peerDeviceId, BleMessage message) async {
    sent.add((peer: peerDeviceId, msg: message));
  }

  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerId) async =>
      const PeerDeviceInfo(
        deviceId: '',
        deviceName: '',
        deviceType: 'esp32_relay',
        lamportClock: 0,
      );
  @override
  dynamic startScan() => null;
  @override
  Future<void> connectToPeer(String peerId) async {}
  @override
  Future<void> disconnect(String peerId) async {}
  @override
  Future<void> dispose() async => _events.close();

  List<BleMessage> ofType(String t) =>
      sent.where((e) => e.msg.messageType == t).map((e) => e.msg).toList();
}

Future<void> _seedPatient(
  AppDatabase db, {
  required String id,
  required int lamport,
  String? leafHash,
}) async {
  await db.into(db.patients).insert(
        PatientsCompanion.insert(
          patientId: id,
          firstName: 'F$id',
          lastName: 'L$id',
          dateOfBirth: DateTime.utc(2000),
          gender: 'Other',
          registrationDate: DateTime.utc(2026, 5, 1),
          lamportTimestamp: lamport,
          originDeviceId: 'phA',
          lastModifiedDeviceId: 'phA',
          lastModifiedAt: DateTime.utc(2026, 5, 1),
          rowLeafHash: Value(leafHash),
        ),
      );
}

void main() {
  // Silence the builder's noisy warnings under tests that intentionally
  // exercise the empty-tree / non-cached paths.
  setUpAll(() => debugPrint = (_, {wrapWidth}) {});

  late AppDatabase db;
  late _CapturingTransport transport;
  late MerkleTreeBuilder builder;
  late MerkleWalkCoordinator coord;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    transport = _CapturingTransport();
    builder = MerkleTreeBuilder(db);
    coord = MerkleWalkCoordinator(
      builder: builder,
      transport: transport,
      peerDeviceId: 'phB',
      localDeviceId: 'phA',
    );
  });

  tearDown(() async {
    coord.dispose();
    await db.close();
  });

  group('start()', () {
    test('sends merkle_walk_request when local root != remote root', () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
      final reqs = transport.ofType(BleConstants.messageTypeMerkleWalkRequest);
      expect(reqs, hasLength(1));
      final payload = reqs.single.payload;
      expect(payload['table'], 'patients');
      expect(payload['path'], <int>[]);
      expect(payload['expected_node_hash'], 'ff' * 16);
      expect(coord.activeWalks, contains('patients'));
    });

    test('is a no-op when roots already agree', () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      final tree = await builder.buildForPatients();
      await coord.start(table: 'patients', remoteRoot: tree.rootHash);
      expect(transport.sent, isEmpty);
      expect(coord.activeWalks, isEmpty);
    });

    test('empty local tree against non-empty peer still walks', () async {
      // No seeded rows → local tree empty (root='').
      await coord.start(table: 'patients', remoteRoot: 'cc' * 16);
      final reqs = transport.ofType(BleConstants.messageTypeMerkleWalkRequest);
      expect(reqs, hasLength(1));
    });
  });

  group('onWalkResponse()', () {
    test('internal-node mismatch recurses on the diverging child only',
        () async {
      // Local tree: 2 leaves with [aa, bb]. Peer reports left=aa
      // (agrees), right=cc (differs). Expect one walk_request for
      // path [1] only.
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      final resp = MerkleWalkResponse.internal(
        table: 'patients',
        path: const <int>[],
        leftHash: 'aa' * 16,
        rightHash: 'cc' * 16,
      );
      await coord.onWalkResponse(resp);
      final reqs = transport.ofType(BleConstants.messageTypeMerkleWalkRequest);
      expect(reqs, hasLength(1));
      expect(reqs.single.payload['path'], [1]);
      expect(reqs.single.payload['expected_node_hash'], 'cc' * 16);
    });

    test('internal-node mismatch on both sides issues two requests', () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      final resp = MerkleWalkResponse.internal(
        table: 'patients',
        path: const <int>[],
        leftHash: 'a1' * 16,
        rightHash: 'b1' * 16,
      );
      await coord.onWalkResponse(resp);
      final reqs = transport.ofType(BleConstants.messageTypeMerkleWalkRequest);
      expect(reqs, hasLength(2));
      final paths = reqs.map((m) => m.payload['path']).toList();
      expect(
          paths,
          containsAll([
            [0],
            [1],
          ]));
    });

    test('leaf mismatch issues row_request for that row_id', () async {
      // Local leaf at path [0] is 'aa'*16 for P1; peer says leaf at
      // path [0] is row P9 with hash 'ff'*16 — divergence → fetch P9.
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      final resp = MerkleWalkResponse.leaf(
        table: 'patients',
        path: const [0],
        rowId: 'P9',
        leafHash: 'ff' * 16,
      );
      await coord.onWalkResponse(resp);
      final rowReqs = transport.ofType(BleConstants.messageTypeRowRequest);
      expect(rowReqs, hasLength(1));
      expect(rowReqs.single.payload['table'], 'patients');
      expect(rowReqs.single.payload['row_id'], 'P9');
    });

    test('leaf agreement issues no further messages', () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      final resp = MerkleWalkResponse.leaf(
        table: 'patients',
        path: const [0],
        rowId: 'P1',
        leafHash: 'aa' * 16,
      );
      await coord.onWalkResponse(resp);
      expect(transport.sent, isEmpty);
    });

    test('empty-subtree response is a no-op (peer will reciprocate)', () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      final resp = MerkleWalkResponse.empty(
        table: 'patients',
        path: const [1],
      );
      await coord.onWalkResponse(resp);
      expect(transport.sent, isEmpty);
    });
  });

  group('onWalkRequest()', () {
    test('returns leaf response for a single-leaf tree at root path', () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      final req = MerkleWalkRequest(
        table: 'patients',
        path: const <int>[],
        expectedNodeHash: 'ff' * 16,
      );
      final resp = await coord.onWalkRequest(req);
      expect(resp.isLeaf, isTrue);
      expect(resp.rowId, 'P1');
      expect(resp.leafHash, 'aa' * 16);
    });

    test('returns internal node with both child hashes for a 2-leaf tree',
        () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      final req = MerkleWalkRequest(
        table: 'patients',
        path: const <int>[],
        expectedNodeHash: 'ff' * 16,
      );
      final resp = await coord.onWalkRequest(req);
      expect(resp.isInternal, isTrue);
      expect(resp.leftHash, 'aa' * 16);
      expect(resp.rightHash, 'bb' * 16);
    });

    test('internal-node response carries the leaf count under the path',
        () async {
      // Divergence-adaptive bulk transfer (2026-06-03): the initiator uses
      // this count to decide whether to bulk-fetch a subtree instead of
      // bisecting it leaf-by-leaf.
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      await _seedPatient(db, id: 'P3', lamport: 3, leafHash: 'cc' * 16);
      final req = MerkleWalkRequest(
        table: 'patients',
        path: const <int>[],
        expectedNodeHash: 'ff' * 16,
      );
      final resp = await coord.onWalkRequest(req);
      expect(resp.isInternal, isTrue);
      expect(resp.leafCount, 3, reason: '3 leaves under the root');
      // Survives a JSON round-trip on the wire.
      final wire = MerkleWalkResponse.fromJson(resp.toJson());
      expect(wire.leafCount, 3);
    });

    test('returns empty for a path past the right edge of an odd-leaf tree',
        () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      await _seedPatient(db, id: 'P3', lamport: 3, leafHash: 'cc' * 16);
      // Tree height = 2. Path [1, 1] is past the rightmost promoted
      // node — should be empty.
      final req = MerkleWalkRequest(
        table: 'patients',
        path: const [1, 1],
        expectedNodeHash: '0' * 32,
      );
      final resp = await coord.onWalkRequest(req);
      expect(resp.isEmpty, isTrue);
    });

    test('returns empty for any path on an empty tree', () async {
      final req = MerkleWalkRequest(
        table: 'patients',
        path: const <int>[],
        expectedNodeHash: 'ff' * 16,
      );
      final resp = await coord.onWalkRequest(req);
      expect(resp.isEmpty, isTrue);
    });

    test('responseFromTree dispatches without rebuilding the tree', () async {
      // Stand up a tree directly to bypass the DB read; the helper
      // exists so the engine can amortise tree builds across multiple
      // walks in one round.
      final tree = MerkleTree.fromLeaves([
        MerkleLeaf(rowId: 'P1', leafHash: 'aa' * 16),
        MerkleLeaf(rowId: 'P2', leafHash: 'bb' * 16),
      ]);
      final resp = coord.responseFromTree(tree, 'patients', const <int>[]);
      expect(resp.isInternal, isTrue);
      expect(resp.leftHash, 'aa' * 16);
      expect(resp.rightHash, 'bb' * 16);
    });
  });

  // Transport-loss recovery (root cause of the medical_records backfill
  // stall, 2026-06-02). The phone↔ESP leg is best-effort BLE notify with
  // no app-layer ACK, and the walk was previously fire-and-forget — so a
  // single dropped walk_request/response silently wedged a subtree until
  // the next eligible digest round (cooldown-throttled to minutes). A
  // bounded per-(table,path) retransmit recovers within the same walk.
  group('walk-request retry (transport-loss recovery)', () {
    test('retransmits an unanswered walk_request after the retry timeout',
        () async {
      coord = MerkleWalkCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'phB',
        localDeviceId: 'phA',
        walkRetryTimeout: const Duration(milliseconds: 30),
        walkMaxRetries: 3,
      );
      // Empty local tree vs non-empty peer → start() sends the root
      // request; with no response it must be retransmitted.
      await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
      expect(
        transport.ofType(BleConstants.messageTypeMerkleWalkRequest),
        hasLength(1),
        reason: 'initial request only, before the timeout',
      );
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(
        transport.ofType(BleConstants.messageTypeMerkleWalkRequest).length,
        greaterThanOrEqualTo(2),
        reason: 'at least one retransmit after the timeout elapses',
      );
    });

    test('a walk_request is not retransmitted once its response arrives',
        () async {
      coord = MerkleWalkCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'phB',
        localDeviceId: 'phA',
        walkRetryTimeout: const Duration(milliseconds: 30),
        walkMaxRetries: 3,
      );
      await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
      // Peer answers the root probe (terminal empty subtree → no
      // recursion). The pending retry for path [] must be cancelled.
      await coord.onWalkResponse(
        MerkleWalkResponse.empty(table: 'patients', path: const <int>[]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(
        transport.ofType(BleConstants.messageTypeMerkleWalkRequest),
        hasLength(1),
        reason: 'response cancels the retry — no retransmit',
      );
    });

    test('retransmits at most walkMaxRetries times then gives up', () async {
      coord = MerkleWalkCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'phB',
        localDeviceId: 'phA',
        walkRetryTimeout: const Duration(milliseconds: 20),
        walkMaxRetries: 2,
      );
      await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // initial + 2 retransmits, then bounded — no runaway resends.
      expect(
        transport.ofType(BleConstants.messageTypeMerkleWalkRequest),
        hasLength(3),
      );
    });
  });

  // Walk-completion signal — lets the engine stamp its per-peer cooldown
  // when the walk actually finishes (or gives up), not at walk start, so
  // a stalled walk cannot block its own recovery.
  group('walk completion signal', () {
    test('invokes onWalksSettled when the walk drains to a terminal response',
        () async {
      var settled = 0;
      coord = MerkleWalkCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'phB',
        localDeviceId: 'phA',
        walkRetryTimeout: const Duration(milliseconds: 30),
        walkMaxRetries: 3,
        onWalksSettled: () => settled++,
      );
      await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
      expect(coord.isWalkActive, isTrue);
      expect(settled, 0);
      // Peer answers the root probe terminally (empty subtree) → nothing
      // left outstanding, so the walk has settled.
      await coord.onWalkResponse(
        MerkleWalkResponse.empty(table: 'patients', path: const <int>[]),
      );
      expect(coord.isWalkActive, isFalse);
      expect(settled, 1);
    });

    test(
        'invokes onWalksSettled when the walk gives up after exhausting '
        'retries', () async {
      var settled = 0;
      coord = MerkleWalkCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'phB',
        localDeviceId: 'phA',
        walkRetryTimeout: const Duration(milliseconds: 20),
        walkMaxRetries: 1,
        onWalksSettled: () => settled++,
      );
      await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(coord.isWalkActive, isFalse, reason: 'gave up after retries');
      expect(settled, 1);
    });
  });

  // Divergence-adaptive bulk transfer (2026-06-03): when our local subtree
  // under a divergent path is empty and the peer holds a whole subtree
  // there, pull it in one bulk request instead of bisecting into
  // O(leafCount) walk round-trips — the round-trips that flood the relay.
  group('divergence-adaptive bulk transfer', () {
    test(
        'empty local subtree + internal peer node → bulk_subtree_request, '
        'not bisection', () async {
      // No seeded rows → local patients tree empty. Peer reports a 6-leaf
      // internal node at the root.
      final resp = MerkleWalkResponse.internal(
        table: 'patients',
        path: const <int>[],
        leftHash: 'a1' * 16,
        rightHash: 'b1' * 16,
        leafCount: 6,
      );
      await coord.onWalkResponse(resp);
      expect(
        transport.ofType(BleConstants.messageTypeMerkleWalkRequest),
        isEmpty,
        reason: 'no leaf-by-leaf bisection when the whole subtree is missing',
      );
      final bulk = transport.ofType(BleConstants.messageTypeBulkSubtreeRequest);
      expect(bulk, hasLength(1));
      expect(bulk.single.payload['table'], 'patients');
      expect(bulk.single.payload['path'], <int>[]);
    });

    test('non-empty local subtree → still bisects (no bulk over-fetch)',
        () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
      await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
      final resp = MerkleWalkResponse.internal(
        table: 'patients',
        path: const <int>[],
        leftHash: 'a1' * 16,
        rightHash: 'b1' * 16,
        leafCount: 6,
      );
      await coord.onWalkResponse(resp);
      expect(
        transport.ofType(BleConstants.messageTypeBulkSubtreeRequest),
        isEmpty,
        reason: 'we hold rows here — walk precisely instead of over-fetching',
      );
      expect(
        transport.ofType(BleConstants.messageTypeMerkleWalkRequest),
        isNotEmpty,
      );
    });
  });
}
