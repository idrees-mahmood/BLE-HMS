import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';

// NOTE: do NOT import `package:drift/drift.dart` here — it exports an
// `isNotNull` constant that shadows the `flutter_test` matcher of the
// same name, silently turning `expect(x, isNotNull)` into a column
// expression comparison and making the assertion pass for the wrong
// reason. If Drift types become necessary, import them explicitly with
// a `show` clause.

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });
  tearDown(() => db.close());

  /// Helper that builds a complete companion-equivalent insert via the
  /// DAO. Keeping the parameter list here means individual tests
  /// override only the bits they care about.
  Future<ConflictBranch> insert({
    required String id,
    String rowId = 'P1',
    String tableName = 'patients',
    int lamport = 5,
    int parentLamport = 3,
    String parentRowHash = 'aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa',
    String rowHash = 'bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb',
    String lastModifiedDeviceId = 'phone-B',
    DateTime? lastModifiedAt,
    bool isDeleted = false,
    String payloadJson = '{"first_name":"Ada"}',
    DateTime? observedAt,
  }) {
    return db.conflictBranchesDao.insertBranch(
      id: id,
      rowId: rowId,
      tableName: tableName,
      lamport: lamport,
      parentLamport: parentLamport,
      parentRowHash: parentRowHash,
      rowHash: rowHash,
      lastModifiedDeviceId: lastModifiedDeviceId,
      lastModifiedAt: lastModifiedAt ?? DateTime.utc(2026, 5, 14, 10),
      isDeleted: isDeleted,
      payloadJson: payloadJson,
      observedAt: observedAt ?? DateTime.utc(2026, 5, 14, 10),
    );
  }

  test('insertBranch returns the inserted row', () async {
    final got = await insert(id: 'b1');
    expect(got, isNotNull);
    expect(got.id, 'b1');
    expect(got.rowId, 'P1');
    expect(got.sourceTable, 'patients');
    expect(got.lamport, 5);
    expect(got.parentLamport, 3);
    expect(got.parentRowHash.length, 32);
    expect(got.rowHash.length, 32);
    expect(got.isDeleted, isFalse);
    expect(got.payloadJson, '{"first_name":"Ada"}');
  });

  test('branchesFor returns only branches for the given (table, rowId)',
      () async {
    await insert(id: 'b1', rowId: 'P1', tableName: 'patients');
    await insert(id: 'b2', rowId: 'P1', tableName: 'patients', lamport: 6);
    await insert(id: 'b3', rowId: 'P2', tableName: 'patients');
    await insert(id: 'b4', rowId: 'P1', tableName: 'medical_records');

    final p1 = await db.conflictBranchesDao.branchesFor('patients', 'P1');
    expect(p1.map((b) => b.id), unorderedEquals(['b1', 'b2']));

    final p2 = await db.conflictBranchesDao.branchesFor('patients', 'P2');
    expect(p2.map((b) => b.id), ['b3']);

    final mr =
        await db.conflictBranchesDao.branchesFor('medical_records', 'P1');
    expect(mr.map((b) => b.id), ['b4']);
  });

  test('branchesFor orders by lamport ascending', () async {
    await insert(id: 'b1', rowId: 'P1', lamport: 9);
    await insert(id: 'b2', rowId: 'P1', lamport: 3);
    await insert(id: 'b3', rowId: 'P1', lamport: 6);

    final branches =
        await db.conflictBranchesDao.branchesFor('patients', 'P1');
    expect(branches.map((b) => b.lamport), [3, 6, 9]);
  });

  test('deleteBranches removes only the matching (table, rowId)', () async {
    await insert(id: 'b1', rowId: 'P1', tableName: 'patients');
    await insert(id: 'b2', rowId: 'P1', tableName: 'patients', lamport: 6);
    await insert(id: 'b3', rowId: 'P2', tableName: 'patients');
    await insert(id: 'b4', rowId: 'P1', tableName: 'medical_records');

    await db.conflictBranchesDao.deleteBranches('patients', 'P1');

    expect(await db.conflictBranchesDao.branchesFor('patients', 'P1'),
        isEmpty);
    expect(
        (await db.conflictBranchesDao.branchesFor('patients', 'P2')).length,
        1);
    expect(
        (await db.conflictBranchesDao.branchesFor('medical_records', 'P1'))
            .length,
        1);
  });

  test('deleteBranchById removes a single branch', () async {
    await insert(id: 'b1', rowId: 'P1');
    await insert(id: 'b2', rowId: 'P1', lamport: 6);

    await db.conflictBranchesDao.deleteBranchById('b1');

    final rest = await db.conflictBranchesDao.branchesFor('patients', 'P1');
    expect(rest.map((b) => b.id), ['b2']);
  });

  test('totalCount returns the number of branches', () async {
    expect(await db.conflictBranchesDao.totalCount(), 0);
    await insert(id: 'b1', rowId: 'P1');
    await insert(id: 'b2', rowId: 'P1', lamport: 6);
    await insert(id: 'b3', rowId: 'P2');
    expect(await db.conflictBranchesDao.totalCount(), 3);
  });

  test('totalCountStream emits live updates on insert and delete', () async {
    final emissions = <int>[];
    final sub = db.conflictBranchesDao.totalCountStream().listen(emissions.add);

    // Drift batches stream emissions on its update channel; allow
    // each write a tick to propagate before continuing so we observe
    // the intermediate counts rather than only the final one.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await insert(id: 'b1', rowId: 'P1');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await insert(id: 'b2', rowId: 'P1', lamport: 6);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await db.conflictBranchesDao.deleteBranches('patients', 'P1');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await sub.cancel();
    expect(emissions, containsAllInOrder([0, 1, 2, 0]));
  });

  test('listAllSummaries aggregates branches by (table, rowId)', () async {
    await insert(
      id: 'b1',
      rowId: 'P1',
      tableName: 'patients',
      observedAt: DateTime.utc(2026, 5, 14, 9),
    );
    await insert(
      id: 'b2',
      rowId: 'P1',
      tableName: 'patients',
      lamport: 6,
      observedAt: DateTime.utc(2026, 5, 14, 11),
    );
    await insert(
      id: 'b3',
      rowId: 'P2',
      tableName: 'patients',
      observedAt: DateTime.utc(2026, 5, 14, 10),
    );
    await insert(
      id: 'b4',
      rowId: 'P1',
      tableName: 'medical_records',
      observedAt: DateTime.utc(2026, 5, 14, 12),
    );

    final all = await db.conflictBranchesDao.listAllSummaries();
    expect(all.length, 3);
    final byKey = {for (final s in all) '${s.tableName}/${s.rowId}': s};
    expect(byKey['patients/P1']!.branchCount, 2);
    // Compare via Unix timestamp: SQLite stores naive seconds-since-
    // epoch and Drift hands them back as local-time DateTime
    // instances, so a direct equality check against a UTC literal
    // fails depending on the host's TZ. The instant on the wire is
    // identical, which is what we care about.
    expect(
      byKey['patients/P1']!.latestObservedAt.millisecondsSinceEpoch,
      DateTime.utc(2026, 5, 14, 11).millisecondsSinceEpoch,
    );
    expect(byKey['patients/P2']!.branchCount, 1);
    expect(byKey['medical_records/P1']!.branchCount, 1);
  });

  test('listAllSummaries filters by table when provided', () async {
    await insert(id: 'b1', rowId: 'P1', tableName: 'patients');
    await insert(id: 'b2', rowId: 'R1', tableName: 'medical_records');

    final patientsOnly =
        await db.conflictBranchesDao.listAllSummaries(table: 'patients');
    expect(patientsOnly.length, 1);
    expect(patientsOnly.first.tableName, 'patients');
    expect(patientsOnly.first.rowId, 'P1');
  });

  test('listAllSummariesStream emits on insert and on resolution', () async {
    final emissions = <List<ConflictBranchSummary>>[];
    final sub = db.conflictBranchesDao
        .listAllSummariesStream()
        .listen(emissions.add);

    // Drift batches stream emissions on its update channel; allow
    // each write a tick to propagate before continuing so we observe
    // the intermediate aggregates rather than only the final one.
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await insert(id: 'b1', rowId: 'P1');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await insert(id: 'b2', rowId: 'P1', lamport: 6);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await db.conflictBranchesDao.deleteBranches('patients', 'P1');
    await Future<void>.delayed(const Duration(milliseconds: 20));

    await sub.cancel();
    expect(emissions, isNotEmpty);
    // The final emission must be empty: the bulk delete is the last
    // write and the stream must reflect it. This is the load-bearing
    // invariant for the inbox icon — if it kept showing "1" after
    // resolution, the user would think conflicts persist.
    expect(emissions.last, isEmpty);
    // At least one earlier emission must have shown a non-zero
    // branchCount for P1 (insert path). We accept either the
    // single-branch or two-branch state depending on batching.
    final sawMerged = emissions.any((batch) =>
        batch.any((s) => s.rowId == 'P1' && s.branchCount >= 1));
    expect(sawMerged, isTrue);
  });
}
