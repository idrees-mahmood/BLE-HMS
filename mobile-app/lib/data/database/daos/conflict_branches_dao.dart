import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/conflict_branches_table.dart';

part 'conflict_branches_dao.g.dart';

/// Aggregate row used by the Phase B inbox screen and the top-bar
/// count icon. Pure-Dart so the inbox UI never has to import drift.
class ConflictBranchSummary {
  ConflictBranchSummary({
    required this.tableName,
    required this.rowId,
    required this.branchCount,
    required this.latestObservedAt,
  });

  final String tableName;
  final String rowId;
  final int branchCount;
  final DateTime latestObservedAt;
}

@DriftAccessor(tables: [ConflictBranches])
class ConflictBranchesDao extends DatabaseAccessor<AppDatabase>
    with _$ConflictBranchesDaoMixin {
  ConflictBranchesDao(super.db);

  /// Inserts a branch and returns the materialised row. We use
  /// `insertReturning` so the caller gets back exactly what was stored
  /// (including default-applied `is_deleted`); this matters for tests
  /// and for the sync engine, which logs the inserted record.
  Future<ConflictBranch> insertBranch({
    required String id,
    required String rowId,
    required String tableName,
    required int lamport,
    required int parentLamport,
    required String parentRowHash,
    required String rowHash,
    required String lastModifiedDeviceId,
    required DateTime lastModifiedAt,
    required bool isDeleted,
    required String payloadJson,
    required DateTime observedAt,
  }) {
    return into(conflictBranches).insertReturning(
      ConflictBranchesCompanion.insert(
        id: id,
        rowId: rowId,
        sourceTable: tableName,
        lamport: lamport,
        parentLamport: parentLamport,
        parentRowHash: parentRowHash,
        rowHash: rowHash,
        lastModifiedDeviceId: lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt,
        isDeleted: Value(isDeleted),
        payloadJson: payloadJson,
        observedAt: observedAt,
      ),
    );
  }

  /// All branches for one conflicted row, oldest-first. The modal
  /// renders them in this order so the user sees the chronological
  /// fork history.
  Future<List<ConflictBranch>> branchesFor(String tableName, String rowId) {
    return (select(conflictBranches)
          ..where(
            (t) => t.sourceTable.equals(tableName) & t.rowId.equals(rowId),
          )
          ..orderBy([(t) => OrderingTerm.asc(t.lamport)]))
        .get();
  }

  /// Bulk-delete every branch for a row — invoked on resolution once
  /// the user has picked the winning branch.
  Future<void> deleteBranches(String tableName, String rowId) async {
    await (delete(conflictBranches)
          ..where(
            (t) => t.sourceTable.equals(tableName) & t.rowId.equals(rowId),
          ))
        .go();
  }

  /// Single-branch delete. Rarely used directly, but useful when a
  /// branch becomes obsolete (e.g. the row was deleted by a peer).
  Future<void> deleteBranchById(String id) async {
    await (delete(conflictBranches)..where((t) => t.id.equals(id))).go();
  }

  /// Total branch count across the whole DB — feeds the top-bar icon.
  /// This is "branches", not "rows": a row with two branches counts
  /// twice. Callers that want a row-level count should aggregate
  /// [listAllSummaries] instead.
  Future<int> totalCount() async {
    final countExp = conflictBranches.id.count();
    final query = selectOnly(conflictBranches)..addColumns([countExp]);
    final row = await query.getSingle();
    return row.read(countExp) ?? 0;
  }

  /// Live variant of [totalCount] for the icon widget. We pipe through
  /// `.distinct()` so the icon only rebuilds when the count actually
  /// changes — Drift will fire on any write to the table, not just
  /// ones that move the count.
  Stream<int> totalCountStream() {
    final countExp = conflictBranches.id.count();
    final query = selectOnly(conflictBranches)..addColumns([countExp]);
    return query.map((row) => row.read(countExp) ?? 0).watchSingle().distinct();
  }

  /// Aggregate by `(table_name, row_id)` — one entry per conflicted
  /// row, with the count of branches and the most recent
  /// `observed_at` across them. Drives the inbox list.
  ///
  /// When [table] is supplied, the result is filtered to that source
  /// table (used by the inbox's table-filter tabs in Phase B).
  Future<List<ConflictBranchSummary>> listAllSummaries({String? table}) {
    final countExp = conflictBranches.id.count();
    final latestExp = conflictBranches.observedAt.max();
    final query = _summariesQuery(table, countExp, latestExp);
    return query.map((row) => _mapSummary(row, countExp, latestExp)).get();
  }

  /// Live variant of [listAllSummaries]. We don't `.distinct()` here
  /// because comparing two `List<ConflictBranchSummary>` for value
  /// equality would mean overriding `==`/`hashCode` on the summary
  /// class, and the inbox is happy to rebuild on every write — there
  /// are at most a handful of rows in flight at any time, so the cost
  /// is negligible. (If the inbox ever shows thousands of rows we
  /// should revisit this with a value-equality wrapper or a custom
  /// distinct.)
  Stream<List<ConflictBranchSummary>> listAllSummariesStream({String? table}) {
    final countExp = conflictBranches.id.count();
    final latestExp = conflictBranches.observedAt.max();
    final query = _summariesQuery(table, countExp, latestExp);
    return query.map((row) => _mapSummary(row, countExp, latestExp)).watch();
  }

  /// Shared query builder for [listAllSummaries] and its stream
  /// variant. Groups by `(table_name, row_id)`.
  ///
  /// The aggregate expressions are passed in (rather than created
  /// here) because Drift's [TypedResult.read] uses *identity* on the
  /// expression instance to look up the result column — building a
  /// fresh `id.count()` inside `_mapSummary` returns a different
  /// instance and `read` silently returns null. Threading the same
  /// instance through both the query and the mapper avoids that
  /// pitfall.
  JoinedSelectStatement<HasResultSet, dynamic> _summariesQuery(
    String? table,
    Expression<int> countExp,
    Expression<DateTime> latestExp,
  ) {
    final query = selectOnly(conflictBranches)
      ..addColumns([
        conflictBranches.sourceTable,
        conflictBranches.rowId,
        countExp,
        latestExp,
      ])
      ..groupBy([conflictBranches.sourceTable, conflictBranches.rowId])
      ..orderBy([OrderingTerm.desc(latestExp)]);
    if (table != null) {
      query.where(conflictBranches.sourceTable.equals(table));
    }
    return query;
  }

  ConflictBranchSummary _mapSummary(
    TypedResult row,
    Expression<int> countExp,
    Expression<DateTime> latestExp,
  ) {
    return ConflictBranchSummary(
      tableName: row.read(conflictBranches.sourceTable)!,
      rowId: row.read(conflictBranches.rowId)!,
      branchCount: row.read(countExp) ?? 0,
      latestObservedAt: row.read(latestExp)!,
    );
  }
}
