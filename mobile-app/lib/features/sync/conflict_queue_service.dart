import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/data/database/daos/medical_records_dao.dart';
import 'package:hms_offline/data/database/daos/patients_dao.dart';

/// Source-table names accepted by [ConflictQueueService.addBranch].
/// Wire-stable identifiers — keep in sync with `DigestTable` in
/// `sync_engine.dart` and with the schema column `conflict_branches.table_name`.
class _ConflictTable {
  static const patients = 'patients';
  static const medicalRecords = 'medical_records';
  static const vitalSigns = 'vital_signs';
}

/// Type alias for the wall-clock injected into [ConflictQueueService].
/// Used to stamp `observed_at` on every branch insert.
typedef ConflictClock = DateTime Function();

/// Type alias for the UUID generator injected into [ConflictQueueService].
/// Used to mint primary-key `id` values for new branch rows.
typedef ConflictIdGenerator = String Function();

/// Pure-Dart payload for an incoming branch.
///
/// Carries everything required to build a `ConflictBranchesCompanion`
/// minus `id` and `observedAt`, which [ConflictQueueService] generates
/// itself via the injected [ConflictIdGenerator] and [ConflictClock].
/// Separating the data class from the Drift companion keeps the public
/// API of the service free of `package:drift` types — callers in the
/// sync layer and (in Phase B) the UI layer don't need to import drift
/// to schedule a branch.
class BranchPayload {
  BranchPayload({
    required this.rowId,
    required this.tableName,
    required this.lamport,
    required this.parentLamport,
    required this.parentRowHash,
    required this.rowHash,
    required this.lastModifiedDeviceId,
    required this.lastModifiedAt,
    required this.isDeleted,
    required this.payloadJson,
  });

  final String rowId;
  final String tableName;
  final int lamport;
  final int parentLamport;
  final String parentRowHash;
  final String rowHash;
  final String lastModifiedDeviceId;
  final DateTime lastModifiedAt;
  final bool isDeleted;
  final String payloadJson;
}

/// Domain-facing facade over [ConflictBranchesDao].
///
/// Beyond plain DAO passthrough this service:
///
/// 1. Mints branch UUIDs and `observed_at` timestamps via injected
///    [ConflictIdGenerator] / [ConflictClock] for deterministic tests.
/// 2. Keeps the denormalised `conflict_pending` boolean on the source
///    row (`patients` or `medical_records`) in lock-step with branch
///    inserts and clears — both writes happen inside one database
///    transaction so the flag can never diverge from the branch table.
/// 3. Refuses to record branches against `vital_signs`: vitals are an
///    immutable G-Set and conflict by
///    construction cannot happen, so an attempt to add one is a
///    programmer error and surfaces as a [StateError].
///
/// `SyncEngine` parent-match handling and the Phase-B inbox/modal screens depend
/// on this type rather than the DAO directly.
class ConflictQueueService {
  ConflictQueueService({
    required ConflictBranchesDao branchesDao,
    required PatientsDao patientsDao,
    required MedicalRecordsDao medicalRecordsDao,
    ConflictIdGenerator? idGenerator,
    ConflictClock? clock,
  })  : _branchesDao = branchesDao,
        _patientsDao = patientsDao,
        _medicalRecordsDao = medicalRecordsDao,
        _idGenerator = idGenerator ?? UuidGenerator.generate,
        _clock = clock ?? DateTime.now;

  final ConflictBranchesDao _branchesDao;
  final PatientsDao _patientsDao;
  final MedicalRecordsDao _medicalRecordsDao;
  final ConflictIdGenerator _idGenerator;
  final ConflictClock _clock;

  /// Database handle for transactional grouping of cross-DAO writes.
  /// Reached via the branches DAO (which already holds the [AppDatabase])
  /// so callers don't have to pass it separately.
  AppDatabase get _db => _branchesDao.attachedDatabase;

