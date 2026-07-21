// Operator action/query channel — receiver-side runtime for real phones.
//
// `TestRoleRuntime` implements the `harness_scenarios` `RoleRuntime`
// interface against the same production services the BLoCs use and serves
// as the dispatch target for the operator action channel.
//
// What this class does:
//   - CRUD methods (patient / vital / record × create / edit / delete)
//     construct Drift companions stamped with a fresh Lamport tick and
//     `last_modified_*` metadata, then call the corresponding repo.
//   - `resolveConflict` materialises the winning branch back into a
//     Patient / MedicalRecord and hands it to ConflictResolutionService.
//
// What this class deliberately doesn't do:
//   - `forceFlush` / `forceDigest` / `crossRoleWaitForConvergence` —
//     scoped to the cross-role inspector that exists only sim-side. On
//     a real phone the operator can observe convergence via the QUERY
//     channel (digests, lamportClock) instead.
//   - `injectDrop` / `injectLatency` / `partition` / `healPartition` /
//     `advanceTime` — fault- and time-injection lives in the in-process
//     sim transport; physical phones run against the production BLE
//     stack and the wall clock. These throw an UnimplementedError
//     subclass with a descriptive message so the operator gets a clear
//     failure mode rather than a silent no-op.
//
// Constructor dependencies mirror the services BLoCs already have
// injected at the app composition root; in test-mode `main.dart` they
// are all already constructed.

import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:harness_scenarios/scenarios.dart' show RoleRuntime;
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

/// Wall-clock indirection so tests can pin "now" deterministically.
typedef RuntimeClock = DateTime Function();

/// Real-phone implementation of `RoleRuntime` — drives scenario
/// actions against the production Drift database and the same
/// `ConflictResolutionService` / `SyncEngine` / repositories the BLoCs
/// use through the operator action channel.
class TestRoleRuntime implements RoleRuntime {
  TestRoleRuntime({
    required this.deviceId,
    required this.deviceName,
    required this.patientRepo,
    required this.vitalRepo,
    required this.recordRepo,
    required this.branchesDao,
    required this.conflictResolutionService,
    required this.lamportClock,
    RuntimeClock? wallClock,
  }) : _wallClock = wallClock ?? DateTime.now;

  final String deviceId;
  final String deviceName;
  final PatientRepository patientRepo;
  final VitalSignRepository vitalRepo;
  final MedicalRecordRepository recordRepo;
  final ConflictBranchesDao branchesDao;
  final ConflictResolutionService conflictResolutionService;
  final LamportClockService lamportClock;
  final RuntimeClock _wallClock;

  @override
  int get roleId => 0; // RoleRuntime contract; not used on real-phone path.

  // ── Patient CRUD ───────────────────────────────────────────────────

