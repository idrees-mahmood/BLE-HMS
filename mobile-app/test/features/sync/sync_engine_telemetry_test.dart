// sync telemetry — telemetry emit-site coverage for [SyncEngine] and
// [ConflictResolutionService].
//
// These tests don't re-validate the conflict-detection logic (that lives
// in `sync_engine_parent_match_test.dart` and
// `conflict_resolution_service_test.dart`). They only assert that, when
// the engine/service is wired to a live [DebugEventEmitter], the right
// envelope is emitted at the right transition:
//
//   - genuine fork on inbound write → `conflict_raised`
//   - sentinel-match on inbound write → `conflict_resolved_remote`
//   - local merge-commit via [ConflictResolutionService] →
//     `conflict_resolved_local`
//   - outbound `data_update` flush → `data_update_sent` carries
//     `byte_size` for the bandwidth assertion.
//   - vital-signs G-Set silent reject → no `conflict_raised`.
import 'dart:async';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/repository/message_queue_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/sync/row_digest.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';
import 'package:hms_offline/features/testing/test_mode_service.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

class _NullTransport implements SyncTransport {
  final _events = StreamController<TransportEvent>.broadcast();
  @override
  Stream<TransportEvent> get events => _events.stream;
  @override
  Future<void> sendMessage(String peerDeviceId, BleMessage message) async {}
  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerDeviceId) async =>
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
}

