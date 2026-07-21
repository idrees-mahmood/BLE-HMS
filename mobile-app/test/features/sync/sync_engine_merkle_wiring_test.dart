// SyncEngine anti-entropy wiring: live manifest reconciliation plus dormant
// positional-Merkle compatibility handlers.
//
// Three integration points to verify:
// 1. `handleDigestAnnounce` starts live manifest sync for mismatched tables.
// 2. Dormant `handleMerkleWalkRequest` compatibility routing replies with the
//    correct positional node.
// 3. Dormant `handleRowRequest` compatibility routing ships one requested row.

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/merkle/leaf_manifest.dart';
import 'package:hms_offline/features/sync/merkle/merkle_message.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/repository/message_queue_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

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
  setUpAll(() => debugPrint = (_, {wrapWidth}) {});

  const peer = 'phB';
  const localDevice = 'phA';

  late AppDatabase db;
  late SyncEngine engine;
  late _CapturingTransport transport;
  late MerkleTreeBuilder builder;

  Future<void> seedDevice() async {
    await db.deviceMetadataDao.upsert(
      DeviceMetadataTableCompanion.insert(
        deviceId: localDevice,
        deviceName: 'A',
        deviceType: 'phone',
        firstSeenAt: DateTime.utc(2026, 5, 14),
      ),
    );
  }

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await seedDevice();
    transport = _CapturingTransport();
    builder = MerkleTreeBuilder(db);
    final clock = LamportClockService(db.deviceMetadataDao, localDevice);
    await clock.init();
    engine = SyncEngine(
      transport: transport,
      clock: clock,
      patientRepo: PatientRepositoryImpl(db.patientsDao),
      vitalRepo: VitalSignRepositoryImpl(db.vitalSignsDao),
      recordRepo: MedicalRecordRepositoryImpl(db.medicalRecordsDao),
      syncRepo: SyncRepositoryImpl(db.syncLogsDao, db.deviceMetadataDao),
      queueRepo: MessageQueueRepositoryImpl(db.messageQueueDao),
      digestRequestCooldown: const Duration(milliseconds: 1),
      merkleBuilder: builder,
    );
  });

  tearDown(() async => db.close());

  BleMessage announce(Map<String, String> roots) => BleMessage(
        messageId: 'm-${DateTime.now().microsecondsSinceEpoch}',
        messageType: BleConstants.messageTypeDigestAnnounce,
        senderDeviceId: peer,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: {'roots': roots},
      );

  test(
      'handleDigestAnnounce starts a manifest sync for a mismatched table '
      '(none for matching tables)', () async {
    // Local: P1 with leaf 'aa'*16 → roots for patients only. The
    // other tables are empty → root = ''.
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    final localTrees = await Future.wait([
      builder.buildForPatients(),
      builder.buildForVitalSigns(),
      builder.buildForMedicalRecords(),
    ]);
    final pRoot = localTrees[0].rootHash;
    final vRoot = localTrees[1].rootHash; // ''
    final rRoot = localTrees[2].rootHash; // ''

    // Remote agrees on patients, disagrees on vitals + records.
    await engine.handleDigestAnnounce(
      announce({
        'patients': pRoot,
        'vital_signs':
            '${vRoot}cc${'00' * 14}', // anything non-empty + different
        'medical_records': '${rRoot}dd${'00' * 14}',
      }),
      peer,
    );
    final reqs = transport.ofType(BleConstants.messageTypeManifestRequest);
    // One table at a time (page one table per session to protect the
    // shared relay); the other mismatched table is queued.
    expect(reqs, hasLength(1));
    expect(
      const {'vital_signs', 'medical_records'},
      contains(ManifestRequest.fromJson(reqs.single.payload).table),
    );
    // No digest_request emitted — manifest reconciliation replaces it.
    expect(transport.ofType(BleConstants.messageTypeDigestRequest), isEmpty);
  });

  // Regression: Bug-1 (Phase C smoke test) — the outbound envelope MUST
  // carry the local device id so the ESP32's `RoutingTable::getPhoneHandles`
  // can exclude the originator. Empty sender → message forwarded back to
  // itself → queue floods, spurious conflicts spawn.
  test(
      'handleDigestAnnounce-driven manifest requests carry the local '
      'device id as sender', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    final localTrees = await Future.wait([
      builder.buildForPatients(),
      builder.buildForVitalSigns(),
      builder.buildForMedicalRecords(),
    ]);
    await engine.handleDigestAnnounce(
      announce({
        'patients': '${localTrees[0].rootHash.substring(0, 30)}ee',
        'vital_signs': localTrees[1].rootHash,
        'medical_records': localTrees[2].rootHash,
      }),
      peer,
    );
    final reqs = transport.ofType(BleConstants.messageTypeManifestRequest);
    expect(reqs, isNotEmpty);
    for (final r in reqs) {
      expect(r.senderDeviceId, localDevice,
          reason: 'every outbound manifest_request must carry the local '
              'device id, else ESP32 routing loops it back to the originator');
    }
  });

  // Dormant compatibility coverage: row_request uses the same localDeviceId
  // routing field as walk_request.
  test(
    'legacy walk response emits row_request with the local device id',
    () async {
      await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);

      final resp = MerkleWalkResponse.leaf(
        table: 'patients',
        path: const [0],
        rowId: 'P9',
        leafHash: 'ff' * 16,
      );
      final msg = BleMessage(
        messageId: 'mw-resp-1',
        messageType: BleConstants.messageTypeMerkleWalkResponse,
        senderDeviceId: peer,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: resp.toJson(),
      );

      await engine.handleMerkleWalkResponse(msg, peer);

      final rowReqs = transport.ofType(BleConstants.messageTypeRowRequest);
      expect(rowReqs, hasLength(1));
      expect(rowReqs.single.senderDeviceId, localDevice,
          reason: 'legacy row_request must carry the local device id for '
              'relay split-horizon routing');
    },
  );

  test('handleDigestAnnounce starts no manifest sync when all roots agree',
      () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    final trees = await Future.wait([
      builder.buildForPatients(),
      builder.buildForVitalSigns(),
      builder.buildForMedicalRecords(),
    ]);
    await engine.handleDigestAnnounce(
      announce({
        'patients': trees[0].rootHash,
        'vital_signs': trees[1].rootHash,
        'medical_records': trees[2].rootHash,
      }),
      peer,
    );
    expect(transport.sent, isEmpty);
  });

  // Bug-B regression (hardware retest 2026-05-17): a fresh-DB peer
  // produces empty-string roots for every table (because its Merkle
  // tree is empty). The receiver previously filtered these out with
  // `v.isNotEmpty`, treating the message as "no recognised tables" and
  // silently ignoring it. The local phone has data; the empty roots
  // mean "peer has nothing" and must trigger manifest reconciliation.
  test(
      'handleDigestAnnounce with empty-string roots still triggers a '
      'manifest sync (fresh-DB peer)', () async {
    // Local has one row → non-empty patients root. Remote sends '' for all
    // three tables (fresh-DB scenario).
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);

    await engine.handleDigestAnnounce(
      announce({
        'patients': '',
        'vital_signs': '',
        'medical_records': '',
      }),
      peer,
    );

    final reqs = transport.ofType(BleConstants.messageTypeManifestRequest);
    expect(reqs, isNotEmpty,
        reason: 'Bug B: empty-string root on the peer still differs from our '
            'non-empty patients root — reconcile, do not ignore');
    // Only the patients tree differs (local has P1; peer has ''); vitals and
    // medical_records local trees are also empty, so they agree on ''.
    expect(ManifestRequest.fromJson(reqs.single.payload).table, 'patients');
  });

  test('legacy Merkle walk request returns the correct local node', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    final req = MerkleWalkRequest(
      table: 'patients',
      path: const <int>[],
      expectedNodeHash: 'ff' * 16,
    );
    final msg = BleMessage(
      messageId: 'r-1',
      messageType: BleConstants.messageTypeMerkleWalkRequest,
      senderDeviceId: peer,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: req.toJson(),
    );
    await engine.handleMerkleWalkRequest(msg, peer);
    final replies =
        transport.ofType(BleConstants.messageTypeMerkleWalkResponse);
    expect(replies, hasLength(1));
    final resp = MerkleWalkResponse.fromJson(replies.single.payload);
    expect(resp.isLeaf, isTrue);
    expect(resp.rowId, 'P1');
    expect(resp.leafHash, 'aa' * 16);
  });

  test('legacy row request ships the row as a one-row data_update', () async {
    await _seedPatient(db, id: 'P1', lamport: 7, leafHash: 'aa' * 16);
    final req = RowRequest(table: 'patients', rowId: 'P1');
    final msg = BleMessage(
      messageId: 'rr-1',
      messageType: BleConstants.messageTypeRowRequest,
      senderDeviceId: peer,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: req.toJson(),
    );
    await engine.handleRowRequest(msg, peer);
    final updates = transport.ofType(BleConstants.messageTypeDataUpdate);
    expect(updates, hasLength(1));
    final payload = updates.single.payload;
    expect(payload['dataType'], 'patients');
    expect(payload['operation'], BleConstants.operationUpdate);
    final records = payload['records'] as List;
    expect(records, hasLength(1));
    expect((records.single as Map)['patientId'], 'P1');
    expect((records.single as Map)['lamportTimestamp'], 7);
  });

  test('legacy row request for a missing row is silent', () async {
    final req = RowRequest(table: 'patients', rowId: 'does-not-exist');
    final msg = BleMessage(
      messageId: 'rr-2',
      messageType: BleConstants.messageTypeRowRequest,
      senderDeviceId: peer,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: req.toJson(),
    );
    await engine.handleRowRequest(msg, peer);
    expect(transport.ofType(BleConstants.messageTypeDataUpdate), isEmpty);
  });

  // Cooldown-on-completion: the per-peer
  // cooldown is stamped when a manifest sync SETTLES, not at start. A second
  // announce arriving while the first sync is still in flight (or queued)
  // must not spawn a duplicate.
  test('does not start a duplicate manifest sync while one is in flight',
      () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    // Fresh-peer announce → local has P1, peer has '' → one patients sync.
    await engine.handleDigestAnnounce(
      announce({'patients': '', 'vital_signs': '', 'medical_records': ''}),
      peer,
    );
    expect(
      transport.ofType(BleConstants.messageTypeManifestRequest),
      hasLength(1),
      reason: 'first announce starts the patients manifest sync',
    );
    // Let real time pass beyond the (1ms) cooldown, then re-announce while
    // the first sync is still awaiting a page.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await engine.handleDigestAnnounce(
      announce({'patients': '', 'vital_signs': '', 'medical_records': ''}),
      peer,
    );
    expect(
      transport.ofType(BleConstants.messageTypeManifestRequest),
      hasLength(1),
      reason: 'sync already in flight — the duplicate announce is suppressed',
    );
  });

  // Dormant positional-Merkle compatibility: a bulk_subtree_request ships
  // every row under the requested path as batched data_updates.
  test(
      'handleBulkSubtreeRequest ships every row under the path as '
      'batched data_update(s)', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
    await _seedPatient(db, id: 'P3', lamport: 3, leafHash: 'cc' * 16);
    final req = const BulkSubtreeRequest(table: 'patients', path: <int>[]);
    final msg = BleMessage(
      messageId: 'bulk-1',
      messageType: BleConstants.messageTypeBulkSubtreeRequest,
      senderDeviceId: peer,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: req.toJson(),
    );
    await engine.handleBulkSubtreeRequest(msg, peer);
    final updates = transport.ofType(BleConstants.messageTypeDataUpdate);
    // 3 rows, batch size 10 → a single data_update carrying all 3.
    expect(updates, hasLength(1));
    final records = updates.single.payload['records'] as List;
    expect(records, hasLength(3));
    expect(
      records.map((r) => (r as Map)['patientId']).toSet(),
      {'P1', 'P2', 'P3'},
    );
    expect(updates.single.senderDeviceId, localDevice,
        reason: 'shipped rows carry our device id for relay split-horizon');
  });

  // ── Manifest-exchange responder ──────────
  BleMessage protoMsg(String type, Map<String, dynamic> payload) => BleMessage(
        messageId: 'm-${DateTime.now().microsecondsSinceEpoch}',
        messageType: type,
        senderDeviceId: peer,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: payload,
      );

  test('handleManifestRequest returns a cursor page with baseRoot + entries',
      () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
    await engine.handleManifestRequest(
      protoMsg(
        BleConstants.messageTypeManifestRequest,
        const ManifestRequest(
          requestId: 'r1',
          table: 'patients',
          afterId: null,
          limit: 40,
          targetDeviceId: localDevice,
        ).toJson(),
      ),
      peer,
    );
    final pages = transport.ofType(BleConstants.messageTypeManifestPage);
    expect(pages, hasLength(1));
    final page = ManifestPage.fromJson(pages.single.payload);
    expect(page.requestId, 'r1');
    expect(page.baseRoot, isNotEmpty);
    expect(page.entries.map((e) => e.rowId), ['P1', 'P2']); // PK-sorted
    expect(page.hasMore, isFalse);
  });

  test('handleManifestRequest paginates by the afterId cursor', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
    await _seedPatient(db, id: 'P3', lamport: 3, leafHash: 'cc' * 16);
    await engine.handleManifestRequest(
      protoMsg(
        BleConstants.messageTypeManifestRequest,
        const ManifestRequest(
          requestId: 'r1',
          table: 'patients',
          afterId: null,
          limit: 2,
          targetDeviceId: localDevice,
        ).toJson(),
      ),
      peer,
    );
    final page1 = ManifestPage.fromJson(
        transport.ofType(BleConstants.messageTypeManifestPage).single.payload);
    expect(page1.entries.map((e) => e.rowId), ['P1', 'P2']);
    expect(page1.hasMore, isTrue);
    expect(page1.nextAfterId, 'P2');

    transport.sent.clear();
    await engine.handleManifestRequest(
      protoMsg(
        BleConstants.messageTypeManifestRequest,
        const ManifestRequest(
          requestId: 'r1',
          table: 'patients',
          afterId: 'P2',
          limit: 2,
          targetDeviceId: localDevice,
        ).toJson(),
      ),
      peer,
    );
    final page2 = ManifestPage.fromJson(
        transport.ofType(BleConstants.messageTypeManifestPage).single.payload);
    expect(page2.entries.map((e) => e.rowId), ['P3']);
    expect(page2.hasMore, isFalse);
  });

  test('handleManifestRequest ignores a request addressed to another device',
      () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await engine.handleManifestRequest(
      protoMsg(
        BleConstants.messageTypeManifestRequest,
        const ManifestRequest(
          requestId: 'r1',
          table: 'patients',
          afterId: null,
          limit: 40,
          targetDeviceId: 'some-other-phone',
        ).toJson(),
      ),
      peer,
    );
    expect(transport.ofType(BleConstants.messageTypeManifestPage), isEmpty);
  });

  test(
      'handleBatchRowRequest ships the requested rows + a batch_row_done '
      'with sent/missing ids', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
    await engine.handleBatchRowRequest(
      protoMsg(
        BleConstants.messageTypeBatchRowRequest,
        const BatchRowRequest(
          requestId: 'r2',
          table: 'patients',
          rowIds: ['P1', 'P2', 'PX'],
          targetDeviceId: localDevice,
        ).toJson(),
      ),
      peer,
    );
    final updates = transport.ofType(BleConstants.messageTypeDataUpdate);
    expect(updates, hasLength(1)); // 2 rows < batch size 10
    expect(
      (updates.single.payload['records'] as List)
          .map((r) => (r as Map)['patientId'])
          .toSet(),
      {'P1', 'P2'},
    );
    final dones = transport.ofType(BleConstants.messageTypeBatchRowDone);
    expect(dones, hasLength(1));
    final done = BatchRowDone.fromJson(dones.single.payload);
    expect(done.sentIds.toSet(), {'P1', 'P2'});
    expect(done.missingIds, ['PX']);
  });

  test(
      'startManifestSync drives the initiator: page → diff → '
      'batch_row_request (engine wiring)', () async {
    // Local empty → pull the whole manifest.
    await engine.startManifestSync(peer, 'patients', 'phB');
    final reqId = ManifestRequest.fromJson(transport
            .ofType(BleConstants.messageTypeManifestRequest)
            .single
            .payload)
        .requestId;
    transport.sent.clear();
    await engine.handleManifestPage(
      protoMsg(
        BleConstants.messageTypeManifestPage,
        ManifestPage(
          requestId: reqId,
          table: 'patients',
          baseRoot: 'r',
          afterId: null,
          nextAfterId: 'P2',
          hasMore: false,
          entries: const [
            LeafManifestEntry(rowId: 'P1', leafHash: 'aa'),
            LeafManifestEntry(rowId: 'P2', leafHash: 'bb'),
          ],
        ).toJson(),
      ),
      peer,
    );
    final brs = transport.ofType(BleConstants.messageTypeBatchRowRequest);
    expect(brs, hasLength(1));
    expect(BatchRowRequest.fromJson(brs.single.payload).rowIds, ['P1', 'P2']);
  });
}
