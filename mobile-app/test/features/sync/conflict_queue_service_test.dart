import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';

/// Returns a `PatientsCompanion.insert` for a minimal valid patient row.
PatientsCompanion _seedPatient(String id) => PatientsCompanion.insert(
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
    );

MedicalRecordsCompanion _seedRecord(String id, String patientId) =>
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
    );

BranchPayload _payload({
  required String table,
  required String rowId,
  int lamport = 5,
  String rowHash = 'bb',
}) =>
    BranchPayload(
      rowId: rowId,
      tableName: table,
      lamport: lamport,
      parentLamport: 3,
      parentRowHash: 'aa' * 16,
      rowHash: rowHash * 16,
      lastModifiedDeviceId: 'phone-B',
      lastModifiedAt: DateTime(2026, 5, 14),
      isDeleted: false,
      payloadJson: '{"first_name":"Ada"}',
    );

void main() {
  late AppDatabase db;
  late int idCounter;
  late DateTime fakeNow;
  late ConflictQueueService svc;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    idCounter = 0;
    fakeNow = DateTime(2026, 5, 14, 12, 0, 0);
    svc = ConflictQueueService(
      branchesDao: db.conflictBranchesDao,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      idGenerator: () => 'branch-${++idCounter}',
      clock: () => fakeNow,
    );
    await db.patientsDao.upsert(_seedPatient('P1'));
    await db.medicalRecordsDao.upsert(_seedRecord('R1', 'P1'));
  });

  tearDown(() async => db.close());

  test(
    'addBranch inserts a branch row AND flips conflict_pending on the patient',
    () async {
      await svc.addBranch(
        'patients',
        'P1',
        _payload(table: 'patients', rowId: 'P1'),
      );

      final branches = await svc.branchesFor('patients', 'P1');
      expect(branches.length, 1);
      expect(branches.first.id, 'branch-1');
      expect(branches.first.rowHash, 'bb' * 16);
      expect(branches.first.observedAt, fakeNow);

      final patient = await db.patientsDao.findById('P1');
      expect(patient!.conflictPending, isTrue);
    },
  );

  // Manifest-retry safety: a retried sync round
  // re-pulls the same divergent row, so addBranch can be called repeatedly
  // with an identical branch. It must not accumulate duplicates.
  test('addBranch is idempotent for an identical branch (no duplicates)',
      () async {
    final p = _payload(table: 'patients', rowId: 'P1');
    await svc.addBranch('patients', 'P1', p);
    await svc.addBranch('patients', 'P1', p);
    final branches = await svc.branchesFor('patients', 'P1');
    expect(branches.length, 1);
  });

  test('addBranch still records a genuinely different branch for the same row',
      () async {
    await svc.addBranch('patients', 'P1',
        _payload(table: 'patients', rowId: 'P1', lamport: 5, rowHash: 'bb'));
    await svc.addBranch('patients', 'P1',
        _payload(table: 'patients', rowId: 'P1', lamport: 6, rowHash: 'cc'));
    final branches = await svc.branchesFor('patients', 'P1');
    expect(branches.length, 2);
  });

  test('addBranch dispatches to medical_records DAO for record conflicts',
      () async {
    await svc.addBranch(
      'medical_records',
      'R1',
      _payload(table: 'medical_records', rowId: 'R1'),
    );

    final record = await db.medicalRecordsDao.findById('R1');
    expect(record!.conflictPending, isTrue);
  });

  test('addBranch on vital_signs throws StateError', () async {
    expect(
      () => svc.addBranch(
        'vital_signs',
        'V1',
        _payload(table: 'vital_signs', rowId: 'V1'),
      ),
      throwsA(isA<StateError>()),
    );
  });

  test(
    'clearBranches removes all branches AND clears conflict_pending',
    () async {
      await svc.addBranch(
        'patients',
        'P1',
        _payload(table: 'patients', rowId: 'P1', lamport: 5, rowHash: 'bb'),
      );
      await svc.addBranch(
        'patients',
        'P1',
        _payload(table: 'patients', rowId: 'P1', lamport: 6, rowHash: 'cc'),
      );

      expect((await db.patientsDao.findById('P1'))!.conflictPending, isTrue);

      await svc.clearBranches('patients', 'P1');

      expect(await svc.branchesFor('patients', 'P1'), isEmpty);
      expect((await db.patientsDao.findById('P1'))!.conflictPending, isFalse);
    },
  );

  test('clearBranches with no branches present is a no-op', () async {
    // Patient pre-seeded with conflict_pending = false. clearBranches
    // should not error out; final state should remain false / empty.
    await svc.clearBranches('patients', 'P1');
    expect(await svc.branchesFor('patients', 'P1'), isEmpty);
    expect((await db.patientsDao.findById('P1'))!.conflictPending, isFalse);
  });

  test('branchesFor returns inserted branches ordered by lamport', () async {
    await svc.addBranch(
      'patients',
      'P1',
      _payload(table: 'patients', rowId: 'P1', lamport: 7, rowHash: 'ee'),
    );
    await svc.addBranch(
      'patients',
      'P1',
      _payload(table: 'patients', rowId: 'P1', lamport: 5, rowHash: 'dd'),
    );

    final branches = await svc.branchesFor('patients', 'P1');
    expect(branches.map((b) => b.lamport).toList(), [5, 7]);
  });

  test('totalCount reflects underlying DAO count', () async {
    expect(await svc.totalCount(), 0);
    await svc.addBranch(
      'patients',
      'P1',
      _payload(table: 'patients', rowId: 'P1'),
    );
    expect(await svc.totalCount(), 1);
  });

  test('totalCountStream emits on add and clear', () async {
    final emitted = <int>[];
    final sub = svc.totalCountStream().listen(emitted.add);
    // Initial emission.
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await svc.addBranch(
      'patients',
      'P1',
      _payload(table: 'patients', rowId: 'P1'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await svc.clearBranches('patients', 'P1');
    await Future<void>.delayed(const Duration(milliseconds: 10));
    await sub.cancel();
    expect(emitted, containsAllInOrder(<int>[0, 1, 0]));
  });

  test('listSummaries / listSummariesStream passthrough', () async {
    await svc.addBranch(
      'patients',
      'P1',
      _payload(table: 'patients', rowId: 'P1'),
    );
    final summaries = await svc.listSummaries();
    expect(summaries.length, 1);
    expect(summaries.first.rowId, 'P1');

    final filtered = await svc.listSummaries(table: 'medical_records');
    expect(filtered, isEmpty);

    final stream = svc.listSummariesStream().take(1);
    final first = await stream.first;
    expect(first.length, 1);
  });

  test('observedAt and id come from injected clock and generator', () async {
    fakeNow = DateTime(2030, 1, 2, 3, 4, 5);
    await svc.addBranch(
      'patients',
      'P1',
      _payload(table: 'patients', rowId: 'P1'),
    );
    final branch = (await svc.branchesFor('patients', 'P1')).single;
    expect(branch.id, 'branch-1');
    expect(branch.observedAt, DateTime(2030, 1, 2, 3, 4, 5));
  });
}