void main() {
  late AppDatabase db;
  late SyncEngine engine;
  late ConflictResolutionService resolver;
  late ConflictQueueService conflictQueue;
  late TestModeService testMode;
  late List<Map<String, Object?>> captured;
  late DebugEventEmitter emitter;
  late LamportClockService clock;

  const peer = 'phone-B';
  const localDevice = 'phone-A';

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
    captured = <Map<String, Object?>>[];
    testMode = TestModeService()..begin(testId: 't-telemetry', step: 'main');
    emitter = DebugEventEmitter(service: testMode, sink: captured.add);
    conflictQueue = ConflictQueueService(
      branchesDao: db.conflictBranchesDao,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
    );
    clock = LamportClockService(db.deviceMetadataDao, localDevice);
    await clock.init();
    engine = SyncEngine(
      transport: _NullTransport(),
      clock: clock,
      patientRepo: PatientRepositoryImpl(db.patientsDao),
      vitalRepo: VitalSignRepositoryImpl(db.vitalSignsDao),
      recordRepo: MedicalRecordRepositoryImpl(db.medicalRecordsDao),
      syncRepo: SyncRepositoryImpl(db.syncLogsDao, db.deviceMetadataDao),
      queueRepo: MessageQueueRepositoryImpl(db.messageQueueDao),
      conflictQueue: conflictQueue,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      vitalSignsDao: db.vitalSignsDao,
      merkleBuilder: MerkleTreeBuilder(db),
    );
    engine.setDebugEmitter(emitter);
    resolver = ConflictResolutionService(
      db: db,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      branchesDao: db.conflictBranchesDao,
      conflictQueue: conflictQueue,
      clock: clock,
      localDeviceId: localDevice,
      wallClock: () => DateTime.utc(2026, 5, 20, 12),
      debugEmitter: emitter,
    );
  });

  tearDown(() async => db.close());

  List<Map<String, Object?>> eventsOfType(String type) =>
      captured.where((e) => e['event_type'] == type).toList();

  Map<String, dynamic> payloadOf(Map<String, Object?> e) =>
      e['payload']! as Map<String, dynamic>;

  // ── Helpers ────────────────────────────────────────────────────────────

  Map<String, dynamic> patientJson({
    required String id,
    String firstName = 'Ada',
    int lamport = 1,
    int? parentLamport,
    String? parentRowHash,
  }) =>
      {
        'patientId': id,
        'firstName': firstName,
        'lastName': 'Lovelace',
        'dateOfBirth': DateTime.utc(1990, 1, 1).toIso8601String(),
        'gender': 'F',
        'phoneNumber': null,
        'emergencyContact': null,
        'bloodType': null,
        'allergies': null,
        'chronicConditions': null,
        'admissionNotes': null,
        'registrationDate': DateTime.utc(2026, 1, 1).toIso8601String(),
        'currentWard': null,
        'assignedDoctor': null,
        'lamportTimestamp': lamport,
        'originDeviceId': 'phone-B',
        'lastModifiedDeviceId': 'phone-B',
        'lastModifiedAt': DateTime.utc(2026, 5, 14).toIso8601String(),
        'isDeleted': false,
        'parentLamport': parentLamport,
        'parentRowHash': parentRowHash,
      };

  Map<String, dynamic> vitalJson({required String id, int lamport = 1}) => {
        'vitalId': id,
        'patientId': 'P-V',
        'measurementTime': DateTime.utc(2026, 5, 14).toIso8601String(),
        'temperature': 36.6,
        'heartRate': null,
        'systolicBp': null,
        'diastolicBp': null,
        'respiratoryRate': null,
        'oxygenSaturation': null,
        'measuredBy': 'phone-B',
        'notes': null,
        'lamportTimestamp': lamport,
        'originDeviceId': 'phone-B',
        'lastModifiedDeviceId': 'phone-B',
        'lastModifiedAt': DateTime.utc(2026, 5, 14).toIso8601String(),
        'isDeleted': false,
        'correctsVitalId': null,
      };

  BleMessage updateMessage({
    required String dataType,
    required List<Map<String, dynamic>> records,
  }) {
    return BleMessage(
      messageId: 'msg-${DateTime.now().microsecondsSinceEpoch}',
      messageType: BleConstants.messageTypeDataUpdate,
      senderDeviceId: peer,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: {
        'dataType': dataType,
        'operation': BleConstants.operationUpdate,
        'records': records,
      },
    );
  }

  Future<void> seedPatient(
    String id, {
    String firstName = 'Ada',
    int lamport = 1,
  }) async {
    await db.patientsDao.upsert(PatientsCompanion(
      patientId: Value(id),
      firstName: Value(firstName),
      lastName: const Value('Lovelace'),
      dateOfBirth: Value(DateTime.utc(1990, 1, 1)),
      gender: const Value('F'),
      registrationDate: Value(DateTime.utc(2026, 1, 1)),
      lamportTimestamp: Value(lamport),
      originDeviceId: const Value(localDevice),
      lastModifiedDeviceId: const Value(localDevice),
      lastModifiedAt: Value(DateTime.utc(2026, 5, 1)),
    ));
  }

  // ── Tests ──────────────────────────────────────────────────────────────

  group('SyncEngine telemetry', () {
    test('processDataUpdate emits conflict_raised on parent-hash mismatch',
        () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Edith',
              lamport: 2,
              parentLamport: 1,
              parentRowHash: '0' * 32,
            ),
          ],
        ),
        peer,
      );
      final raised = eventsOfType('conflict_raised');
      expect(raised, hasLength(1));
      final p = payloadOf(raised.single);
      expect(p['table'], 'patients');
      expect(p['row_id'], 'P1');
      expect(p['remote_device_id'], peer);
      expect(p['parent_lamport'], 1);
      expect(p['byte_size'], isA<int>());
      expect(p['byte_size'] as int, greaterThan(0));
    });

    test('processDataUpdate emits conflict_resolved_remote on sentinel match',
        () async {
      // Seed local row, then queue a branch so a sentinel-close path is
      // exercised on the next inbound write.
      await seedPatient('P1', firstName: 'Ada', lamport: 1);
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      final branchHash = 'bb' * 16;
      await db.conflictBranchesDao.insertBranch(
        id: 'b1',
        rowId: 'P1',
        tableName: 'patients',
        lamport: 2,
        parentLamport: 1,
        parentRowHash: localHash,
        rowHash: branchHash,
        lastModifiedDeviceId: 'phone-C',
        lastModifiedAt: DateTime.utc(2026, 5, 14),
        isDeleted: false,
        payloadJson: '{}',
        observedAt: DateTime.utc(2026, 5, 14),
      );
      await db.patientsDao.setConflictPending('P1', true);
      // Compute sentinel as the engine will.
      final sentinel = sentinelHash([localHash, branchHash]);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Merged',
              lamport: 5,
              parentLamport: 2,
              parentRowHash: sentinel,
            ),
          ],
        ),
        peer,
      );

      final resolved = eventsOfType('conflict_resolved_remote');
      expect(resolved, hasLength(1));
      final p = payloadOf(resolved.single);
      expect(p['table'], 'patients');
      expect(p['row_id'], 'P1');
      expect(p['remote_device_id'], peer);
      expect(p['merged_branch_count'], 1);
      // And no conflict_raised was emitted (the row closed, didn't fork).
      expect(eventsOfType('conflict_raised'), isEmpty);
    });

    test('vital_signs G-Set rejection emits no conflict_raised (silent drop)',
        () async {
      // Seed a vital locally then receive an edit for the same vital_id —
      // the engine rejects it silently (G-Set collision rule) and the
      // harness should see no conflict telemetry for the drop.
      await db.vitalSignsDao.insertIfAbsent(
        VitalSignsCompanion.insert(
          vitalId: 'V1',
          patientId: 'P-V',
          measurementTime: DateTime.utc(2026, 5, 14),
          temperature: const Value(36.6),
          measuredBy: 'phone-A',
          lamportTimestamp: 1,
          originDeviceId: 'phone-A',
          lastModifiedDeviceId: 'phone-A',
          lastModifiedAt: DateTime.utc(2026, 5, 14),
        ),
      );
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypeVitalSigns,
          records: [vitalJson(id: 'V1', lamport: 99)],
        ),
        peer,
      );
      expect(eventsOfType('conflict_raised'), isEmpty);
      expect(eventsOfType('conflict_resolved_remote'), isEmpty);
    });
  });

  group('SyncEngine row_request telemetry', () {
    test('handleRowRequest emits row_request_fulfilled when the row exists',
        () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);
      final reqMsg = BleMessage(
        messageId: 'rr-1',
        messageType: BleConstants.messageTypeRowRequest,
        senderDeviceId: peer,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: {'table': 'patients', 'row_id': 'P1'},
      );
      await engine.handleRowRequest(reqMsg, peer);
      final fulfilled = eventsOfType('row_request_fulfilled');
      expect(fulfilled, hasLength(1));
      final p = payloadOf(fulfilled.single);
      expect(p['table'], 'patients');
      expect(p['row_id'], 'P1');
      expect(p['byte_size'] as int, greaterThan(0));
    });

    test('handleRowRequest for a missing row emits nothing', () async {
      final reqMsg = BleMessage(
        messageId: 'rr-2',
        messageType: BleConstants.messageTypeRowRequest,
        senderDeviceId: peer,
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: {'table': 'patients', 'row_id': 'GHOST'},
      );
      await engine.handleRowRequest(reqMsg, peer);
      expect(eventsOfType('row_request_fulfilled'), isEmpty);
    });
  });

  group('ConflictResolutionService telemetry', () {
    test('resolvePatient emits conflict_resolved_local after merge-commit',
        () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await db.conflictBranchesDao.insertBranch(
        id: 'b1',
        rowId: 'P1',
        tableName: 'patients',
        lamport: 3,
        parentLamport: 1,
        parentRowHash: localHash,
        rowHash: 'aa' * 16,
        lastModifiedDeviceId: 'phone-B',
        lastModifiedAt: DateTime.utc(2026, 5, 14),
        isDeleted: false,
        payloadJson: '{}',
        observedAt: DateTime.utc(2026, 5, 14),
      );
      await db.patientsDao.setConflictPending('P1', true);

      final merged =
          (await db.patientsDao.findById('P1'))!.copyWith(firstName: 'Merged');
      await resolver.resolvePatient('P1', merged);

      final events = eventsOfType('conflict_resolved_local');
      expect(events, hasLength(1));
      final p = payloadOf(events.single);
      expect(p['table'], 'patients');
      expect(p['row_id'], 'P1');
      expect(p['merged_branch_count'], 1);
      expect(p['sentinel_hash'], isA<String>());
      expect((p['sentinel_hash'] as String).isNotEmpty, isTrue);
    });
  });
}
