/// CRUD `RoleAction`s for patients, vital_signs, and medical_records.
///
/// Each action is a small value class storing the arguments captured at
/// scenario-build time. On [RoleAction.execute] it forwards to the
/// corresponding `RoleRuntime` method, which in turn routes to the
/// underlying `VirtualPhone` repo (or adapter, on hardware).
library;

import 'package:meta/meta.dart';

import '../runtime/role_runtime.dart';
import '../scenario_step.dart';

// ---------------------------------------------------------------------------
// Patient CRUD.
// ---------------------------------------------------------------------------

/// Create a patient row on the bound role.
@immutable
class CreatePatientAction extends RoleAction {
  final int roleId;
  final String? patientId;
  final String? firstName;
  final String? lastName;
  final String? gender;
  final String? ward;

  const CreatePatientAction({
    required this.roleId,
    this.patientId,
    this.firstName,
    this.lastName,
    this.gender,
    this.ward,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.createPatient(
      patientId: patientId,
      firstName: firstName,
      lastName: lastName,
      gender: gender,
      ward: ward,
    );
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'CreatePatient',
        'params': {
          'role_id': roleId,
          if (patientId != null) 'patient_id': patientId,
          if (firstName != null) 'first_name': firstName,
          if (lastName != null) 'last_name': lastName,
          if (gender != null) 'gender': gender,
          if (ward != null) 'ward': ward,
        },
      };

  @override
  bool get isSeed => true;

  @override
  String toString() =>
      'CreatePatient(role: $roleId, id: $patientId, firstName: $firstName, '
      'lastName: $lastName, gender: $gender, ward: $ward)';
}

/// Edit an existing patient row on the bound role.
@immutable
class EditPatientAction extends RoleAction {
  final int roleId;
  final String patientId;
  final String? firstName;
  final String? lastName;

  const EditPatientAction({
    required this.roleId,
    required this.patientId,
    this.firstName,
    this.lastName,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.editPatient(
      patientId,
      firstName: firstName,
      lastName: lastName,
    );
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'EditPatient',
        'params': {
          'role_id': roleId,
          'patient_id': patientId,
          if (firstName != null) 'first_name': firstName,
          if (lastName != null) 'last_name': lastName,
        },
      };

  @override
  String toString() =>
      'EditPatient(role: $roleId, id: $patientId, firstName: $firstName, '
      'lastName: $lastName)';
}

/// Soft-delete a patient row on the bound role.
@immutable
class DeletePatientAction extends RoleAction {
  final int roleId;
  final String patientId;

  const DeletePatientAction({
    required this.roleId,
    required this.patientId,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.deletePatient(patientId);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'DeletePatient',
        'params': {
          'role_id': roleId,
          'patient_id': patientId,
        },
      };

  @override
  String toString() => 'DeletePatient(role: $roleId, id: $patientId)';
}

// ---------------------------------------------------------------------------
// Vital-signs CRUD.
// ---------------------------------------------------------------------------

/// Create a vital_signs row on the bound role for the given patient.
@immutable
class CreateVitalAction extends RoleAction {
  final int roleId;
  final String patientId;
  final String? vitalId;
  final double? temperature;
  final int? heartRate;
  final int? systolicBp;
  final int? diastolicBp;

  const CreateVitalAction({
    required this.roleId,
    required this.patientId,
    this.vitalId,
    this.temperature,
    this.heartRate,
    this.systolicBp,
    this.diastolicBp,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.createVital(
      patientId: patientId,
      vitalId: vitalId,
      temperature: temperature,
      heartRate: heartRate,
      systolicBp: systolicBp,
      diastolicBp: diastolicBp,
    );
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'CreateVital',
        'params': {
          'role_id': roleId,
          'patient_id': patientId,
          if (vitalId != null) 'vital_id': vitalId,
          if (temperature != null) 'temperature': temperature,
          if (heartRate != null) 'heart_rate': heartRate,
          if (systolicBp != null) 'systolic_bp': systolicBp,
          if (diastolicBp != null) 'diastolic_bp': diastolicBp,
        },
      };

  @override
  bool get isSeed => true;

  @override
  String toString() =>
      'CreateVital(role: $roleId, patient: $patientId, id: $vitalId, '
      'temp: $temperature, hr: $heartRate, sbp: $systolicBp, dbp: $diastolicBp)';
}

/// Edit an existing vital_signs row on the bound role.
@immutable
class EditVitalAction extends RoleAction {
  final int roleId;
  final String vitalId;
  final double? temperature;
  final int? heartRate;
  final int? systolicBp;
  final int? diastolicBp;

