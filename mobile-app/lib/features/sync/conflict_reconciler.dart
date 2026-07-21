import 'package:flutter/foundation.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/data/database/daos/medical_records_dao.dart';
import 'package:hms_offline/data/database/daos/patients_dao.dart';

/// Periodic safety-net reconciler for the denormalised
/// `conflict_pending` flag.
///
/// `conflict_pending` is a cached boolean on each
/// `patients` / `medical_records` row that mirrors "does this row have
/// at least one `conflict_branches` entry?". The cache is maintained
/// inline by [`ConflictQueueService.addBranch`] /
/// [`ConflictQueueService.clearBranches`] inside a transaction, so it
/// should never drift. This reconciler exists as a belt-and-braces
/// defence: if any future write path forgets the flag (or a partially
/// rolled-back transaction leaves stale state on disk), running this
/// brings the cache back in line with the authoritative branch table.
///
/// Scope:
/// - Only `patients` and `medical_records` carry `conflict_pending`.
/// - `vital_signs` is a G-Set and cannot conflict by
///   construction, so it has no flag to reconcile.
///
/// Cadence: invoked by [`AutoSyncScheduler`] every Nth periodic tick
/// (see `AppConstants.reconcileEveryNRounds`). Fire-and-forget from
/// the scheduler's point of view — errors are logged but do not stop
/// the next tick.
class ConflictReconciler {
  ConflictReconciler({
    required AppDatabase db,
    required PatientsDao patientsDao,
    required MedicalRecordsDao medicalRecordsDao,
    required ConflictBranchesDao branchesDao,
  })  : _db = db,
        _patientsDao = patientsDao,
        _medicalRecordsDao = medicalRecordsDao,
        _branchesDao = branchesDao;

  final AppDatabase _db;
  final PatientsDao _patientsDao;
  final MedicalRecordsDao _medicalRecordsDao;
  final ConflictBranchesDao _branchesDao;

  /// Walk every row in `patients` + `medical_records` and ensure
  /// `conflict_pending` matches `EXISTS(conflict_branches WHERE
  /// table_name=… AND row_id=…)`. Only rows whose flag is wrong incur
  /// a write. Returns the total number of rows corrected.
  ///
  /// The whole scan + fix runs inside a single transaction so a
  /// concurrent writer that legitimately flips the flag (via
  /// `ConflictQueueService`) cannot race with the reconciler and have
  /// its update silently overwritten.
  Future<int> reconcileAll() async {
    return _db.transaction(() async {
      // Materialise the authoritative state once. `listAllSummaries`
      // already groups by `(table_name, row_id)`, so each pair appears
      // at most once — perfect for a set-membership check.
      final summaries = await _branchesDao.listAllSummaries();
      final pendingPatients = <String>{};
      final pendingRecords = <String>{};
      for (final s in summaries) {
        switch (s.tableName) {
          case 'patients':
            pendingPatients.add(s.rowId);
            break;
          case 'medical_records':
            pendingRecords.add(s.rowId);
            break;
          // Ignore any unexpected table — vital_signs cannot appear
          // here (the queue service rejects it), but defensively skip
          // anything else to keep the reconciler forward-compatible.
        }
      }

      var corrected = 0;
      corrected += await _reconcilePatients(pendingPatients);
      corrected += await _reconcileMedicalRecords(pendingRecords);
      return corrected;
    });
  }

  /// Scan patients and flip `conflict_pending` on any misaligned row.
  /// Reads `(patient_id, conflict_pending)` only — full rows aren't
  /// needed for the membership check, so the scan stays cheap even on
  /// large tables.
  Future<int> _reconcilePatients(Set<String> expectedPending) async {
    final rows = await (_db.selectOnly(_db.patients)
          ..addColumns([
            _db.patients.patientId,
            _db.patients.conflictPending,
          ]))
        .get();
    var fixed = 0;
    for (final r in rows) {
      final id = r.read(_db.patients.patientId);
      final flag = r.read(_db.patients.conflictPending);
      if (id == null || flag == null) continue;
      final expected = expectedPending.contains(id);
      if (flag != expected) {
        await _patientsDao.setConflictPending(id, expected);
        fixed++;
        debugPrint(
            '[RECONCILE] patients/$id: conflict_pending $flag → $expected');
      }
    }
    return fixed;
  }

  /// Same as [_reconcilePatients] for `medical_records`.
  Future<int> _reconcileMedicalRecords(Set<String> expectedPending) async {
    final rows = await (_db.selectOnly(_db.medicalRecords)
          ..addColumns([
            _db.medicalRecords.recordId,
            _db.medicalRecords.conflictPending,
          ]))
        .get();
    var fixed = 0;
    for (final r in rows) {
      final id = r.read(_db.medicalRecords.recordId);
      final flag = r.read(_db.medicalRecords.conflictPending);
      if (id == null || flag == null) continue;
      final expected = expectedPending.contains(id);
      if (flag != expected) {
        await _medicalRecordsDao.setConflictPending(id, expected);
        fixed++;
        debugPrint('[RECONCILE] medical_records/$id: '
            'conflict_pending $flag → $expected');
      }
    }
    return fixed;
  }
}
