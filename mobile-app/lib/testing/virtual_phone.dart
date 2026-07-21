// test/mesh/core/virtual_phone.dart
import 'dart:async';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/repository/message_queue_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

class VirtualPhone {
  final String deviceId;
  final String deviceName;
  final SyncTransport transport;

  late AppDatabase db;
  late LamportClockService clock;
  late SyncEngine syncEngine;
  late PatientRepository patientRepo;
  late VitalSignRepository vitalRepo;
  late MedicalRecordRepository recordRepo;
  late SyncRepository syncRepo;
  late MessageQueueRepository queueRepo;
  late ConflictNotifier conflictNotifier;
  late ConflictQueueService conflictQueue;

  StreamSubscription<TransportEvent>? _eventSub;

  // Pending processDataUpdate futures fired by the transport listener.
  final List<Future<void>> _pendingUpdates = [];

  // Track everything we create for integrity checks.
  final List<String> createdPatientIds = [];
  final List<String> createdVitalIds = [];
  final List<String> createdRecordIds = [];

  VirtualPhone({
    required this.deviceId,
    required this.deviceName,
    required this.transport,
  });

  Future<void> setup() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());

    final syncRepoImpl =
        SyncRepositoryImpl(db.syncLogsDao, db.deviceMetadataDao);
    syncRepo = syncRepoImpl;

    // Seed the device metadata row with our controlled deviceId.
    await db.deviceMetadataDao.upsert(
      DeviceMetadataTableCompanion.insert(
        deviceId: deviceId,
        deviceName: deviceName,
        deviceType: 'mobile',
        firstSeenAt: DateTime.now(),
      ),
    );

    clock = LamportClockService(
      db.deviceMetadataDao,
      deviceId,
      // Self-heal the clock on boot from durable row lamports.
      highestRowLamport: () async {
        final maxes = await Future.wait([
          db.patientsDao.maxLamport(),
          db.vitalSignsDao.maxLamport(),
          db.medicalRecordsDao.maxLamport(),
        ]);
        return maxes.reduce((a, b) => a > b ? a : b);
      },
    );
    await clock.init();

    patientRepo = PatientRepositoryImpl(db.patientsDao);
    vitalRepo = VitalSignRepositoryImpl(db.vitalSignsDao);
    recordRepo = MedicalRecordRepositoryImpl(db.medicalRecordsDao);
    queueRepo = MessageQueueRepositoryImpl(db.messageQueueDao);

    conflictNotifier = ConflictNotifier();
    conflictQueue = ConflictQueueService(
      branchesDao: db.conflictBranchesDao,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
    );
    final conflictQueueService = conflictQueue;
    syncEngine = SyncEngine(
      transport: transport,
      clock: clock,
      patientRepo: patientRepo,
      vitalRepo: vitalRepo,
      recordRepo: recordRepo,
      syncRepo: syncRepo,
      queueRepo: queueRepo,
      conflictQueue: conflictQueueService,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      vitalSignsDao: db.vitalSignsDao,
      staffNameProvider: () async => deviceName,
      conflictNotifier: conflictNotifier,
      merkleBuilder: MerkleTreeBuilder(db),
      // Mesh-sim tests run multiple back-to-back digest rounds inside
      // a single in-process tick; the production 2-minute cooldown
      // would block all but the first round. Tests should still
      // exercise the cooldown logic via the unit tests in
      // `sync_engine_merkle_wiring_test.dart`.
      digestRequestCooldown: const Duration(milliseconds: 1),
    );

    // Listen for incoming messages and feed them into the sync engine.
    // Mirrors `SyncCoordinator` in the real app: routes `data_update`s
    // and anti-entropy message types to the corresponding engine
    // handlers. Acks are not needed in the simulation because the
    // virtual transport does not advance any watermark from them in
    // these scenarios.
    _eventSub = transport.events.listen((event) {
      if (event.type != BleEventType.messageReceived ||
          event.message == null ||
          event.deviceId == null) {
        return;
      }
      final msg = event.message!;
      final peer = event.deviceId!;
      final mt = msg.messageType;
      Future<void>? f;
      if (mt == BleConstants.messageTypeDataUpdate) {
        f = syncEngine.processDataUpdate(msg, peer);
      } else if (mt == BleConstants.messageTypeDigestAnnounce) {
        f = syncEngine.handleDigestAnnounce(msg, peer);
      } else if (mt == BleConstants.messageTypeDigestRequest) {
        f = syncEngine.handleDigestRequest(msg, peer);
      } else if (mt == BleConstants.messageTypeMerkleWalkRequest) {
        f = syncEngine.handleMerkleWalkRequest(msg, peer);
      } else if (mt == BleConstants.messageTypeMerkleWalkResponse) {
        f = syncEngine.handleMerkleWalkResponse(msg, peer);
      } else if (mt == BleConstants.messageTypeRowRequest) {
        f = syncEngine.handleRowRequest(msg, peer);
      } else if (mt == BleConstants.messageTypeBulkSubtreeRequest) {
        f = syncEngine.handleBulkSubtreeRequest(msg, peer);
      } else if (mt == BleConstants.messageTypeManifestRequest) {
        f = syncEngine.handleManifestRequest(msg, peer);
      } else if (mt == BleConstants.messageTypeManifestPage) {
        f = syncEngine.handleManifestPage(msg, peer);
      } else if (mt == BleConstants.messageTypeBatchRowRequest) {
        f = syncEngine.handleBatchRowRequest(msg, peer);
      } else if (mt == BleConstants.messageTypeBatchRowDone) {
        f = syncEngine.handleBatchRowDone(msg, peer);
      }
      if (f != null) {
        _pendingUpdates.add(f);
        f.whenComplete(() => _pendingUpdates.remove(f));
      }
    });
  }

  Future<Patient> createPatient({
    required String firstName,
    required String lastName,
    String gender = 'Other',
    String? ward,
  }) async {
    final id = UuidGenerator.generate();
    final now = DateTime.now();
    final companion = PatientsCompanion(
      patientId: Value(id),
      firstName: Value(firstName),
      lastName: Value(lastName),
      dateOfBirth: Value(DateTime(1990, 1, 1)),
      gender: Value(gender),
      registrationDate: Value(now),
      currentWard: Value(ward),
      lamportTimestamp: Value(clock.tick()),
      originDeviceId: Value(deviceId),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    );
    await clock.persist();
    await patientRepo.create(companion);
    createdPatientIds.add(id);
    final patient = await patientRepo.findById(id);
    return patient!;
  }

  /// Seed a deterministic patient row keyed by [id] and [seed]. Two
  /// phones that call this with the same `(id, seed)` pair end up with
  /// bit-identical rows — same primary key, same content fields, same
  /// lamport, same `originDeviceId` (`'seed'`) — and therefore the same
  /// `row_leaf_hash`. Used by the manifest convergence tests to build a
  /// large shared baseline cheaply; the production Lamport clock is
  /// deliberately bypassed because the goal here is to construct a
  /// pair of phones whose patient trees already agree everywhere except
  /// at the K rows the test mutates afterwards.
  ///
  /// Does NOT push the local clock or append to [createdPatientIds] —
  /// these rows pre-exist the simulation and live below any "we made
  /// this" bookkeeping.
  Future<void> seedIdenticalPatient({
    required String id,
    required int seed,
  }) async {
    final ts = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    final companion = PatientsCompanion(
      patientId: Value(id),
      firstName: Value('Seed-$seed'),
      lastName: Value('Patient'),
      dateOfBirth: Value(ts),
      gender: const Value('Other'),
      registrationDate: Value(ts),
      lamportTimestamp: Value(seed + 1),
      originDeviceId: const Value('seed'),
      lastModifiedDeviceId: const Value('seed'),
      lastModifiedAt: Value(ts),
    );
    await patientRepo.create(companion);
  }

  /// Overwrite the patient row at [id] with content different from the
  /// version a [seedIdenticalPatient] call would have produced for the
  /// same `id`. Used by the K-divergent manifest test to construct rows
  /// whose `row_leaf_hash` no longer matches the peer's — exactly the
  /// the manifest set-diff must identify by its changed leaf hash.
  ///
  /// Bypasses the Lamport tick / clock-persist bookkeeping deliberately:
  /// the goal is to inject a *content* divergence that the Merkle root
  /// must surface, not to exercise the conflict resolver. The lamport
  /// is bumped by one above the seed so the divergent row is causally
  /// newer than the shared baseline — that matches the way a real
  /// concurrent edit would land in production.
  Future<void> injectDivergentPatient({
    required String id,
    required int seed,
  }) async {
    final ts = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    // Capture the seeded content hash before we mutate the row so the
    // resulting write looks, on the wire, like an honest edit that
    // descends from the shared baseline: parentLamport / parentRowHash
    // point at the version the peer still has, which lets the
    // receiver fast-forward via the Phase A parent-match gate instead
    // of queueing a branch. Without this the test would converge on
    // the row identity but the peer would never adopt the new content.
    final preHash = await currentPatientContentHash(id);
    if (preHash == null) {
      throw StateError('injectDivergentPatient($id) requires the row to '
          'already exist — call seedIdenticalPatient first');
    }
    final companion = PatientsCompanion(
      patientId: Value(id),
      firstName: Value('Diverged-$seed-${deviceId.substring(0, 4)}'),
      lastName: const Value('Patient'),
      dateOfBirth: Value(ts),
      gender: const Value('Other'),
      registrationDate: Value(ts),
      lamportTimestamp: Value(seed + 1000000),
      originDeviceId: Value(deviceId),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(ts),
      parentLamport: Value(seed + 1), // matches the seeded row's lamport
      parentRowHash: Value(preHash),
    );
    await patientRepo.update(companion);
  }

  Future<VitalSign> createVital({
    required String patientId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async {
    final id = UuidGenerator.generate();
    final now = DateTime.now();
    final companion = VitalSignsCompanion(
      vitalId: Value(id),
      patientId: Value(patientId),
      measurementTime: Value(now),
      temperature: Value(temperature),
      heartRate: Value(heartRate),
      systolicBp: Value(systolicBp),
      diastolicBp: Value(diastolicBp),
      measuredBy: Value(deviceName),
      lamportTimestamp: Value(clock.tick()),
      originDeviceId: Value(deviceId),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    );
    await clock.persist();
    await vitalRepo.create(companion);
    createdVitalIds.add(id);
    final vital = await vitalRepo.findById(id);
    return vital!;
  }

  /// Persist a local edit to `patientId`. When [parentLamport] /
  /// [parentRowHash] are supplied they're stamped on the row, which is
  /// what the sync engine ships on the wire as `parentLamport` /
  /// `parentRowHash` so the receiving phone can fast-forward (parent
  /// matches local) or queue a branch (it doesn't). Pass them whenever
  /// the test cares about parent-match semantics; leave them null for
  /// the legacy behaviour where the edit looks "orphan" on the wire.
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
    int? parentLamport,
    String? parentRowHash,
  }) async {
    final now = DateTime.now();
    final companion = PatientsCompanion(
      patientId: Value(patientId),
      firstName: firstName != null ? Value(firstName) : const Value.absent(),
      lastName: lastName != null ? Value(lastName) : const Value.absent(),
      lamportTimestamp: Value(clock.tick()),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
      parentLamport:
          parentLamport != null ? Value(parentLamport) : const Value.absent(),
      parentRowHash:
          parentRowHash != null ? Value(parentRowHash) : const Value.absent(),
    );
    await clock.persist();
    await patientRepo.update(companion);
  }

  /// Content-only hash of the patient row currently on disk — the same
  /// value the next edit must stamp into `parentRowHash` for the
  /// receiver to recognise the write as descending from this version.
  /// Returns null when the row doesn't exist.
  Future<String?> currentPatientContentHash(String patientId) =>
      db.patientsDao.currentContentHash(patientId);

  /// All pending conflict branches recorded against `patientId` on
  /// this phone — oldest-first.
  Future<List<ConflictBranch>> branchesForPatient(String patientId) =>
      conflictQueue.branchesFor('patients', patientId);

  /// Single-patient lookup convenience for tests.
  Future<Patient?> findPatient(String patientId) =>
      patientRepo.findById(patientId);

  Future<void> deletePatient(String patientId) async {
    final ts = clock.tick();
    await clock.persist();
    await patientRepo.softDelete(
      patientId,
      lastModifiedAt: DateTime.now(),
      lamportTimestamp: ts,
      lastModifiedDeviceId: deviceId,
    );
  }

  /// Wait for all in-flight processDataUpdate calls to finish.
  Future<void> drainPendingUpdates() async {
    while (_pendingUpdates.isNotEmpty) {
      await Future.wait(List.of(_pendingUpdates));
    }
  }

  /// Visible-for-testing accessor: how many handler futures are still
  /// in flight on this phone right now? Mesh tests poll this when
  /// waiting for the multi-step manifest pipeline to settle.
  int get pendingUpdatesCount => _pendingUpdates.length;

  Future<SyncSummary> syncWith(String peerId) async {
    return syncEngine.performSync(peerId);
  }

  Future<List<Patient>> allPatients() async {
    return patientRepo.watchAll().first;
  }

  Future<List<VitalSign>> allVitals() async {
    // Get all vitals across all patients — query the DAO directly.
    return (db.select(db.vitalSigns)..where((v) => v.isDeleted.equals(false)))
        .get();
  }

  Future<List<MedicalRecord>> allRecords() async {
    return (db.select(db.medicalRecords)
          ..where((r) => r.isDeleted.equals(false)))
        .get();
  }

  int get lamportClockValue => clock.current;

  Future<void> teardown() async {
    await _eventSub?.cancel();
    await transport.dispose();
    await db.close();
  }
}
