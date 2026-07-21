/// Forward-declared interface for the runtime-side bridge a
/// [RoleAction] talks to during scenario execution.
///
/// The full implementation lives in a later phase (it will delegate
/// into a `VirtualPhone` for sim roles and adapter implementations
/// for real-phone / esp32 roles). For now this file exists so that
/// `RoleAction.execute(RoleRuntime)` can compile, and so that tests
/// can supply mock implementations.
library;

/// Runtime-side bridge exposing high-level role operations to a
/// [RoleAction] (e.g. `createPatient`, `editPatient`).
///
/// Concrete operations are intentionally left unsealed at this stage:
/// later phases will add methods (or sub-interfaces) as the action
/// catalogue grows.
///
/// The CRUD methods on this interface are deliberately mirror images
/// of the corresponding `VirtualPhone` repo wrappers in
/// `mobile-app/lib/testing/virtual_phone.dart` — sim implementations
/// route directly into those wrappers; phone / esp32 implementations
/// translate them to the appropriate adapter calls.
abstract class RoleRuntime {
  /// Numeric scenario-local id of the role this runtime backs.
  int get roleId;

  // ---------------------------------------------------------------------------
  // Patient CRUD (CRUD actions).
  // ---------------------------------------------------------------------------

  /// Create a patient row on this role.
  ///
  /// [patientId] is optional — if omitted the runtime mints a fresh id.
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  });

  /// Edit an existing patient row identified by [patientId].
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  });

  /// Soft-delete the patient row identified by [patientId].
  Future<void> deletePatient(String patientId);

  // ---------------------------------------------------------------------------
  // Vital-signs CRUD (CRUD actions).
  // ---------------------------------------------------------------------------

  /// Create a vital_signs row for [patientId] on this role.
  ///
  /// [vitalId] is optional — if omitted the runtime mints a fresh id.
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  });

  /// Edit an existing vital_signs row identified by [vitalId].
  Future<void> editVital(
    String vitalId, {
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  });

  /// Soft-delete the vital_signs row identified by [vitalId].
  Future<void> deleteVital(String vitalId);

  // ---------------------------------------------------------------------------
  // Medical-records CRUD (CRUD actions).
  // ---------------------------------------------------------------------------

  /// Create a medical_records row for [patientId] on this role.
  ///
  /// [recordId] is optional — if omitted the runtime mints a fresh id.
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  });

  /// Edit an existing medical_records row identified by [recordId].
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  });

  /// Soft-delete the medical_records row identified by [recordId].
  Future<void> deleteRecord(String recordId);

  // ---------------------------------------------------------------------------
  // Conflict resolution through the operator action/query channel.
  // ---------------------------------------------------------------------------

  /// Resolve a conflict by picking [winningBranchId] from the
  /// `conflict_branches` rows that exist for `(tableName, rowId)`.
  /// Writes the winning branch's content back to the production row,
  /// stamps a sentinel `parent_row_hash` so the resolution closes the
  /// same conflict on every peer, and deletes the branch rows.
  ///
  /// Default implementation throws `UnimplementedError` so existing
  /// `RoleRuntime` implementers don't need to add a method body for a
  /// path they never exercise (e.g. recording mocks in scenario tests).
  /// Real implementations (sim runtime, [`TestRoleRuntime`]) override
  /// this against `ConflictResolutionService`.
  Future<void> resolveConflict(
    String tableName,
    String rowId,
    String winningBranchId,
  ) async {
    throw UnimplementedError(
      'resolveConflict not implemented on this RoleRuntime',
    );
  }

  // ---------------------------------------------------------------------------
  // Sync control (sync-control actions).
  // ---------------------------------------------------------------------------

  /// Force the next AutoSyncScheduler tick to fire immediately, or
  /// actively trigger `performSync` on this role; returns when the
  /// resulting sync round has completed.
  ///
  /// [maxWait] caps how long the runtime will block waiting for the
  /// scheduler-driven path; if null, the runtime picks a sensible
  /// default (typically the scheduler period).
  Future<void> forceFlush({Duration? maxWait});

  /// Invoke `announceDigest` on this role and wait for the announce to
  /// land on its peers. [maxWait] caps how long the runtime will block.
  Future<void> forceDigest({Duration? maxWait});

  /// Cross-role primitive: poll digests across every role in the
  /// scenario until they all match (per-table) or [timeout] elapses.
  ///
  /// Implementations route this to the shared cross-role inspector
  /// (laptop-side ScenarioRuntime). The signature lives on
  /// [RoleRuntime] for ergonomic reasons — scenarios call
  /// `s.role(N).waitForConvergence(...)` even though the operation is
  /// cluster-wide; any role's runtime can dispatch it.
  Future<void> crossRoleWaitForConvergence(Duration timeout);

  // ---------------------------------------------------------------------------
  // Fault injection (fault-injection actions).
  // ---------------------------------------------------------------------------

  /// Inject a uniform per-message drop probability on this role's
  /// outbound BLE/sim traffic for [duration].
  ///
  /// [rate] is in `[0.0, 1.0]`. [scope] optionally narrows the fault to
  /// a single message-type (e.g. `'data_update'`) or peer id. If null,
  /// the drop applies to every routed message.
  Future<void> injectDrop(
    double rate, {
    Duration? duration,
    String? scope,
  });

  /// Inject artificial latency in `[min, max]` milliseconds (uniform)
  /// on this role's outbound traffic for [duration]. [scope] narrows
  /// the fault as in [injectDrop].
  Future<void> injectLatency(
    (int min, int max) rangeMs, {
    Duration? duration,
    String? scope,
  });

  /// Cross-role primitive: partition the cluster into two groups by
  /// role-id; sim endpoints route only within each group.
  ///
  /// [groupA] and [groupB] are role-id sets; their union must cover
  /// every role in the scenario and they must be disjoint. Like
  /// [crossRoleWaitForConvergence], this is dispatched via any role's
  /// runtime but operates on the shared cross-role inspector.
  Future<void> partition(List<int> groupA, List<int> groupB);

  /// Cross-role primitive: heal a partition installed by [partition].
  /// No-op when the cluster is already healed.
  Future<void> healPartition();

  // ---------------------------------------------------------------------------
  // Time control (time-control actions).
  // ---------------------------------------------------------------------------

  /// Advance this role's notion of "now" by [d]. Sim implementations
  /// bump the underlying fake clock used by `NowMs`; phone / esp32
  /// implementations no-op (production runs use the wall clock).
  Future<void> advanceTime(Duration d);
}
