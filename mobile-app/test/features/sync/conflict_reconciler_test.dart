import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/conflict_reconciler.dart';

/// Builds the minimal patient companion accepted by `PatientsDao.upsert`.
/// `conflictPending` is intentionally a parameter so each test can seed
/// the "wrong" cache state directly.
PatientsCompanion _patient(String id, {required bool conflictPending}) =>
    PatientsCompanion.insert(
      patientId: id,
      firstName: 'F-$id',
      lastName: 'L-$id',
      dateOfBirth: DateTime(1990, 1, 1),
      gender: 'M',
      registrationDate: DateTime(2026, 1, 1),
      lastModifiedAt: DateTime(2026, 1, 1),
      lamportTimestamp: 1,
      originDeviceId: 'phone-A',
      lastModifiedDeviceId: 'phone-A',
      conflictPending: Value(conflictPending),
    );

MedicalRecordsCompanion _record(
  String id,
  String patientId, {
  required bool conflictPending,
}) =>
    MedicalRecordsCompanion.insert(
      recordId: id,
      patientId: patientId,
      recordType: 'note',
      recordDate: DateTime(2026, 1, 1),
      recordData: '{}',
      recordedBy: 'staff-A',
      recordedByRole: 'doctor',
      status: 'active',
      lastModifiedAt: DateTime(2026, 1, 1),
      lamportTimestamp: 1,
      originDeviceId: 'phone-A',
      lastModifiedDeviceId: 'phone-A',
      conflictPending: Value(conflictPending),
    );

/// Drops a single branch row through the DAO. Doesn't touch the
/// `conflict_pending` flag — the whole point of these tests is to
/// exercise the reconciler against deliberately misaligned state.
Future<void> _insertBranch(
  AppDatabase db, {
  required String id,
  required String rowId,
  required String tableName,
}) {
  return db.conflictBranchesDao.insertBranch(
    id: id,
    rowId: rowId,
    tableName: tableName,
    lamport: 2,
    parentLamport: 1,
    parentRowHash: 'aa' * 16,
    rowHash: 'bb' * 16,
    lastModifiedDeviceId: 'phone-B',
    lastModifiedAt: DateTime(2026, 5, 14),
    isDeleted: false,
    payloadJson: '{}',
    observedAt: DateTime(2026, 5, 14, 12),
  );
}

void main() {
  late AppDatabase db;
  late ConflictReconciler reconciler;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    reconciler = ConflictReconciler(
      db: db,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      branchesDao: db.conflictBranchesDao,
    );
  });

  tearDown(() async => db.close());

  test('flips a false-negative flag to true when branches exist', () async {
    // Patient has a branch in the queue but the cache still says
    // "no conflict". A write-path bug somewhere upstream would leave
    // the system in this exact state; the reconciler must repair it.
    await db.patientsDao.upsert(_patient('P1', conflictPending: false));
    await _insertBranch(db, id: 'b1', rowId: 'P1', tableName: 'patients');

    final fixed = await reconciler.reconcileAll();

    expect(fixed, 1);
    final p = await db.patientsDao.findById('P1');
    expect(p!.conflictPending, isTrue);
  });

  test('clears a false-positive flag when no branches exist', () async {
    // Mirror image of the previous test: the cache claims a conflict
    // but the queue is empty. The reconciler must clear the flag.
    await db.patientsDao.upsert(_patient('P1', conflictPending: true));
    await db.medicalRecordsDao.upsert(
      _record('R1', 'P1', conflictPending: true),
    );

    final fixed = await reconciler.reconcileAll();

    expect(fixed, 2);
    expect((await db.patientsDao.findById('P1'))!.conflictPending, isFalse);
    expect(
      (await db.medicalRecordsDao.findById('R1'))!.conflictPending,
      isFalse,
    );
  });

  test('leaves correctly-flagged rows alone and returns zero', () async {
    // Healthy state: every row's cache already matches the branch
    // table. The reconciler must report no work and (implicitly) not
    // touch any row.
    await db.patientsDao.upsert(_patient('P-clean', conflictPending: false));
    await db.patientsDao.upsert(_patient('P-conf', conflictPending: true));
    await _insertBranch(
      db,
      id: 'b1',
      rowId: 'P-conf',
      tableName: 'patients',
    );
    await db.medicalRecordsDao.upsert(
      _record('R-clean', 'P-clean', conflictPending: false),
    );
    await db.medicalRecordsDao.upsert(
      _record('R-conf', 'P-clean', conflictPending: true),
    );
    await _insertBranch(
      db,
      id: 'b2',
      rowId: 'R-conf',
      tableName: 'medical_records',
    );

    final fixed = await reconciler.reconcileAll();

    expect(fixed, 0);
    // And spot-check that nothing was flipped by accident.
    expect(
      (await db.patientsDao.findById('P-clean'))!.conflictPending,
      isFalse,
    );
    expect(
      (await db.patientsDao.findById('P-conf'))!.conflictPending,
      isTrue,
    );
  });

  test('returns the exact count of corrected rows across both tables',
      () async {
    // Mixed scenario: one patient false-positive, one patient
    // false-negative, one medical-record false-negative, one healthy
    // record. Expected corrections: 3.
    await db.patientsDao.upsert(_patient('P-fp', conflictPending: true));
    await db.patientsDao.upsert(_patient('P-fn', conflictPending: false));
    await _insertBranch(db, id: 'b1', rowId: 'P-fn', tableName: 'patients');
    await db.medicalRecordsDao.upsert(
      _record('R-fn', 'P-fp', conflictPending: false),
    );
    await _insertBranch(
      db,
      id: 'b2',
      rowId: 'R-fn',
      tableName: 'medical_records',
    );
    await db.medicalRecordsDao.upsert(
      _record('R-ok', 'P-fp', conflictPending: false),
    );

    final fixed = await reconciler.reconcileAll();

    expect(fixed, 3);
  });

  test('empty database returns zero and is a no-op', () async {
    final fixed = await reconciler.reconcileAll();
    expect(fixed, 0);
  });

  test('second consecutive run is idempotent (returns zero)', () async {
    // After the first pass repairs everything, the cache should be in
    // sync with the queue; the next pass should have nothing to do.
    await db.patientsDao.upsert(_patient('P1', conflictPending: false));
    await _insertBranch(db, id: 'b1', rowId: 'P1', tableName: 'patients');
    await db.medicalRecordsDao.upsert(
      _record('R1', 'P1', conflictPending: true),
    );

    final first = await reconciler.reconcileAll();
    expect(first, greaterThan(0));

    final second = await reconciler.reconcileAll();
    expect(second, 0);
  });
}
