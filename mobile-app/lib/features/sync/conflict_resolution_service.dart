import 'package:drift/drift.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/data/database/daos/medical_records_dao.dart';
import 'package:hms_offline/data/database/daos/patients_dao.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/row_digest.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

/// Type alias for the wall-clock injected into [ConflictResolutionService].
/// Used to stamp `last_modified_at` on the merge-commit row write.
typedef ResolutionClock = DateTime Function();

/// Writes a user-resolved merge commit transactionally.
///
/// Parent-mismatched inbound writes are parked in `conflict_branches`,
/// and the source row's `conflict_pending` flag is set. This service
/// closes the conflict after the user makes per-field selections.
///
/// The service is deliberately ignorant of how the merged row was
/// assembled. The resolution modal walks per-field selections, builds a
/// fully-formed [Patient] / [MedicalRecord], and hands it off here. We
/// then:
///
/// 1. Snapshot the local row's content hash (the "what the editor saw"
///    pointer that goes into the sentinel).
/// 2. Read every branch for the row.
/// 3. Compute the sentinel `parent_row_hash` over the sorted set
///    `[localContentHash, ...branches.map.rowHash]`.
/// 4. Pick `parent_lamport = max(localLamport, max(branches.lamport))`.
/// 5. Bump the Lamport clock past that max via
///    [LamportClockService.update] — gives the merge-commit a lamport
///    strictly greater than every parent's, in lock-step with the
///    rest of the app's clock so subsequent edits keep monotonicity.
/// 6. Persist: overwrite the main-table row with the merged content
///    plus the new sync metadata, delete every branch, clear the
///    `conflict_pending` flag.
/// 7. (Implicit) The next sync round picks up the bumped lamport via
///    the existing `getModifiedAfterLamport` path — peers will see the
///    sentinel `parent_row_hash` and close their own branch queues through
///    the receive-side parent-match flow.
///
/// All persistence in step 6 runs inside one Drift transaction so a
/// mid-write crash cannot leave a half-resolved state on disk.
class ConflictResolutionService {
  ConflictResolutionService({
    required AppDatabase db,
    required PatientsDao patientsDao,
    required MedicalRecordsDao medicalRecordsDao,
    required ConflictBranchesDao branchesDao,
    required ConflictQueueService conflictQueue,
    required LamportClockService clock,
    required String localDeviceId,
    ResolutionClock? wallClock,
    DebugEventEmitter? debugEmitter,
  })  : _db = db,
        _patientsDao = patientsDao,
        _medicalRecordsDao = medicalRecordsDao,
        _branchesDao = branchesDao,
        _conflictQueue = conflictQueue,
        _clock = clock,
        _localDeviceId = localDeviceId,
        _wallClock = wallClock ?? DateTime.now,
        _debugEmitter = debugEmitter;

  final AppDatabase _db;
  final PatientsDao _patientsDao;
  final MedicalRecordsDao _medicalRecordsDao;
  final ConflictBranchesDao _branchesDao;
  // ignore: unused_field
  final ConflictQueueService _conflictQueue;
  final LamportClockService _clock;
  final String _localDeviceId;
  final ResolutionClock _wallClock;

  /// Phase D test-harness hook: nullable so production builds (which
  /// don't wire one) and unit tests that don't care can keep operating
  /// untouched. When non-null we emit a `conflict_resolved_local`
  /// envelope after every successful merge-commit so the harness's
  /// `RippleDepthBound` / `EditsLostlessness` assertions can correlate
  /// the resolution with the originating `conflict_raised`.
  DebugEventEmitter? _debugEmitter;
  // ignore: use_setters_to_change_properties
  void setDebugEmitter(DebugEventEmitter? emitter) {
    _debugEmitter = emitter;
  }

  /// Source-table identifier carried on every `conflict_branches` row
  /// and accepted by the patients code path. Wire-stable.
  static const _patientsTable = 'patients';

  /// Source-table identifier for medical records. Wire-stable.
  static const _medicalRecordsTable = 'medical_records';