  const EditVitalAction({
    required this.roleId,
    required this.vitalId,
    this.temperature,
    this.heartRate,
    this.systolicBp,
    this.diastolicBp,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.editVital(
      vitalId,
      temperature: temperature,
      heartRate: heartRate,
      systolicBp: systolicBp,
      diastolicBp: diastolicBp,
    );
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'EditVital',
        'params': {
          'role_id': roleId,
          'vital_id': vitalId,
          if (temperature != null) 'temperature': temperature,
          if (heartRate != null) 'heart_rate': heartRate,
          if (systolicBp != null) 'systolic_bp': systolicBp,
          if (diastolicBp != null) 'diastolic_bp': diastolicBp,
        },
      };

  @override
  String toString() =>
      'EditVital(role: $roleId, id: $vitalId, temp: $temperature, '
      'hr: $heartRate, sbp: $systolicBp, dbp: $diastolicBp)';
}

/// Soft-delete a vital_signs row on the bound role.
@immutable
class DeleteVitalAction extends RoleAction {
  final int roleId;
  final String vitalId;

  const DeleteVitalAction({
    required this.roleId,
    required this.vitalId,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.deleteVital(vitalId);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'DeleteVital',
        'params': {
          'role_id': roleId,
          'vital_id': vitalId,
        },
      };

  @override
  String toString() => 'DeleteVital(role: $roleId, id: $vitalId)';
}

// ---------------------------------------------------------------------------
// Medical-records CRUD.
// ---------------------------------------------------------------------------

/// Create a medical_records row on the bound role for the given patient.
@immutable
class CreateRecordAction extends RoleAction {
  final int roleId;
  final String patientId;
  final String recordType;
  final String? recordId;
  final String? recordData;
  final String? severity;
  final String? status;

  const CreateRecordAction({
    required this.roleId,
    required this.patientId,
    required this.recordType,
    this.recordId,
    this.recordData,
    this.severity,
    this.status,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.createRecord(
      patientId: patientId,
      recordType: recordType,
      recordId: recordId,
      recordData: recordData,
      severity: severity,
      status: status,
    );
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'CreateRecord',
        'params': {
          'role_id': roleId,
          'patient_id': patientId,
          'record_type': recordType,
          if (recordId != null) 'record_id': recordId,
          if (recordData != null) 'record_data': recordData,
          if (severity != null) 'severity': severity,
          if (status != null) 'status': status,
        },
      };

  @override
  bool get isSeed => true;

  @override
  String toString() =>
      'CreateRecord(role: $roleId, patient: $patientId, id: $recordId, '
      'type: $recordType, severity: $severity, status: $status)';
}

/// Edit an existing medical_records row on the bound role.
@immutable
class EditRecordAction extends RoleAction {
  final int roleId;
  final String recordId;
  final String? recordType;
  final String? recordData;
  final String? severity;
  final String? status;

  const EditRecordAction({
    required this.roleId,
    required this.recordId,
    this.recordType,
    this.recordData,
    this.severity,
    this.status,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.editRecord(
      recordId,
      recordType: recordType,
      recordData: recordData,
      severity: severity,
      status: status,
    );
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'EditRecord',
        'params': {
          'role_id': roleId,
          'record_id': recordId,
          if (recordType != null) 'record_type': recordType,
          if (recordData != null) 'record_data': recordData,
          if (severity != null) 'severity': severity,
          if (status != null) 'status': status,
        },
      };

  @override
  String toString() =>
      'EditRecord(role: $roleId, id: $recordId, type: $recordType, '
      'severity: $severity, status: $status)';
}

/// Soft-delete a medical_records row on the bound role.
@immutable
class DeleteRecordAction extends RoleAction {
  final int roleId;
  final String recordId;

  const DeleteRecordAction({
    required this.roleId,
    required this.recordId,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.deleteRecord(recordId);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'DeleteRecord',
        'params': {
          'role_id': roleId,
          'record_id': recordId,
        },
      };

  @override
  String toString() => 'DeleteRecord(role: $roleId, id: $recordId)';
}

// ---------------------------------------------------------------------------
// Conflict resolution.
//
// The one new RoleAction beyond the original 18-action vocabulary. Lives
// here because it is CRUD-adjacent — semantically a row mutation that
// happens via the ConflictResolutionService instead of the patient or
// medical_record repository directly.
// ---------------------------------------------------------------------------

/// Pick a winning branch and resolve a conflicted row on the bound role.
///
/// The branch's content gets written back to the production row, the
/// other branches get cleared, and the resolution write carries a
/// sentinel `parent_row_hash` so peers' conflict_pending state closes
/// automatically when the resolution propagates. Used by scenarios that
/// orchestrate concurrent edits and by the operator action channel for
/// ad-hoc resolution against a real phone.
@immutable
class ResolveConflictAction extends RoleAction {
  final int roleId;
  final String tableName;
  final String rowId;
  final String winningBranchId;

  const ResolveConflictAction({
    required this.roleId,
    required this.tableName,
    required this.rowId,
    required this.winningBranchId,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.resolveConflict(tableName, rowId, winningBranchId);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'ResolveConflict',
        'params': {
          'role_id': roleId,
          'table_name': tableName,
          'row_id': rowId,
          'winning_branch_id': winningBranchId,
        },
      };

  @override
  String toString() =>
      'ResolveConflict(role: $roleId, table: $tableName, row: $rowId, '
      'winningBranch: $winningBranchId)';
}
