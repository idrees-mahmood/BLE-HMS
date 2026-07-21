// Tests for [ConflictResolutionService]'s transactional merge resolution.
//
// The service writes a user-resolved merge-commit transactionally:
// sentinel `parent_row_hash`, bumped lamport, deleted branches, cleared
// `conflict_pending`. These tests pin every observable side effect of
// that contract, plus the rollback semantics on a mid-transaction
// failure (which is the whole point of using one Drift transaction).
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/row_digest.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

/// Minimal valid patient row used as the "local" pre-conflict version.
PatientsCompanion _seedPatient(
  String id, {
  int lamport = 1,
  String firstName = 'Local',
}) =>
    PatientsCompanion.insert(
      patientId: id,
      firstName: firstName,
      lastName: 'L-$id',
      dateOfBirth: DateTime.utc(1990, 1, 1),
      gender: 'F',
      registrationDate: DateTime.utc(2026, 1, 1),
      lastModifiedAt: DateTime.utc(2026, 1, 1),
      lamportTimestamp: lamport,
      originDeviceId: 'phone-A',
      lastModifiedDeviceId: 'phone-A',
    );

MedicalRecordsCompanion _seedRecord(
  String id, {
  required String patientId,
  int lamport = 1,
  String recordData = 'local',
}) =>
    MedicalRecordsCompanion.insert(
      recordId: id,
      patientId: patientId,
      recordType: 'note',
      recordDate: DateTime.utc(2026, 1, 1),
      recordData: recordData,
      recordedBy: 'staff-A',
      recordedByRole: 'doctor',
      status: 'active',
      lastModifiedAt: DateTime.utc(2026, 1, 1),
      lamportTimestamp: lamport,
      originDeviceId: 'phone-A',
      lastModifiedDeviceId: 'phone-A',
    );

Future<void> _seedDevice(AppDatabase db, String deviceId) async {
  await db.deviceMetadataDao.upsert(
    DeviceMetadataTableCompanion.insert(
      deviceId: deviceId,
      deviceName: 'A',
      deviceType: 'phone',
      firstSeenAt: DateTime.utc(2026, 5, 14),
    ),
  );
}

/// Insert a branch with a known `rowHash` and `lamport` so the test
/// can compute the expected sentinel afterwards.
Future<void> _seedBranch(
  AppDatabase db, {
  required String id,
  required String table,
  required String rowId,
  required int lamport,
  required String parentRowHash,
  required String rowHash,
}) async {
  await db.conflictBranchesDao.insertBranch(
    id: id,
    rowId: rowId,
    tableName: table,
    lamport: lamport,
    parentLamport: 1,
    parentRowHash: parentRowHash,
    rowHash: rowHash,
    lastModifiedDeviceId: 'phone-B',
    lastModifiedAt: DateTime.utc(2026, 5, 14),
    isDeleted: false,
    payloadJson: '{}',
    observedAt: DateTime.utc(2026, 5, 14),
  );
  // Mirror what ConflictQueueService.addBranch does — set the
  // denormalised flag so the row state matches a real conflict.
  if (table == 'patients') {
    await db.patientsDao.setConflictPending(rowId, true);
  } else if (table == 'medical_records') {
    await db.medicalRecordsDao.setConflictPending(rowId, true);
  }
}