  /// Resolve a conflicted patient row by writing [mergedContent] as the
  /// new merge-commit. The caller is expected to pass a [Patient] that
  /// already reflects the user's per-field selections — this service
  /// overwrites only the sync metadata (lamport, parent_*, device,
  /// last_modified_at) and the leaf hash (recomputed by the DAO).
  ///
  /// Throws [StateError] if there are no branches recorded for the
  /// row: a resolution call against a non-conflicted row is almost
  /// certainly a bug in the modal layer, and silently succeeding would
  /// hide it.
  Future<void> resolvePatient(String patientId, Patient mergedContent) async {
    if (patientId != mergedContent.patientId) {
      throw ArgumentError(
        'patientId mismatch: argument=$patientId, '
        'mergedContent.patientId=${mergedContent.patientId}',
      );
    }
    await _db.transaction(() async {
      final branches =
          await _branchesDao.branchesFor(_patientsTable, patientId);
      if (branches.isEmpty) {
        throw StateError(
          'resolvePatient($patientId) called but no branches are '
          'recorded for this row. The modal should not invoke '
          'resolution on a non-conflicted row.',
        );
      }
      final existing = await _patientsDao.findById(patientId);
      if (existing == null) {
        throw StateError(
          'resolvePatient($patientId) called but the source row is '
          'missing. Cannot fabricate a merge-commit without a parent.',
        );
      }
      final localContentHash = await _patientsDao.currentContentHash(patientId);
      if (localContentHash == null) {
        // Should be unreachable since `existing` is non-null, but
        // narrow the type for the compiler and document the invariant.
        throw StateError(
          'resolvePatient($patientId): content hash unavailable for '
          'an existing row — DAO contract violated.',
        );
      }

      final sentinel = sentinelHash([
        localContentHash,
        for (final b in branches) b.rowHash,
      ]);
      final parentLamport = _maxLamport(existing.lamportTimestamp, branches);
      _clock.update(parentLamport);
      final newLamport = _clock.current;
      final now = _wallClock();

      final companion = PatientsCompanion(
        patientId: Value(mergedContent.patientId),
        firstName: Value(mergedContent.firstName),
        lastName: Value(mergedContent.lastName),
        dateOfBirth: Value(mergedContent.dateOfBirth),
        gender: Value(mergedContent.gender),
        phoneNumber: Value(mergedContent.phoneNumber),
        emergencyContact: Value(mergedContent.emergencyContact),
        bloodType: Value(mergedContent.bloodType),
        allergies: Value(mergedContent.allergies),
        chronicConditions: Value(mergedContent.chronicConditions),
        admissionNotes: Value(mergedContent.admissionNotes),
        registrationDate: Value(mergedContent.registrationDate),
        currentWard: Value(mergedContent.currentWard),
        assignedDoctor: Value(mergedContent.assignedDoctor),
        isDeleted: Value(mergedContent.isDeleted),
        originDeviceId: Value(existing.originDeviceId),
        lastModifiedDeviceId: Value(_localDeviceId),
        lastModifiedAt: Value(now),
        lamportTimestamp: Value(newLamport),
        parentLamport: Value(parentLamport),
        parentRowHash: Value(sentinel),
        conflictPending: const Value(false),
      );

      // The DAO recomputes `row_leaf_hash` internally based on the
      // companion's lamport / is_deleted / content fields, so we don't
      // pass it explicitly. This is the same path every other write
      // takes — keeps the cached hash trustworthy.
      await _patientsDao.upsert(companion);
      await _branchesDao.deleteBranches(_patientsTable, patientId);
      // Defence-in-depth: `upsert` already wrote `conflictPending=false`
      // via the companion, but if a future refactor of the upsert path
      // dropped the field we'd still want the flag cleared. Cheap.
      await _patientsDao.setConflictPending(patientId, false);

      // Phase D telemetry — see field doc on `_debugEmitter`.
      _debugEmitter?.emit(
        eventType: 'conflict_resolved_local',
        lamport: newLamport,
        payload: {
          'table': _patientsTable,
          'row_id': patientId,
          'merged_branch_count': branches.length,
          'sentinel_hash': sentinel,
        },
      );
    });
    // The merge advanced the Lamport clock (update → newLamport, stamped on
    // the merged row). Persist it now so a later sync send emitting
    // `_clock.current` cannot outrun the durable clock — a crash before the
    // post-send persist would otherwise let a future local write reuse it.
    await _clock.persist();
  }

