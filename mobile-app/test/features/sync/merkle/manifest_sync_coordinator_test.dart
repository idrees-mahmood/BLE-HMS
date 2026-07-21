// Tests for ManifestSyncCoordinator — the initiator side of manifest
// reconciliation (2026-06-03). It pulls a peer's table manifest page by
// page (cursor + baseRoot guard), set-diffs against local, and pulls
// exactly the divergent rows in bounded batches, settling when every
// batch_row_done returns.

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/merkle/leaf_manifest.dart';
import 'package:hms_offline/features/sync/merkle/manifest_sync_coordinator.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

class _CapturingTransport implements SyncTransport {
  final List<BleMessage> sent = [];
  final _events = StreamController<TransportEvent>.broadcast();
  @override
  Stream<TransportEvent> get events => _events.stream;
  @override
  Future<void> sendMessage(String peerDeviceId, BleMessage message) async {
    sent.add(message);
  }

  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerId) async =>
      const PeerDeviceInfo(
          deviceId: '', deviceName: '', deviceType: 'esp32_relay', lamportClock: 0);
  @override
  dynamic startScan() => null;
  @override
  Future<void> connectToPeer(String peerId) async {}
  @override
  Future<void> disconnect(String peerId) async {}
  @override
  Future<void> dispose() async => _events.close();

  List<BleMessage> ofType(String t) =>
      sent.where((m) => m.messageType == t).toList();
}

Future<void> _seedPatient(AppDatabase db,
    {required String id, required String leafHash}) async {
  await db.into(db.patients).insert(PatientsCompanion.insert(
        patientId: id,
        firstName: 'F$id',
        lastName: 'L$id',
        dateOfBirth: DateTime.utc(2000),
        gender: 'Other',
        registrationDate: DateTime.utc(2026, 5, 1),
        lamportTimestamp: 1,
        originDeviceId: 'phA',
        lastModifiedDeviceId: 'phA',
        lastModifiedAt: DateTime.utc(2026, 5, 1),
        rowLeafHash: Value(leafHash),
      ));
}

ManifestPage _page({
  required String requestId,
  String table = 'patients',
  String baseRoot = 'root1',
  String? afterId,
  String? nextAfterId,
  required bool hasMore,
  required List<LeafManifestEntry> entries,
}) =>
    ManifestPage(
      requestId: requestId,
      table: table,
      baseRoot: baseRoot,
      afterId: afterId,
      nextAfterId: nextAfterId,
      hasMore: hasMore,
      entries: entries,
    );

