/// Chaining surface returned by `s.role(N)` and `s.seed(role: N)`.
///
/// Methods construct concrete [RoleAction] subclasses from
/// `actions/crud_actions.dart` ([CreatePatientAction],
/// [EditPatientAction], [DeletePatientAction], ...). When the handle
/// was produced by `seed`, each method call ALSO records a T+0
/// [ScenarioStep] via the supplied [ActionRecorder]; when produced by
/// `role`, the action is simply returned for the caller to drop into a
/// `parallel([...])` list.
library;

import '../actions/crud_actions.dart';
import '../actions/sync_actions.dart';
import '../scenario_step.dart';
import 'action_recorder.dart';

/// Chaining surface for one role.
///
/// Two construction modes:
///   * deferred (`s.role(N)`)  — methods return a [RoleAction] that the
///     caller composes via `s.at(...).parallel([...])`.
///   * seed (`s.seed(role: N)`) — methods construct the same action AND
///     append a T+0 [ScenarioStep] containing it to [_recorder].
class RoleHandle {
  /// Numeric id of the role this handle binds to.
  final int roleId;

  /// When non-null, every action constructed by this handle is appended
  /// as a fresh T+0 step to the recorder. When null, actions are simply
  /// returned to the caller (deferred / `parallel([...])` mode).
  final ActionRecorder? _recorder;

  RoleHandle.deferred(this.roleId) : _recorder = null;

  RoleHandle.seed(this.roleId, ActionRecorder recorder) : _recorder = recorder;

  // ---------------------------------------------------------------------------
  // Patient CRUD.
  // ---------------------------------------------------------------------------

  /// Create a patient on this role.
  ///
  /// [patientId] is optional — scenarios that omit it ask the runtime
  /// to mint a fresh id.
  RoleAction createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) {
    final action = CreatePatientAction(
      roleId: roleId,
      patientId: patientId,
      firstName: firstName,
      lastName: lastName,
      gender: gender,
      ward: ward,
    );
    _maybeRecord(action, name: 'role$roleId.createPatient');
    return action;
  }

  /// Edit a patient on this role. [patientId] is required (you can only
  /// edit something that already exists in the scenario).
  RoleAction editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) {
    final action = EditPatientAction(
      roleId: roleId,
      patientId: patientId,
      firstName: firstName,
      lastName: lastName,
    );
    _maybeRecord(action, name: 'role$roleId.editPatient($patientId)');
    return action;
  }

  /// Soft-delete a patient on this role.
  RoleAction deletePatient(String patientId) {
    final action = DeletePatientAction(
      roleId: roleId,
      patientId: patientId,
    );
    _maybeRecord(action, name: 'role$roleId.deletePatient($patientId)');
    return action;
  }

  // ---------------------------------------------------------------------------
  // Vital-signs CRUD.
  // ---------------------------------------------------------------------------

  /// Create a vital_signs row for [patientId] on this role.
  RoleAction createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) {
    final action = CreateVitalAction(
      roleId: roleId,
      patientId: patientId,
      vitalId: vitalId,
      temperature: temperature,
      heartRate: heartRate,
      systolicBp: systolicBp,
      diastolicBp: diastolicBp,
    );
    _maybeRecord(action, name: 'role$roleId.createVital($patientId)');
    return action;
  }

  /// Edit an existing vital_signs row on this role.
  RoleAction editVital(
    String vitalId, {
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) {
    final action = EditVitalAction(
      roleId: roleId,
      vitalId: vitalId,
      temperature: temperature,
      heartRate: heartRate,
      systolicBp: systolicBp,
      diastolicBp: diastolicBp,
    );
    _maybeRecord(action, name: 'role$roleId.editVital($vitalId)');
    return action;
  }

  /// Soft-delete a vital_signs row on this role.
  RoleAction deleteVital(String vitalId) {
    final action = DeleteVitalAction(
      roleId: roleId,
      vitalId: vitalId,
    );
    _maybeRecord(action, name: 'role$roleId.deleteVital($vitalId)');
    return action;
  }

  // ---------------------------------------------------------------------------
  // Medical-records CRUD.
  // ---------------------------------------------------------------------------

  /// Create a medical_records row for [patientId] on this role.
  RoleAction createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) {
    final action = CreateRecordAction(
      roleId: roleId,
      patientId: patientId,
      recordType: recordType,
      recordId: recordId,
      recordData: recordData,
      severity: severity,
      status: status,
    );
    _maybeRecord(action, name: 'role$roleId.createRecord($patientId)');
    return action;
  }

  /// Edit an existing medical_records row on this role.
  RoleAction editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) {
    final action = EditRecordAction(
      roleId: roleId,
      recordId: recordId,
      recordType: recordType,
      recordData: recordData,
      severity: severity,
      status: status,
    );
    _maybeRecord(action, name: 'role$roleId.editRecord($recordId)');
    return action;
  }

  /// Soft-delete a medical_records row on this role.
  RoleAction deleteRecord(String recordId) {
    final action = DeleteRecordAction(
      roleId: roleId,
      recordId: recordId,
    );
    _maybeRecord(action, name: 'role$roleId.deleteRecord($recordId)');
    return action;
  }

  // ---------------------------------------------------------------------------
  // Sync control.
  // ---------------------------------------------------------------------------

  /// Force / wait for the next sync round on this role.
  RoleAction forceFlush({Duration? maxWait}) {
    final action = ForceFlushAction(roleId: roleId, maxWait: maxWait);
    _maybeRecord(action, name: 'role$roleId.forceFlush');
    return action;
  }

  /// Force `announceDigest` on this role.
  RoleAction forceDigest({Duration? maxWait}) {
    final action = ForceDigestAction(roleId: roleId, maxWait: maxWait);
    _maybeRecord(action, name: 'role$roleId.forceDigest');
    return action;
  }

  /// Wait for the cluster's per-table digests to converge or [timeout]
  /// to elapse. Cluster-wide — dispatched via this role's runtime.
  RoleAction waitForConvergence(Duration timeout) {
    final action = WaitForConvergenceAction(roleId: roleId, timeout: timeout);
    _maybeRecord(action, name: 'role$roleId.waitForConvergence');
    return action;
  }

  void _maybeRecord(RoleAction action, {required String name}) {
    final recorder = _recorder;
    if (recorder == null) return;
    recorder.add(ScenarioStep(
      at: Duration.zero,
      name: name,
      actions: <RoleAction>[action],
    ));
  }
}