  /// Record a new branch for `(tableName, rowId)` AND flip the
  /// source row's `conflict_pending` flag to true. Both writes run
  /// inside one transaction so observers never see the branch without
  /// the flag (or vice versa).
  ///
  /// Throws [StateError] if [tableName] is `vital_signs` — see the
  /// class doc.
  Future<void> addBranch(
    String tableName,
    String rowId,
    BranchPayload payload,
  ) async {
    if (tableName == _ConflictTable.vitalSigns) {
      throw StateError(
        'vital_signs is a G-Set and cannot have conflict branches '
        'because rows are immutable. Caller passed '
        'table=$tableName rowId=$rowId.',
      );
    }
    await _db.transaction(() async {
      // Dedup by branch identity. A retried manifest sync re-pulls the same
      // divergent row, so this can be called repeatedly with an identical
      // branch; without this guard each retry would queue a duplicate
      // (the branch table's PK is only the generated `id`).
      final existing =
          await _branchesDao.branchesFor(payload.tableName, payload.rowId);
      final duplicate = existing.any((b) =>
          b.lamport == payload.lamport &&
          b.rowHash == payload.rowHash &&
          b.lastModifiedDeviceId == payload.lastModifiedDeviceId &&
          b.parentRowHash == payload.parentRowHash &&
          b.isDeleted == payload.isDeleted);
      if (!duplicate) {
        await _branchesDao.insertBranch(
          id: _idGenerator(),
          rowId: payload.rowId,
          tableName: payload.tableName,
          lamport: payload.lamport,
          parentLamport: payload.parentLamport,
          parentRowHash: payload.parentRowHash,
          rowHash: payload.rowHash,
          lastModifiedDeviceId: payload.lastModifiedDeviceId,
          lastModifiedAt: payload.lastModifiedAt,
          isDeleted: payload.isDeleted,
          payloadJson: payload.payloadJson,
          observedAt: _clock(),
        );
      }
      await _setConflictPending(tableName, rowId, true);
    });
  }

  /// All branches recorded for one conflicted row, oldest-first.
  /// Passthrough to [ConflictBranchesDao.branchesFor].
  Future<List<ConflictBranch>> branchesFor(String tableName, String rowId) =>
      _branchesDao.branchesFor(tableName, rowId);

  /// Bulk-delete every branch for `(tableName, rowId)` AND clear the
  /// source row's `conflict_pending` flag. Both writes run inside one
  /// transaction. Idempotent: calling on a row with no branches is a
  /// no-op (the flag is set to false unconditionally, which matches
  /// the resting state).
  Future<void> clearBranches(String tableName, String rowId) async {
    await _db.transaction(() async {
      await _branchesDao.deleteBranches(tableName, rowId);
      await _setConflictPending(tableName, rowId, false);
    });
  }

  /// Total branch count across the DB — feeds the top-bar icon badge.
  /// Passthrough.
  Future<int> totalCount() => _branchesDao.totalCount();

  /// Live total count — feeds the top-bar icon widget. Passthrough.
  Stream<int> totalCountStream() => _branchesDao.totalCountStream();

  /// Per-row branch summaries for the inbox screen. Passthrough.
  Future<List<ConflictBranchSummary>> listSummaries({String? table}) =>
      _branchesDao.listAllSummaries(table: table);

  /// Live summaries — feeds the inbox screen. Passthrough.
  Stream<List<ConflictBranchSummary>> listSummariesStream({String? table}) =>
      _branchesDao.listAllSummariesStream(table: table);

  /// Dispatch the `conflict_pending` flag write to the correct DAO
  /// based on [tableName]. Vital signs are rejected upstream so this
  /// only needs to know about patients and medical records.
  Future<void> _setConflictPending(
    String tableName,
    String rowId,
    bool value,
  ) {
    switch (tableName) {
      case _ConflictTable.patients:
        return _patientsDao.setConflictPending(rowId, value);
      case _ConflictTable.medicalRecords:
        return _medicalRecordsDao.setConflictPending(rowId, value);
      default:
        throw StateError(
          'Unknown source table for conflict_pending: $tableName',
        );
    }
  }
}