  /// Resolve a conflicted medical-record row. Mirror of
  /// [resolvePatient] — see that method for the algorithm and rationale.
  Future<void> resolveMedicalRecord(
    String recordId,
    MedicalRecord mergedContent,
  ) async {
    if (recordId != mergedContent.recordId) {
      throw ArgumentError(
        'recordId mismatch: argument=$recordId, '
        'mergedContent.recordId=${mergedContent.recordId}',
      );
    }
    await _db.transaction(() async {
      final branches =
          await _branchesDao.branchesFor(_medicalRecordsTable, recordId);
      if (branches.isEmpty) {
        throw StateError(
          'resolveMedicalRecord($recordId) called but no branches are '
          'recorded for this row.',
        );
      }
      final existing = await _medicalRecordsDao.findById(recordId);
      if (existing == null) {
        throw StateError(
          'resolveMedicalRecord($recordId) called but the source row '
          'is missing.',
        );
      }
      final localContentHash =
          await _medicalRecordsDao.currentContentHash(recordId);
      if (localContentHash == null) {
        throw StateError(
          'resolveMedicalRecord($recordId): content hash unavailable '
          'for an existing row.',
        );
      }

      final sentinel = sentinelHash([
        localContentHash,
        for (final b in branches) b.rowHash,
      ]);
      final parentLamport = _maxLamport(existing.lamportTimestamp, branches);
      _clock.update(parentLamport);
      final newLamport = _clock.current;
      final now = _wallClock();

      final companion = MedicalRecordsCompanion(
        recordId: Value(mergedContent.recordId),
        patientId: Value(mergedContent.patientId),
        recordDate: Value(mergedContent.recordDate),
        recordType: Value(mergedContent.recordType),
        recordData: Value(mergedContent.recordData),
        recordedBy: Value(mergedContent.recordedBy),
        recordedByRole: Value(mergedContent.recordedByRole),
        severity: Value(mergedContent.severity),
        status: Value(mergedContent.status),
        isDeleted: Value(mergedContent.isDeleted),
        originDeviceId: Value(existing.originDeviceId),
        lastModifiedDeviceId: Value(_localDeviceId),
        lastModifiedAt: Value(now),
        lamportTimestamp: Value(newLamport),
        parentLamport: Value(parentLamport),
        parentRowHash: Value(sentinel),
        conflictPending: const Value(false),
      );

      await _medicalRecordsDao.upsert(companion);
      await _branchesDao.deleteBranches(_medicalRecordsTable, recordId);
      await _medicalRecordsDao.setConflictPending(recordId, false);

      // Phase D telemetry — see field doc on `_debugEmitter`.
      _debugEmitter?.emit(
        eventType: 'conflict_resolved_local',
        lamport: newLamport,
        payload: {
          'table': _medicalRecordsTable,
          'row_id': recordId,
          'merged_branch_count': branches.length,
          'sentinel_hash': sentinel,
        },
      );
    });
    // Persist the clock the merge advanced (see resolvePatient) so a later
    // sync send cannot emit a Lamport the durable clock hasn't recorded.
    await _clock.persist();
  }

  /// Largest lamport across the local row and every branch — the
  /// merge-commit's `parent_lamport`.
  int _maxLamport(int localLamport, List<ConflictBranch> branches) {
    var result = localLamport;
    for (final b in branches) {
      if (b.lamport > result) result = b.lamport;
    }
    return result;
  }
}