void main() {
  setUpAll(() => debugPrint = (_, {wrapWidth}) {});

  late AppDatabase db;
  late _CapturingTransport transport;
  late MerkleTreeBuilder builder;
  late ManifestSyncCoordinator coord;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    transport = _CapturingTransport();
    builder = MerkleTreeBuilder(db);
    coord = ManifestSyncCoordinator(
      builder: builder,
      transport: transport,
      peerDeviceId: 'esp',
      localDeviceId: 'phA',
    );
  });

  tearDown(() async {
    coord.dispose();
    await db.close();
  });

  String reqIdOfFirstManifestRequest() => ManifestRequest.fromJson(
        transport.ofType(BleConstants.messageTypeManifestRequest).first.payload,
      ).requestId;

  test('start() requests the first manifest page (afterId null, targeted)',
      () async {
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqs = transport.ofType(BleConstants.messageTypeManifestRequest);
    expect(reqs, hasLength(1));
    final r = ManifestRequest.fromJson(reqs.single.payload);
    expect(r.table, 'patients');
    expect(r.afterId, isNull);
    expect(r.targetDeviceId, 'phB');
    expect(r.limit, greaterThan(0));
  });

  test('a page with hasMore requests the next page by cursor', () async {
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    transport.sent.clear();
    await coord.onManifestPage(_page(
      requestId: reqId,
      nextAfterId: 'P2',
      hasMore: true,
      entries: const [
        LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
        LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
      ],
    ));
    final next = ManifestRequest.fromJson(
        transport.ofType(BleConstants.messageTypeManifestRequest).single.payload);
    expect(next.afterId, 'P2');
    expect(next.requestId, reqId, reason: 'same paging session');
  });

  test('ignores a stale page whose afterId != the awaited cursor', () async {
    // On a retransmit or a baseRoot restart a delayed page
    // from a prior cursor position must not be folded into the manifest
    // (it would skip rows between the stale and current cursor).
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    // First page (afterId null), hasMore → cursor advances to 'P2'.
    await coord.onManifestPage(_page(
      requestId: reqId,
      afterId: null,
      nextAfterId: 'P2',
      hasMore: true,
      entries: const [
        LeafManifestEntry(rowId: 'P1', leafHash: 'a'),
        LeafManifestEntry(rowId: 'P2', leafHash: 'b'),
      ],
    ));
    transport.sent.clear();
    // A delayed duplicate of the FIRST page (afterId null) arrives, but we
    // are now awaiting the page after 'P2'.
    await coord.onManifestPage(_page(
      requestId: reqId,
      afterId: null,
      nextAfterId: 'P2',
      hasMore: true,
      entries: const [
        LeafManifestEntry(rowId: 'P1', leafHash: 'a'),
        LeafManifestEntry(rowId: 'P2', leafHash: 'b'),
      ],
    ));
    expect(
      transport.ofType(BleConstants.messageTypeManifestRequest),
      isEmpty,
      reason: 'stale page ignored — no re-request, no double-count',
    );
  });

  test('final page with empty local pulls the whole manifest', () async {
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    transport.sent.clear();
    await coord.onManifestPage(_page(
      requestId: reqId,
      hasMore: false,
      entries: const [
        LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
        LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
      ],
    ));
    final brs = transport.ofType(BleConstants.messageTypeBatchRowRequest);
    expect(brs, hasLength(1));
    final br = BatchRowRequest.fromJson(brs.single.payload);
    expect(br.rowIds, ['P1', 'P2']);
    expect(br.targetDeviceId, 'phB');
  });

  test('pulls only rows missing or hash-changed locally', () async {
    await _seedPatient(db, id: 'P1', leafHash: 'aa' * 16); // local P1 matches
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    transport.sent.clear();
    await coord.onManifestPage(_page(
      requestId: reqId,
      hasMore: false,
      entries: [
        LeafManifestEntry(rowId: 'P1', leafHash: 'aa' * 16), // same → skip
        const LeafManifestEntry(rowId: 'P2', leafHash: 'bb'), // new → pull
        const LeafManifestEntry(rowId: 'P3', leafHash: 'cc'), // new → pull
      ],
    ));
    final br = BatchRowRequest.fromJson(
        transport.ofType(BleConstants.messageTypeBatchRowRequest).single.payload);
    expect(br.rowIds, ['P2', 'P3']);
  });

  test('chunks the pull into <= maxBatchIds batches', () async {
    coord = ManifestSyncCoordinator(
      builder: builder,
      transport: transport,
      peerDeviceId: 'esp',
      localDeviceId: 'phA',
      maxBatchIds: 2,
    );
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    transport.sent.clear();
    await coord.onManifestPage(_page(
      requestId: reqId,
      hasMore: false,
      entries: const [
        LeafManifestEntry(rowId: 'P1', leafHash: 'a'),
        LeafManifestEntry(rowId: 'P2', leafHash: 'b'),
        LeafManifestEntry(rowId: 'P3', leafHash: 'c'),
        LeafManifestEntry(rowId: 'P4', leafHash: 'd'),
        LeafManifestEntry(rowId: 'P5', leafHash: 'e'),
      ],
    ));
    final brs = transport.ofType(BleConstants.messageTypeBatchRowRequest);
    expect(brs, hasLength(3)); // 2 + 2 + 1
    expect(
      brs.expand((m) => BatchRowRequest.fromJson(m.payload).rowIds).toList(),
      ['P1', 'P2', 'P3', 'P4', 'P5'],
    );
  });

  test('settles only after every batch_row_done returns', () async {
    var settled = 0;
    coord = ManifestSyncCoordinator(
      builder: builder,
      transport: transport,
      peerDeviceId: 'esp',
      localDeviceId: 'phA',
      maxBatchIds: 2,
      onSettled: (_) => settled++,
    );
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    transport.sent.clear();
    await coord.onManifestPage(_page(
      requestId: reqId,
      hasMore: false,
      entries: const [
        LeafManifestEntry(rowId: 'P1', leafHash: 'a'),
        LeafManifestEntry(rowId: 'P2', leafHash: 'b'),
        LeafManifestEntry(rowId: 'P3', leafHash: 'c'),
      ],
    ));
    final brs = transport
        .ofType(BleConstants.messageTypeBatchRowRequest)
        .map((m) => BatchRowRequest.fromJson(m.payload))
        .toList();
    expect(brs, hasLength(2));
    expect(settled, 0);
    await coord.onBatchRowDone(BatchRowDone(
        requestId: brs[0].requestId,
        table: 'patients',
        sentIds: brs[0].rowIds,
        missingIds: const []));
    expect(settled, 0, reason: 'one batch still outstanding');
    await coord.onBatchRowDone(BatchRowDone(
        requestId: brs[1].requestId,
        table: 'patients',
        sentIds: brs[1].rowIds,
        missingIds: const []));
    expect(settled, 1);
  });

  test('an empty diff settles immediately with no pull', () async {
    await _seedPatient(db, id: 'P1', leafHash: 'aa' * 16);
    var settled = 0;
    coord = ManifestSyncCoordinator(
      builder: builder,
      transport: transport,
      peerDeviceId: 'esp',
      localDeviceId: 'phA',
      onSettled: (_) => settled++,
    );
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    transport.sent.clear();
    await coord.onManifestPage(_page(
      requestId: reqId,
      hasMore: false,
      entries: [LeafManifestEntry(rowId: 'P1', leafHash: 'aa' * 16)],
    ));
    expect(transport.ofType(BleConstants.messageTypeBatchRowRequest), isEmpty);
    expect(settled, 1);
  });

  test('startTables syncs tables one at a time, advancing on settle',
      () async {
    await coord.startTables(['patients', 'vital_signs'], 'phB');
    var reqs = transport
        .ofType(BleConstants.messageTypeManifestRequest)
        .map((m) => ManifestRequest.fromJson(m.payload))
        .toList();
    expect(reqs, hasLength(1));
    expect(reqs.single.table, 'patients', reason: 'first table only');
    expect(coord.isActive, isTrue);

    final reqId = reqs.single.requestId;
    transport.sent.clear();
    // Settle patients with an empty final page (nothing to pull).
    await coord.onManifestPage(_page(
      requestId: reqId,
      table: 'patients',
      hasMore: false,
      entries: const [],
    ));

    // The next queued table now starts.
    reqs = transport
        .ofType(BleConstants.messageTypeManifestRequest)
        .map((m) => ManifestRequest.fromJson(m.payload))
        .toList();
    expect(reqs, hasLength(1));
    expect(reqs.single.table, 'vital_signs');
  });

  group('reliability (retransmit on the un-acked relay)', () {
    test('retransmits an unanswered manifest_request', () async {
      coord = ManifestSyncCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'esp',
        localDeviceId: 'phA',
        requestTimeout: const Duration(milliseconds: 30),
        maxRetries: 3,
      );
      await coord.start(table: 'patients', targetDeviceId: 'phB');
      expect(transport.ofType(BleConstants.messageTypeManifestRequest),
          hasLength(1));
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(
        transport.ofType(BleConstants.messageTypeManifestRequest).length,
        greaterThanOrEqualTo(2),
        reason: 'no page response → retransmit',
      );
    });

    test('retransmits an unanswered batch_row_request', () async {
      coord = ManifestSyncCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'esp',
        localDeviceId: 'phA',
        requestTimeout: const Duration(milliseconds: 30),
        maxRetries: 3,
      );
      await coord.start(table: 'patients', targetDeviceId: 'phB');
      final reqId = reqIdOfFirstManifestRequest();
      await coord.onManifestPage(_page(
        requestId: reqId,
        hasMore: false,
        entries: const [
          LeafManifestEntry(rowId: 'P1', leafHash: 'a'),
          LeafManifestEntry(rowId: 'P2', leafHash: 'b'),
        ],
      ));
      expect(transport.ofType(BleConstants.messageTypeBatchRowRequest),
          hasLength(1));
      await Future<void>.delayed(const Duration(milliseconds: 70));
      expect(
        transport.ofType(BleConstants.messageTypeBatchRowRequest).length,
        greaterThanOrEqualTo(2),
        reason: 'no batch_row_done → retransmit',
      );
    });

    test('gives up (settles) after maxRetries on an unanswered request',
        () async {
      var settled = 0;
      coord = ManifestSyncCoordinator(
        builder: builder,
        transport: transport,
        peerDeviceId: 'esp',
        localDeviceId: 'phA',
        requestTimeout: const Duration(milliseconds: 20),
        maxRetries: 1,
        onSettled: (_) => settled++,
      );
      await coord.start(table: 'patients', targetDeviceId: 'phB');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(
        transport.ofType(BleConstants.messageTypeManifestRequest),
        hasLength(2),
        reason: 'initial + 1 retry, then give up',
      );
      expect(settled, 1, reason: 'gave up → settled so cooldown applies');
      expect(coord.isActive, isFalse);
    });
  });

  test('a baseRoot change mid-pull restarts from the first page', () async {
    await coord.start(table: 'patients', targetDeviceId: 'phB');
    final reqId = reqIdOfFirstManifestRequest();
    transport.sent.clear();
    await coord.onManifestPage(_page(
      requestId: reqId,
      baseRoot: 'r1',
      nextAfterId: 'P2',
      hasMore: true,
      entries: const [
        LeafManifestEntry(rowId: 'P1', leafHash: 'a'),
        LeafManifestEntry(rowId: 'P2', leafHash: 'b'),
      ],
    ));
    transport.sent.clear();
    // Second page reports a different root — the dataset changed mid-pull.
    await coord.onManifestPage(_page(
      requestId: reqId,
      baseRoot: 'r2',
      afterId: 'P2',
      nextAfterId: 'P4',
      hasMore: true,
      entries: const [LeafManifestEntry(rowId: 'P3', leafHash: 'c')],
    ));
    final restart = ManifestRequest.fromJson(
        transport.ofType(BleConstants.messageTypeManifestRequest).single.payload);
    expect(restart.afterId, isNull, reason: 'restart from page 0');
  });

  test('aborts after exceeding the baseRoot-restart budget (livelock guard)',
      () async {
    // A peer under sustained writes can change its dataset between every
    // page, so each page reports a fresh baseRoot and the pull restarts
    // forever — it never settles, so the per-peer cooldown never applies
    // and the single shared relay is monopolised. The budget caps restarts;
    // once exceeded the session aborts (settles) so the next digest round
    // retries when writes have hopefully quiesced.
    var settled = 0;
    coord = ManifestSyncCoordinator(
      builder: builder,
      transport: transport,
      peerDeviceId: 'esp',
      localDeviceId: 'phA',
      maxBaseRootRestarts: 2,
      onSettled: (_) => settled++,
    );
    await coord.start(table: 'patients', targetDeviceId: 'phB');

    String latestReqId() => ManifestRequest.fromJson(
          transport.ofType(BleConstants.messageTypeManifestRequest).last.payload,
        ).requestId;

    // Each cycle sets a baseRoot (first page) then changes it (second page),
    // forcing one restart. 2 restarts are allowed; the 3rd aborts.
    for (var cycle = 0; cycle < 3; cycle++) {
      await coord.onManifestPage(_page(
        requestId: latestReqId(),
        baseRoot: 'A$cycle',
        afterId: null,
        nextAfterId: 'P2',
        hasMore: true,
        entries: const [LeafManifestEntry(rowId: 'P1', leafHash: 'h')],
      ));
      await coord.onManifestPage(_page(
        requestId: latestReqId(),
        baseRoot: 'B$cycle',
        afterId: 'P2',
        nextAfterId: 'P4',
        hasMore: true,
        entries: const [LeafManifestEntry(rowId: 'P3', leafHash: 'h')],
      ));
    }

    expect(settled, 1, reason: 'aborted exactly once past the restart budget');
    expect(coord.isActive, isFalse, reason: 'session gave up, not looping');
  });
}