void main() {
  late AppDatabase db;
  late LamportClockService clock;
  late ConflictResolutionService svc;
  const localDevice = 'phone-A';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await _seedDevice(db, localDevice);
    clock = LamportClockService(db.deviceMetadataDao, localDevice);
    await clock.init();
    final queue = ConflictQueueService(
      branchesDao: db.conflictBranchesDao,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
    );
    svc = ConflictResolutionService(
      db: db,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      branchesDao: db.conflictBranchesDao,
      conflictQueue: queue,
      clock: clock,
      localDeviceId: localDevice,
      wallClock: () => DateTime.utc(2026, 5, 20, 12),
    );
  });

  tearDown(() async => db.close());

  // ── Patient resolution ──────────────────────────────────────────────────

  test(
      'resolvePatient with one branch: writes merged content, sentinel '
      'parent_row_hash, new lamport; clears branches and conflict_pending',
      () async {
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    final branchHash = 'bb' * 16;
    await _seedBranch(
      db,
      id: 'b1',
      table: 'patients',
      rowId: 'P1',
      lamport: 2,
      parentRowHash: localHash,
      rowHash: branchHash,
    );

    final merged =
        (await db.patientsDao.findById('P1'))!.copyWith(firstName: 'Merged');
    await svc.resolvePatient('P1', merged);

    final row = await db.patientsDao.findById('P1');
    expect(row!.firstName, 'Merged');
    expect(row.conflictPending, isFalse);
    expect(row.lastModifiedDeviceId, localDevice);
    // Drift round-trips DateTime through Unix seconds (UTC) and reads
    // back without the `isUtc` flag, so compare on instant rather than
    // exact `isUtc` equality.
    expect(
      row.lastModifiedAt.toUtc(),
      DateTime.utc(2026, 5, 20, 12),
    );
    // sentinel is the sorted concat of (localHash, branchHash).
    expect(row.parentRowHash, sentinelHash([localHash, branchHash]));
    // parent_lamport = max(localLamport=1, branchLamport=2) = 2.
    expect(row.parentLamport, 2);
    // New lamport must be strictly greater than every parent.
    expect(row.lamportTimestamp, greaterThan(2));
    expect(
      await db.conflictBranchesDao.branchesFor('patients', 'P1'),
      isEmpty,
    );
  });

  // ── Clock crash-durability (protocol evaluation) ──
  // A merge commit advances the Lamport clock (update → newLamport stamped on
  // the merged row) but, pre-fix, never persisted it. A later sync send emits
  // _clock.current; a crash before the post-send persist would then let the
  // durable clock regress and a subsequent local write reuse a Lamport already
  // emitted. Resolution must persist the advanced clock itself.

  test('resolvePatient persists the advanced device clock', () async {
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(db,
        id: 'b1',
        table: 'patients',
        rowId: 'P1',
        lamport: 5,
        parentRowHash: localHash,
        rowHash: 'bb' * 16);
    expect((await db.deviceMetadataDao.getDevice())!.lamportClock, 0);

    await svc.resolvePatient('P1', (await db.patientsDao.findById('P1'))!);

    final row = (await db.patientsDao.findById('P1'))!;
    final stored = (await db.deviceMetadataDao.getDevice())!.lamportClock;
    expect(stored, greaterThanOrEqualTo(row.lamportTimestamp),
        reason:
            'merge advanced the clock; it must be durable, not in-memory only');
  });

  test('resolveMedicalRecord persists the advanced device clock', () async {
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    await db.medicalRecordsDao
        .upsert(_seedRecord('R1', patientId: 'P1', lamport: 1));
    final localHash = (await db.medicalRecordsDao.currentContentHash('R1'))!;
    await _seedBranch(db,
        id: 'b1',
        table: 'medical_records',
        rowId: 'R1',
        lamport: 7,
        parentRowHash: localHash,
        rowHash: 'cc' * 16);

    await svc.resolveMedicalRecord(
        'R1', (await db.medicalRecordsDao.findById('R1'))!);

    final row = (await db.medicalRecordsDao.findById('R1'))!;
    final stored = (await db.deviceMetadataDao.getDevice())!.lamportClock;
    expect(stored, greaterThanOrEqualTo(row.lamportTimestamp),
        reason: 'merge advanced the clock; it must be durable');
  });

  test(
      'resolvePatient with multiple branches: sentinel covers every '
      'branch and the local row', () async {
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    final branchHashB = 'bb' * 16;
    final branchHashC = 'cc' * 16;
    await _seedBranch(
      db,
      id: 'b1',
      table: 'patients',
      rowId: 'P1',
      lamport: 2,
      parentRowHash: localHash,
      rowHash: branchHashB,
    );
    await _seedBranch(
      db,
      id: 'b2',
      table: 'patients',
      rowId: 'P1',
      lamport: 4,
      parentRowHash: localHash,
      rowHash: branchHashC,
    );

    final merged = (await db.patientsDao.findById('P1'))!;
    await svc.resolvePatient('P1', merged);

    final row = (await db.patientsDao.findById('P1'))!;
    expect(
      row.parentRowHash,
      sentinelHash([localHash, branchHashB, branchHashC]),
    );
    expect(row.parentLamport, 4);
    expect(row.lamportTimestamp, greaterThan(4));
    expect(row.conflictPending, isFalse);
    expect(
      await db.conflictBranchesDao.branchesFor('patients', 'P1'),
      isEmpty,
    );
  });

  test('resolution lamport > max(branches.lamport, local.lamport)', () async {
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 7));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(
      db,
      id: 'b1',
      table: 'patients',
      rowId: 'P1',
      lamport: 9,
      parentRowHash: localHash,
      rowHash: 'aa' * 16,
    );
    await _seedBranch(
      db,
      id: 'b2',
      table: 'patients',
      rowId: 'P1',
      lamport: 5,
      parentRowHash: localHash,
      rowHash: 'bb' * 16,
    );

    final merged = (await db.patientsDao.findById('P1'))!;
    await svc.resolvePatient('P1', merged);

    final row = (await db.patientsDao.findById('P1'))!;
    // max(7, 9, 5) = 9, so the new lamport must be > 9.
    expect(row.parentLamport, 9);
    expect(row.lamportTimestamp, greaterThan(9));
  });

  test('resolvePatient bumps the LamportClockService past every parent',
      () async {
    // Clock currently at 0 from init() on an empty device row.
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(
      db,
      id: 'b1',
      table: 'patients',
      rowId: 'P1',
      lamport: 11,
      parentRowHash: localHash,
      rowHash: 'aa' * 16,
    );
    expect(clock.current, 0);

    final merged = (await db.patientsDao.findById('P1'))!;
    await svc.resolvePatient('P1', merged);

    // After resolution the clock must reflect the same lamport
    // stamped on the row — so subsequent edits keep monotonicity.
    final row = (await db.patientsDao.findById('P1'))!;
    expect(clock.current, row.lamportTimestamp);
    expect(clock.current, greaterThan(11));
  });

  test('resolvePatient throws StateError when no branches are present',
      () async {
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    final merged = (await db.patientsDao.findById('P1'))!;
    expect(
      () => svc.resolvePatient('P1', merged),
      throwsA(isA<StateError>()),
    );
    // The row must remain untouched.
    final row = (await db.patientsDao.findById('P1'))!;
    expect(row.lamportTimestamp, 1);
    expect(row.conflictPending, isFalse);
  });

  // ── Medical record resolution ───────────────────────────────────────────

  test('resolveMedicalRecord with one branch: mirrors patient path', () async {
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    await db.medicalRecordsDao.upsert(
      _seedRecord('R1', patientId: 'P1', lamport: 1, recordData: 'local'),
    );
    final localHash = (await db.medicalRecordsDao.currentContentHash('R1'))!;
    final branchHash = 'dd' * 16;
    await _seedBranch(
      db,
      id: 'b1',
      table: 'medical_records',
      rowId: 'R1',
      lamport: 3,
      parentRowHash: localHash,
      rowHash: branchHash,
    );

    final merged = (await db.medicalRecordsDao.findById('R1'))!
        .copyWith(recordData: 'merged');
    await svc.resolveMedicalRecord('R1', merged);

    final row = (await db.medicalRecordsDao.findById('R1'))!;
    expect(row.recordData, 'merged');
    expect(row.conflictPending, isFalse);
    expect(row.parentRowHash, sentinelHash([localHash, branchHash]));
    expect(row.parentLamport, 3);
    expect(row.lamportTimestamp, greaterThan(3));
    expect(row.lastModifiedDeviceId, localDevice);
    expect(
      await db.conflictBranchesDao.branchesFor('medical_records', 'R1'),
      isEmpty,
    );
  });

  test('argument-mismatch patientId throws ArgumentError', () async {
    // The vital_signs table is a G-Set and never conflicts,
    // so the service deliberately exposes no method for it — caller
    // bugs surface as a misuse of the patient API. Verify that
    // mismatched ids are caught (the closest the service comes to a
    // "wrong table" rejection without offering a wrong-table entry
    // point).
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    final merged = (await db.patientsDao.findById('P1'))!;
    expect(
      () => svc.resolvePatient('P-OTHER', merged),
      throwsA(isA<ArgumentError>()),
    );
  });

  // ── Transactional atomicity ─────────────────────────────────────────────

  test(
      'atomicity: a failure after upsert rolls back the merged write '
      'so post-failure state == pre-failure state', () async {
    // We force the failure by injecting a branches DAO that throws on
    // `deleteBranches` — that call lives inside the same transaction
    // as the upsert, so Drift should roll the upsert back.
    await db.patientsDao.upsert(_seedPatient('P1', lamport: 1));
    final preHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(
      db,
      id: 'b1',
      table: 'patients',
      rowId: 'P1',
      lamport: 2,
      parentRowHash: preHash,
      rowHash: 'bb' * 16,
    );
    final preState = (await db.patientsDao.findById('P1'))!;
    final preBranches =
        await db.conflictBranchesDao.branchesFor('patients', 'P1');
    expect(preBranches, hasLength(1));

    final failingBranches = _FailingBranchesDao(db.conflictBranchesDao);
    final queue = ConflictQueueService(
      branchesDao: db.conflictBranchesDao,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
    );
    final brokenSvc = ConflictResolutionService(
      db: db,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      branchesDao: failingBranches,
      conflictQueue: queue,
      clock: clock,
      localDeviceId: localDevice,
    );

    final merged = preState.copyWith(firstName: 'ShouldNotPersist');
    await expectLater(
      brokenSvc.resolvePatient('P1', merged),
      throwsA(isA<StateError>()),
    );

    // Row must be byte-identical to its pre-failure state.
    final post = (await db.patientsDao.findById('P1'))!;
    expect(post.firstName, preState.firstName);
    expect(post.lamportTimestamp, preState.lamportTimestamp);
    expect(post.parentRowHash, preState.parentRowHash);
    expect(post.conflictPending, preState.conflictPending);
    expect(post.rowLeafHash, preState.rowLeafHash);

    // Branches must still be present.
    final postBranches =
        await db.conflictBranchesDao.branchesFor('patients', 'P1');
    expect(postBranches.length, preBranches.length);
    expect(postBranches.first.id, preBranches.first.id);
  });
}

/// Test-only wrapper that forwards every method to the real DAO except
/// [deleteBranches], which throws. Used to verify Drift rolls back the
/// merged-row upsert when a later step in the resolution transaction
/// fails.
class _FailingBranchesDao implements ConflictBranchesDao {
  _FailingBranchesDao(this._real);
  final ConflictBranchesDao _real;

  @override
  Future<void> deleteBranches(String tableName, String rowId) {
    throw StateError('injected failure: deleteBranches');
  }

  @override
  Future<List<ConflictBranch>> branchesFor(String tableName, String rowId) =>
      _real.branchesFor(tableName, rowId);

  // The service only calls `branchesFor` and `deleteBranches` on the
  // injected DAO; everything else can throw (we'd notice in a test
  // failure with a clear message) so we delegate via noSuchMethod
  // rather than hand-rolling unused stubs.
  @override
  dynamic noSuchMethod(Invocation invocation) => throw UnsupportedError(
        '_FailingBranchesDao saw unexpected call: ${invocation.memberName}',
      );
}
