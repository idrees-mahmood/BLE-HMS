// Parent-match conflict-detection scenarios for `SyncEngine.processDataUpdate`.
//
// Parent-match conflict handling replaces the former LWW behaviour in
// `services/conflict_resolver.dart`; every concurrent edit on the
// patients / medical_records tables must now appear as a branch row in
// `conflict_branches`, and vital_signs becomes a G-Set with explicit
// corrections.
//
// Each test exercises the full inbound path: builds a `data_update`
// `BleMessage`, calls `engine.processDataUpdate(...)`, then asserts on
// the resulting database state (main row, branches table,
// `conflict_pending`) and any events emitted on the
// [ConflictNotifier].
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/repository/message_queue_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/sync/row_digest.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

/// A no-op [SyncTransport] for tests that don't care about outbound
/// traffic. The inbound test path calls `transport.sendMessage` for
/// the ack at the end of `processDataUpdate`; we simply swallow it.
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
  late ConflictNotifier notifier;
  late ConflictQueueService conflictQueue;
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
    notifier = ConflictNotifier();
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
      conflictNotifier: notifier,
      merkleBuilder: MerkleTreeBuilder(db),
    );
  });

  tearDown(() async {
    await notifier.dispose();
    await db.close();
  });

  // ── Builders ─────────────────────────────────────────────────────────────

  Map<String, dynamic> patientJson({
    required String id,
    String firstName = 'Ada',
    String lastName = 'Lovelace',
    int lamport = 1,
    int? parentLamport,
    String? parentRowHash,
    String lastModifiedDeviceId = 'phone-B',
    bool isDeleted = false,
  }) {
    return {
      'patientId': id,
      'firstName': firstName,
      'lastName': lastName,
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
      'lastModifiedDeviceId': lastModifiedDeviceId,
      'lastModifiedAt': DateTime.utc(2026, 5, 14).toIso8601String(),
      'isDeleted': isDeleted,
      'parentLamport': parentLamport,
      'parentRowHash': parentRowHash,
      'version': 1,
    };
  }

  Map<String, dynamic> vitalJson({
    required String id,
    String patientId = 'P-V',
    int lamport = 1,
    String? correctsVitalId,
    double? temperature,
    bool isDeleted = false,
  }) {
    return {
      'vitalId': id,
      'patientId': patientId,
      'measurementTime': DateTime.utc(2026, 5, 14).toIso8601String(),
      'temperature': temperature,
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
      'isDeleted': isDeleted,
      'correctsVitalId': correctsVitalId,
      'version': 1,
    };
  }

  BleMessage updateMessage({
    required String dataType,
    required List<Map<String, dynamic>> records,
    int senderLamport = 0,
  }) {
    return BleMessage(
      messageId: 'msg-${DateTime.now().microsecondsSinceEpoch}',
      messageType: BleConstants.messageTypeDataUpdate,
      senderDeviceId: peer,
      senderLamportClock: senderLamport,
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

  /// Seed a patient locally — uses the standard DAO upsert so
  /// `row_leaf_hash` and `conflict_pending` end up in their natural
  /// post-write state.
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

  /// Compute the content hash of the locally-seeded patient row
  /// reproducing what the DAO would compute on disk. Used to build
  /// well-formed parent pointers in scenario tests.
  Future<String> localPatientHash(String id) async {
    final hash = await db.patientsDao.currentContentHash(id);
    return hash!;
  }

  // ── Patients ─────────────────────────────────────────────────────────────

  group('processDataUpdate — patients', () {
    test('create with no local row inserts unconditionally', () async {
      final events = <ConflictEvent>[];
      final sub = notifier.events.listen(events.add);
      addTearDown(sub.cancel);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [patientJson(id: 'P1', lamport: 2)],
        ),
        peer,
      );
      await Future<void>.delayed(Duration.zero);

      final row = await db.patientsDao.findById('P1');
      expect(row, isNotNull);
      expect(row!.firstName, 'Ada');
      expect(await conflictQueue.branchesFor('patients', 'P1'), isEmpty);
      expect(row.conflictPending, isFalse);
      // Insert capture fires (it's a fresh row, no conflict).
      expect(events.where((e) => e.kind == ConflictKind.insert), hasLength(1));
      // No raised/resolved events.
      expect(events.where((e) => e.kind == ConflictKind.raised), isEmpty);
    });

    test('fast-forward when parent_lamport+parent_row_hash match local',
        () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);
      final parentHash = await localPatientHash('P1');

      final events = <ConflictEvent>[];
      final sub = notifier.events.listen(events.add);
      addTearDown(sub.cancel);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Edith',
              lamport: 2,
              parentLamport: 1,
              parentRowHash: parentHash,
            ),
          ],
        ),
        peer,
      );
      await Future<void>.delayed(Duration.zero);

      final row = await db.patientsDao.findById('P1');
      expect(row!.firstName, 'Edith');
      expect(row.lamportTimestamp, 2);
      expect(row.conflictPending, isFalse);
      expect(await conflictQueue.branchesFor('patients', 'P1'), isEmpty);
      // Silent fast-forward — no notifier event of any kind.
      expect(events, isEmpty);
    });

    test('branch queued when parent_row_hash mismatches local', () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);

      final events = <ConflictEvent>[];
      final sub = notifier.events.listen(events.add);
      addTearDown(sub.cancel);

      // Wrong parent hash — the peer thinks it descends from a different
      // version of P1 than the one on disk.
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Grace',
              lamport: 2,
              parentLamport: 1,
              parentRowHash: '0' * 32,
            ),
          ],
        ),
        peer,
      );
      await Future<void>.delayed(Duration.zero);

      // Local row untouched.
      final row = await db.patientsDao.findById('P1');
      expect(row!.firstName, 'Ada');
      expect(row.conflictPending, isTrue);
      // Branch persisted.
      final branches = await conflictQueue.branchesFor('patients', 'P1');
      expect(branches, hasLength(1));
      expect(branches.first.lamport, 2);
      // Event emitted.
      expect(events.where((e) => e.kind == ConflictKind.raised), hasLength(1));
    });

    test('multiple peers concurrent → multiple branches queued on same row',
        () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Grace',
              lamport: 2,
              parentLamport: 1,
              parentRowHash: '0' * 32,
              lastModifiedDeviceId: 'phone-X',
            ),
          ],
        ),
        peer,
      );
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Hopper',
              lamport: 3,
              parentLamport: 1,
              parentRowHash: '0' * 32,
              lastModifiedDeviceId: 'phone-Y',
            ),
          ],
        ),
        'phone-C',
      );

      final branches = await conflictQueue.branchesFor('patients', 'P1');
      expect(branches, hasLength(2));
      expect(branches.map((b) => b.lastModifiedDeviceId).toSet(),
          {'phone-X', 'phone-Y'});
      expect((await db.patientsDao.findById('P1'))!.conflictPending, isTrue);
    });

    test('sentinel parent_row_hash closes local branches', () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);
      final localHash = await localPatientHash('P1');

      // Queue two branches.
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Grace',
              lamport: 2,
              parentLamport: 1,
              parentRowHash: '0' * 32,
            ),
          ],
        ),
        peer,
      );
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Hopper',
              lamport: 3,
              parentLamport: 1,
              parentRowHash: '0' * 32,
            ),
          ],
        ),
        'phone-C',
      );
      final branches = await conflictQueue.branchesFor('patients', 'P1');
      expect(branches, hasLength(2));

      // A peer pushes a merge-commit whose parent hash is the sentinel
      // of (localHash + branch rowHashes).
      final sentinel = sentinelHash([
        localHash,
        ...branches.map((b) => b.rowHash),
      ]);

      final events = <ConflictEvent>[];
      final sub = notifier.events.listen(events.add);
      addTearDown(sub.cancel);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Merged',
              lamport: 9,
              parentLamport: 1,
              parentRowHash: sentinel,
            ),
          ],
        ),
        'phone-D',
      );
      await Future<void>.delayed(Duration.zero);

      final row = await db.patientsDao.findById('P1');
      expect(row!.firstName, 'Merged');
      expect(row.lamportTimestamp, 9);
      expect(row.conflictPending, isFalse);
      expect(await conflictQueue.branchesFor('patients', 'P1'), isEmpty);
      expect(
        events.where((e) => e.kind == ConflictKind.resolvedRemotely),
        hasLength(1),
      );
    });

    test('tombstone with matching parent → soft-deletes (no branch)', () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);
      final parentHash = await localPatientHash('P1');

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Ada',
              lamport: 2,
              parentLamport: 1,
              parentRowHash: parentHash,
              isDeleted: true,
            ),
          ],
        ),
        peer,
      );

      final row = await db.patientsDao.findById('P1');
      expect(row!.isDeleted, isTrue);
      expect(row.conflictPending, isFalse);
      expect(await conflictQueue.branchesFor('patients', 'P1'), isEmpty);
    });

    test('tombstone with mismatched parent → queued as branch (no auto-win)',
        () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              firstName: 'Ada',
              lamport: 2,
              parentLamport: 1,
              parentRowHash: '0' * 32,
              isDeleted: true,
            ),
          ],
        ),
        peer,
      );

      final row = await db.patientsDao.findById('P1');
      expect(row!.isDeleted, isFalse);
      expect(row.conflictPending, isTrue);
      final branches = await conflictQueue.branchesFor('patients', 'P1');
      expect(branches, hasLength(1));
      expect(branches.first.isDeleted, isTrue);
    });

    test('absent parent_lamport/parent_row_hash → queued as branch', () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            // No parent fields ⇒ peer on old code.
            patientJson(id: 'P1', firstName: 'Grace', lamport: 2),
          ],
        ),
        peer,
      );

      expect((await db.patientsDao.findById('P1'))!.firstName, 'Ada');
      expect(await conflictQueue.branchesFor('patients', 'P1'), hasLength(1));
    });

    test('sender lamport bumps the local clock regardless of outcome',
        () async {
      await seedPatient('P1', firstName: 'Ada', lamport: 1);

      // Inbound mismatch (branch queues, no fast-forward), but the
      // engine must still observe the sender's lamport.
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(
              id: 'P1',
              lamport: 5,
              parentLamport: 1,
              parentRowHash: '0' * 32,
            ),
          ],
          senderLamport: 42,
        ),
        peer,
      );

      // Lamport clock is persisted into the device row; reading it back
      // demonstrates the bump occurred regardless of the conflict outcome.
      final meta = await db.deviceMetadataDao.getDevice();
      expect(meta!.lamportClock, greaterThanOrEqualTo(42));
    });
  });

  // ── Vital signs ──────────────────────────────────────────────────────────

  group('processDataUpdate — vital_signs', () {
    Future<void> seedVital(
      String id, {
      double? temperature = 37.0,
      String patientId = 'P-V',
    }) async {
      await db.patientsDao.upsert(PatientsCompanion(
        patientId: Value(patientId),
        firstName: const Value('VPatient'),
        lastName: const Value('L'),
        dateOfBirth: Value(DateTime.utc(1990, 1, 1)),
        gender: const Value('F'),
        registrationDate: Value(DateTime.utc(2026, 1, 1)),
        lamportTimestamp: const Value(1),
        originDeviceId: const Value(localDevice),
        lastModifiedDeviceId: const Value(localDevice),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1)),
      ));
      await db.vitalSignsDao.insertIfAbsent(VitalSignsCompanion(
        vitalId: Value(id),
        patientId: Value(patientId),
        measurementTime: Value(DateTime.utc(2026, 5, 14)),
        temperature: Value(temperature),
        measuredBy: const Value(localDevice),
        lamportTimestamp: const Value(1),
        originDeviceId: const Value(localDevice),
        lastModifiedDeviceId: const Value(localDevice),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 14)),
      ));
    }

    test('incoming edit on existing vital_id is dropped silently', () async {
      await seedVital('V1', temperature: 37.0);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypeVitalSigns,
          records: [vitalJson(id: 'V1', temperature: 39.5)],
        ),
        peer,
      );

      final row = await db.vitalSignsDao.findById('V1');
      expect(row!.temperature, 37.0); // Unchanged.
    });

    // Manifest-sync convergence: a soft-delete
    // tombstone is the one legal G-Set transition. If it's dropped like a
    // normal edit, the two sides' roots never match and manifest sync loops
    // forever. A tombstone with a higher lamport must apply.
    test(
        'incoming vital tombstone (higher lamport) soft-deletes an existing '
        'vital', () async {
      await seedVital('V1', temperature: 37.0); // local: not deleted, lamport 1
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypeVitalSigns,
          records: [vitalJson(id: 'V1', isDeleted: true, lamport: 10)],
        ),
        peer,
      );
      final row = await db.vitalSignsDao.findById('V1');
      expect(row!.isDeleted, isTrue, reason: 'tombstone applied → converges');
    });

    test('incoming vital tombstone with a non-higher lamport does not delete',
        () async {
      await seedVital('V1', temperature: 37.0); // local lamport 1
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypeVitalSigns,
          records: [vitalJson(id: 'V1', isDeleted: true, lamport: 1)],
        ),
        peer,
      );
      final row = await db.vitalSignsDao.findById('V1');
      expect(row!.isDeleted, isFalse,
          reason: 'not strictly newer than local → left alone');
    });

    test('incoming new vital_id is accepted via insertIfAbsent', () async {
      await seedVital('V1', temperature: 37.0);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypeVitalSigns,
          records: [vitalJson(id: 'V2', temperature: 38.2)],
        ),
        peer,
      );

      final row = await db.vitalSignsDao.findById('V2');
      expect(row, isNotNull);
      expect(row!.temperature, 38.2);
    });

    test('vital with corrects_vital_id is accepted as a new G-Set row',
        () async {
      await seedVital('V1', temperature: 39.0);

      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypeVitalSigns,
          records: [
            vitalJson(id: 'V2', temperature: 39.5, correctsVitalId: 'V1'),
          ],
        ),
        peer,
      );

      final v1 = await db.vitalSignsDao.findById('V1');
      final v2 = await db.vitalSignsDao.findById('V2');
      expect(v1!.temperature, 39.0); // Original untouched.
      expect(v2!.correctsVitalId, 'V1');
      expect(v2.temperature, 39.5);
    });
  });

  // Round-trip: a `data_update` JSON that was built locally and parsed
  // by the engine must produce an exact fast-forward — guards against
  // a future drift between `_patientToJson` and the DAO's
  // `currentContentHash` computation.
  test('round-trip: outbound JSON parsed back in is a fast-forward', () async {
    await seedPatient('P1', firstName: 'Ada', lamport: 1);
    final localHash = await localPatientHash('P1');

    final j = patientJson(
      id: 'P1',
      firstName: 'Hedy',
      lamport: 7,
      parentLamport: 1,
      parentRowHash: localHash,
    );
    // Sanity: confirm jsonEncode/jsonDecode doesn't drop the parent fields.
    final reparsed =
        Map<String, dynamic>.from(jsonDecode(jsonEncode(j)) as Map);
    expect(reparsed['parentLamport'], 1);
    expect(reparsed['parentRowHash'], localHash);

    await engine.processDataUpdate(
      updateMessage(
        dataType: BleConstants.dataTypePatients,
        records: [reparsed],
      ),
      peer,
    );
    final row = await db.patientsDao.findById('P1');
    expect(row!.firstName, 'Hedy');
    expect(await conflictQueue.branchesFor('patients', 'P1'), isEmpty);
  });

  // Bug-A regression (hardware retest 2026-05-17): the ESP32 re-flushes
  // its queue on every sync_request, so the same data_update arrives
  // repeatedly with the same messageId. Without receiver-side dedup,
  // each replay raises a fresh conflict branch — observed live as
  // "36/37 versions of the same thing".
  group('inbound messageId dedup', () {
    test('duplicate data_update with same messageId is silently skipped',
        () async {
      final patientRow = patientJson(id: 'P1', lamport: 2);
      const fixedMsgId = 'replay-msg-id-1';

      BleMessage replay() => BleMessage(
            messageId: fixedMsgId,
            messageType: BleConstants.messageTypeDataUpdate,
            senderDeviceId: peer,
            senderLamportClock: 2,
            timestamp: DateTime.now(),
            ttl: 5,
            hopCount: 0,
            payload: {
              'dataType': BleConstants.dataTypePatients,
              'operation': BleConstants.operationUpdate,
              'records': [patientRow],
            },
          );

      // First arrival: insert as fresh row.
      await engine.processDataUpdate(replay(), peer);
      final firstClock = clock.current;
      final firstBranches = await conflictQueue.branchesFor('patients', 'P1');
      expect(firstBranches, isEmpty);
      expect((await db.patientsDao.findById('P1'))!.conflictPending, isFalse);

      // 5 more arrivals with identical messageId — should all be skipped.
      for (var i = 0; i < 5; i++) {
        await engine.processDataUpdate(replay(), peer);
      }

      // Lamport clock must NOT have ticked on the duplicate arrivals.
      expect(clock.current, firstClock,
          reason: 'duplicate inbound messageId must not advance Lamport clock');

      // No branches raised for the duplicate arrivals.
      final branches = await conflictQueue.branchesFor('patients', 'P1');
      expect(branches, isEmpty,
          reason:
              'duplicate inbound messageId must not raise conflict branches');
      expect(
        (await db.patientsDao.findById('P1'))!.conflictPending,
        isFalse,
        reason: 'duplicate inbound messageId must not flip conflict_pending',
      );
    });
  });

  // Bug-D regression (hardware retest 2026-05-19): the Merkle row_request
  // fulfilment path constructs a NEW data_update with a fresh envelope
  // UUID carrying identical row content. The Bug-A messageId dedup
  // doesn't catch it. Parent-match then fails (incoming.parent_lamport
  // is null because the underlying write is the original create; local
  // is at lamport 12; null != 12 → branch raised). User observed this
  // live as "12 versions of the same thing" stacking on every walk.
  //
  // Fix: structural-identity short-circuit at the top of the per-table
  // handlers — if local already has a row at the same lamport with the
  // same content hash and the same is_deleted, skip silently.
  group('structural-duplicate guard', () {
    test(
        'identical patient row with a fresh envelope messageId is ignored '
        '(merkle row_request re-arrival)', () async {
      // Pre-seed the local row at lamport 12 — represents the original
      // create result.
      await seedPatient('P1', firstName: 'Ada', lamport: 12);
      final before = await db.patientsDao.findById('P1');
      expect(before, isNotNull);

      // Incoming carries identical content at the same lamport, with
      // parent_lamport=null (it's the original create's metadata
      // faithfully reflected by the peer fulfilling our row_request).
      await engine.processDataUpdate(
        updateMessage(
          dataType: BleConstants.dataTypePatients,
          records: [
            patientJson(id: 'P1', firstName: 'Ada', lamport: 12),
          ],
        ),
        peer,
      );

      // No branch, no conflict_pending, lamport on row unchanged.
      final after = await db.patientsDao.findById('P1');
      expect(after!.lamportTimestamp, 12,
          reason: 'structural duplicate must not bump the row');
      expect(after.conflictPending, isFalse,
          reason: 'structural duplicate must not flip conflict_pending');
      expect(await conflictQueue.branchesFor('patients', 'P1'), isEmpty,
          reason: 'structural duplicate must not raise a branch');
    });
  });
}
