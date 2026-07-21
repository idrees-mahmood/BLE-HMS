/// Thin interface the action/query handlers call into.
///
/// Decouples the registries from `SimRoleRuntime` so the
/// registries can be unit-tested against an in-memory fake. Method
/// signatures mirror `RoleRuntime` at
/// `harness/scenarios/lib/src/runtime/role_runtime.dart` verbatim so a
/// thin adapter wraps a `RoleRuntime` impl without parameter
/// translation.
///
/// CRUD methods are `Future<void>`: the `row_id` returned in
/// `WsActionResponse.result` is the input `patient_id` / `record_id` /
/// `vital_id` echoed back when present, or omitted when the action
/// used an auto-generated id. The handlers in `v1_action_handlers.dart`
/// construct that echo themselves; this interface does not know about
/// it.
library;

abstract class RuntimeFacade {
  /// Stable identifier — used by the dispatcher to route action/query
  /// requests and by error messages to identify the runtime.
  String get deviceId;

  /// Scenario-local role id this runtime backs.
  int get roleId;

  // ---------------------------------------------------------------------------
  // Patient CRUD.
  // ---------------------------------------------------------------------------

  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  });

  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  });

  Future<void> deletePatient(String patientId);

  // ---------------------------------------------------------------------------
  // Vital-signs CRUD.
  // ---------------------------------------------------------------------------

  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  });

  // ---------------------------------------------------------------------------
  // Medical-records CRUD.
  // ---------------------------------------------------------------------------

  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  });

  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  });

  // ---------------------------------------------------------------------------
  // Conflict resolution.
  // ---------------------------------------------------------------------------

  Future<void> resolveConflict({
    required String tableName,
    required String rowId,
    required String winningBranchId,
  });

  // ---------------------------------------------------------------------------
  // Sync orchestration. Implemented by `SimRoleRuntime` against the
  // VirtualPhone's SyncEngine; the `TestRoleRuntime` mock stubs them.
  // ---------------------------------------------------------------------------

  Future<void> forceFlush({Duration? maxWait});

  Future<void> forceDigest({Duration? maxWait});

  Future<void> crossRoleWaitForConvergence(Duration timeout);

  // ---------------------------------------------------------------------------
  // Queries — read-only DAO/state reads.
  // ---------------------------------------------------------------------------

  Future<List<Map<String, Object?>>> listPatients();

  Future<Map<String, Object?>?> getPatient(String patientId);

  Future<List<Map<String, Object?>>> listBranches({
    String? tableName,
    String? rowId,
  });

  Future<Map<String, Object?>> getDigest();

  Future<List<Map<String, Object?>>> getEventLog({int? sinceLamport});
}