  @override
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) async {
    final id = patientId ?? UuidGenerator.generate();
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await patientRepo.create(PatientsCompanion(
      patientId: Value(id),
      firstName: Value(firstName ?? ''),
      lastName: Value(lastName ?? ''),
      dateOfBirth: Value(DateTime(1990, 1, 1)),
      gender: Value(gender ?? 'Other'),
      registrationDate: Value(now),
      currentWard: ward != null ? Value(ward) : const Value.absent(),
      lamportTimestamp: Value(ts),
      originDeviceId: Value(deviceId),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    ));
  }

  @override
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) async {
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await patientRepo.update(PatientsCompanion(
      patientId: Value(patientId),
      firstName: firstName != null ? Value(firstName) : const Value.absent(),
      lastName: lastName != null ? Value(lastName) : const Value.absent(),
      lamportTimestamp: Value(ts),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    ));
  }

  @override
  Future<void> deletePatient(String patientId) async {
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await patientRepo.softDelete(
      patientId,
      lastModifiedAt: now,
      lamportTimestamp: ts,
      lastModifiedDeviceId: deviceId,
    );
  }

  // ── Vital-signs CRUD ───────────────────────────────────────────────

  @override
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async {
    final id = vitalId ?? UuidGenerator.generate();
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await vitalRepo.create(VitalSignsCompanion(
      vitalId: Value(id),
      patientId: Value(patientId),
      measurementTime: Value(now),
      temperature:
          temperature != null ? Value(temperature) : const Value.absent(),
      heartRate: heartRate != null ? Value(heartRate) : const Value.absent(),
      systolicBp: systolicBp != null ? Value(systolicBp) : const Value.absent(),
      diastolicBp:
          diastolicBp != null ? Value(diastolicBp) : const Value.absent(),
      measuredBy: Value(deviceName),
      lamportTimestamp: Value(ts),
      originDeviceId: Value(deviceId),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    ));
  }

  @override
  Future<void> editVital(
    String vitalId, {
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async {
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await vitalRepo.update(VitalSignsCompanion(
      vitalId: Value(vitalId),
      temperature:
          temperature != null ? Value(temperature) : const Value.absent(),
      heartRate: heartRate != null ? Value(heartRate) : const Value.absent(),
      systolicBp: systolicBp != null ? Value(systolicBp) : const Value.absent(),
      diastolicBp:
          diastolicBp != null ? Value(diastolicBp) : const Value.absent(),
      lamportTimestamp: Value(ts),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    ));
  }

  @override
  Future<void> deleteVital(String vitalId) async {
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await vitalRepo.softDelete(
      vitalId,
      lastModifiedAt: now,
      lamportTimestamp: ts,
      lastModifiedDeviceId: deviceId,
    );
  }

  // ── Medical records CRUD ───────────────────────────────────────────

  @override
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) async {
    final id = recordId ?? UuidGenerator.generate();
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await recordRepo.create(MedicalRecordsCompanion(
      recordId: Value(id),
      patientId: Value(patientId),
      recordType: Value(recordType),
      recordData: recordData != null ? Value(recordData) : const Value.absent(),
      severity: severity != null ? Value(severity) : const Value.absent(),
      status: Value(status ?? 'active'),
      recordedBy: Value(deviceName),
      // medical_records_table.dart:13 declares `recordedByRole` as a
      // non-null TEXT column. The real app supplies it from the
      // onboarding profile; the harness has no clinician identity so
      // we stamp a stable placeholder that's distinguishable in audit
      // queries. Without this every CreateRecord throws NOT NULL.
      recordedByRole: const Value('sim-clinician'),
      recordDate: Value(now),
      lamportTimestamp: Value(ts),
      originDeviceId: Value(deviceId),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    ));
  }

  @override
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) async {
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await recordRepo.update(MedicalRecordsCompanion(
      recordId: Value(recordId),
      recordType: recordType != null ? Value(recordType) : const Value.absent(),
      recordData: recordData != null ? Value(recordData) : const Value.absent(),
      severity: severity != null ? Value(severity) : const Value.absent(),
      status: status != null ? Value(status) : const Value.absent(),
      lamportTimestamp: Value(ts),
      lastModifiedDeviceId: Value(deviceId),
      lastModifiedAt: Value(now),
    ));
  }

  @override
  Future<void> deleteRecord(String recordId) async {
    final now = _wallClock();
    final ts = lamportClock.tick();
    await lamportClock.persist();
    await recordRepo.softDelete(
      recordId,
      lastModifiedAt: now,
      lamportTimestamp: ts,
      lastModifiedDeviceId: deviceId,
    );
  }

  // ── Conflict resolution ────────────────────────────────────────────

  /// Materialise the winning branch back into a `Patient` /
  /// `MedicalRecord` and call `ConflictResolutionService.resolvePatient`
  /// or `resolveMedicalRecord` accordingly. The merge-commit row write,
  /// branch deletion, and `conflict_pending` clear all happen inside
  /// the service's transaction; this method's job is only to find the
  /// branch and shape its payload into the row type the service
  /// expects.
  @override
  Future<void> resolveConflict(
    String tableName,
    String rowId,
    String winningBranchId,
  ) async {
    final branches = await branchesDao.branchesFor(tableName, rowId);
    final winner = branches.firstWhere(
      (b) => b.id == winningBranchId,
      orElse: () => throw StateError(
        'resolveConflict($tableName, $rowId, $winningBranchId): '
        'no branch with id $winningBranchId among ${branches.length} '
        'branches for $tableName/$rowId',
      ),
    );
    final payload =
        (jsonDecode(winner.payloadJson) as Map).cast<String, Object?>();

    switch (tableName) {
      case 'patients':
        final existing = await patientRepo.findById(rowId);
        if (existing == null) {
          throw StateError(
            'resolveConflict($tableName, $rowId, ...): source row not '
            'found — branches exist for a row that no longer does',
          );
        }
        final merged = _patientFromBranchPayload(
          existing: existing,
          payload: payload,
        );
        await conflictResolutionService.resolvePatient(rowId, merged);
      case 'medical_records':
        final existing = await recordRepo.findById(rowId);
        if (existing == null) {
          throw StateError(
            'resolveConflict($tableName, $rowId, ...): source row not '
            'found — branches exist for a row that no longer does',
          );
        }
        final merged = _medicalRecordFromBranchPayload(
          existing: existing,
          payload: payload,
        );
        await conflictResolutionService.resolveMedicalRecord(rowId, merged);
      default:
        throw ArgumentError.value(
          tableName,
          'tableName',
          'resolveConflict supports patients|medical_records only',
        );
    }
  }

  /// Construct a `Patient` value where the branch payload's content
  /// fields override the existing row's content fields; sync metadata
  /// (lamport, parent_*, last_modified_*, leaf_hash, conflict_pending)
  /// stays the existing row's values — ConflictResolutionService will
  /// overwrite those during the merge-commit.
  Patient _patientFromBranchPayload({
    required Patient existing,
    required Map<String, Object?> payload,
  }) {
    return existing.copyWith(
      firstName: (payload['first_name'] as String?) ?? existing.firstName,
      lastName: (payload['last_name'] as String?) ?? existing.lastName,
      gender: (payload['gender'] as String?) ?? existing.gender,
      currentWard: payload.containsKey('current_ward')
          ? Value(payload['current_ward'] as String?)
          : Value(existing.currentWard),
      bloodType: payload.containsKey('blood_type')
          ? Value(payload['blood_type'] as String?)
          : Value(existing.bloodType),
      phoneNumber: payload.containsKey('phone_number')
          ? Value(payload['phone_number'] as String?)
          : Value(existing.phoneNumber),
      assignedDoctor: payload.containsKey('assigned_doctor')
          ? Value(payload['assigned_doctor'] as String?)
          : Value(existing.assignedDoctor),
      isDeleted: (payload['is_deleted'] as bool?) ?? existing.isDeleted,
    );
  }

  MedicalRecord _medicalRecordFromBranchPayload({
    required MedicalRecord existing,
    required Map<String, Object?> payload,
  }) {
    return existing.copyWith(
      recordType: (payload['record_type'] as String?) ?? existing.recordType,
      recordData: payload.containsKey('record_data')
          ? (payload['record_data'] as String?)
          : existing.recordData,
      severity: payload.containsKey('severity')
          ? Value(payload['severity'] as String?)
          : Value(existing.severity),
      status: (payload['status'] as String?) ?? existing.status,
      isDeleted: (payload['is_deleted'] as bool?) ?? existing.isDeleted,
    );
  }

  // ── Sync-control / cross-role / fault / time ───────────────────────
  //
  // These actions only make sense in the in-process sim — they need
  // a controllable transport (drop / latency / partition), a fake
  // clock, or a cross-role inspector. Real phones run against the BLE
  // stack and the wall clock. We throw UnimplementedError with a
  // descriptive message so the operator dashboard surfaces a clean
  // failure mode rather than a silent no-op.

  @override
  Future<void> forceFlush({Duration? maxWait}) async {
    throw UnimplementedError(
      'forceFlush is sim-only; on a real phone use the QUERY channel '
      "to observe the AutoSyncScheduler's next tick instead.",
    );
  }

  @override
  Future<void> forceDigest({Duration? maxWait}) async {
    throw UnimplementedError(
      'forceDigest is sim-only; on a real phone use the QUERY channel '
      'to inspect digests directly.',
    );
  }

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) async {
    throw UnimplementedError(
      'crossRoleWaitForConvergence is dispatched via the cross-role '
      'inspector — single-phone TestRoleRuntime cannot honour it.',
    );
  }

  @override
  Future<void> injectDrop(
    double rate, {
    Duration? duration,
    String? scope,
  }) async {
    throw UnimplementedError(
      'injectDrop is sim-only — the production BLE transport has no '
      'fault-injection hook by design.',
    );
  }

  @override
  Future<void> injectLatency(
    (int, int) rangeMs, {
    Duration? duration,
    String? scope,
  }) async {
    throw UnimplementedError(
      'injectLatency is sim-only — the production BLE transport has '
      'no fault-injection hook by design.',
    );
  }

  @override
  Future<void> partition(List<int> groupA, List<int> groupB) async {
    throw UnimplementedError(
      'partition is sim-only — physical relays cannot be partitioned '
      'from a single phone without OS-level radio control.',
    );
  }

  @override
  Future<void> healPartition() async {
    throw UnimplementedError(
      'healPartition is sim-only — see partition().',
    );
  }

  @override
  Future<void> advanceTime(Duration d) async {
    throw UnimplementedError(
      'advanceTime is sim-only — the production wall clock cannot be '
      'moved.',
    );
  }
}
