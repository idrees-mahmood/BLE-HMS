// harness/site_runner/lib/src/worker/worker_runtime_facade.dart
//
// RuntimeFacade implementation that proxies every call to a
// WorkerHandle via the IPC protocol. The supervisor's NodeDispatcher
// holds a Map<deviceId, RuntimeFacade>; for worker-backed roles, the
// entry is a WorkerRuntimeFacade instead of a SimRoleRuntime.
//
// Action methods map to ActionCmd with the registered kind string;
// query methods map to QueryCmd. Errors come back as ok=false with
// errorCode/errorMessage — we surface them as StateError so callers
// see a consistent contract.

library;

import 'dart:async';

import '../dispatch/runtime_facade.dart';
import 'worker_handle.dart';

class WorkerRuntimeFacade implements RuntimeFacade {
  @override
  final int roleId;
  @override
  final String deviceId;

  final WorkerHandle handle;
  final String Function() newCorrelationId;

  WorkerRuntimeFacade({
    required this.roleId,
    required this.deviceId,
    required this.handle,
    String Function()? newCorrelationId,
  }) : newCorrelationId = newCorrelationId ?? _defaultId;

  static int _seq = 0;
  static String _defaultId() =>
      'wf-${DateTime.now().microsecondsSinceEpoch}-${++_seq}';

  Future<void> _action(
    String kind,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    final resp = await handle.sendAction(
      correlationId: newCorrelationId(),
      kind: kind,
      params: params,
      timeout: timeout,
    );
    if (!resp.ok) {
      throw StateError(
        '$kind failed: ${resp.errorCode}: ${resp.errorMessage}');
    }
  }

  Future<Map<String, Object?>> _query(
    String kind,
    Map<String, Object?> params, {
    Duration? timeout,
  }) async {
    final resp = await handle.sendQuery(
      correlationId: newCorrelationId(),
      kind: kind,
      params: params,
      timeout: timeout,
    );
    if (!resp.ok) {
      throw StateError(
        '$kind failed: ${resp.errorCode}: ${resp.errorMessage}');
    }
    return resp.result ?? const {};
  }

  // ── Patient CRUD ────────────────────────────────────────────────

  @override
  Future<void> createPatient({
    String? patientId, String? firstName, String? lastName,
    String? gender, String? ward,
  }) => _action('CreatePatient', {
        if (patientId != null) 'patient_id': patientId,
        if (firstName != null) 'first_name': firstName,
        if (lastName != null) 'last_name': lastName,
        if (gender != null) 'gender': gender,
        if (ward != null) 'ward': ward,
      });

  @override
  Future<void> editPatient(String patientId, {
    String? firstName, String? lastName,
  }) => _action('EditPatient', {
        'patient_id': patientId,
        if (firstName != null) 'first_name': firstName,
        if (lastName != null) 'last_name': lastName,
      });

  @override
  Future<void> deletePatient(String patientId) =>
      _action('DeletePatient', {'patient_id': patientId});

  // ── Vital / Record ─────────────────────────────────────────────

  @override
  Future<void> createVital({
    required String patientId, String? vitalId,
    double? temperature, int? heartRate, int? systolicBp, int? diastolicBp,
  }) => _action('CreateVital', {
        'patient_id': patientId,
        if (vitalId != null) 'vital_id': vitalId,
        if (temperature != null) 'temperature': temperature,
        if (heartRate != null) 'heart_rate': heartRate,
        if (systolicBp != null) 'systolic_bp': systolicBp,
        if (diastolicBp != null) 'diastolic_bp': diastolicBp,
      });

  @override
  Future<void> createRecord({
    required String patientId, required String recordType,
    String? recordId, String? recordData, String? severity, String? status,
  }) => _action('CreateRecord', {
        'patient_id': patientId,
        'record_type': recordType,
        if (recordId != null) 'record_id': recordId,
        if (recordData != null) 'record_data': recordData,
        if (severity != null) 'severity': severity,
        if (status != null) 'status': status,
      });

  @override
  Future<void> editRecord(String recordId, {
    String? recordType, String? recordData, String? severity, String? status,
  }) => _action('EditRecord', {
        'record_id': recordId,
        if (recordType != null) 'record_type': recordType,
        if (recordData != null) 'record_data': recordData,
        if (severity != null) 'severity': severity,
        if (status != null) 'status': status,
      });

  // ── Conflict / sync orchestration ──────────────────────────────

  @override
  Future<void> resolveConflict({
    required String tableName, required String rowId,
    required String winningBranchId,
  }) => _action('ResolveConflict', {
        'table_name': tableName,
        'row_id': rowId,
        'winning_branch_id': winningBranchId,
      });

  @override
  Future<void> forceFlush({Duration? maxWait}) => _action(
        'ForceFlush',
        maxWait == null ? const {} : {'max_wait_ms': maxWait.inMilliseconds},
        timeout: maxWait == null
            ? null
            : maxWait + const Duration(seconds: 5),
      );

  @override
  Future<void> forceDigest({Duration? maxWait}) => _action(
        'ForceDigest',
        maxWait == null ? const {} : {'max_wait_ms': maxWait.inMilliseconds},
        timeout: maxWait == null
            ? null
            : maxWait + const Duration(seconds: 5),
      );

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) => _action(
        'WaitForConvergence',
        {'timeout_ms': timeout.inMilliseconds},
        timeout: timeout + const Duration(seconds: 5),
      );

  // ── Queries ────────────────────────────────────────────────────

  @override
  Future<List<Map<String, Object?>>> listPatients() async {
    final r = await _query('ListPatients', const {});
    return ((r['rows'] as List?) ?? const [])
        .cast<Map<Object?, Object?>>()
        .map((m) => m.cast<String, Object?>())
        .toList();
  }

  @override
  Future<Map<String, Object?>?> getPatient(String patientId) async {
    final r = await _query('GetPatient', {'patient_id': patientId});
    final p = r['patient'];
    return p is Map ? p.cast<String, Object?>() : null;
  }

  @override
  Future<List<Map<String, Object?>>> listBranches(
      {String? tableName, String? rowId}) async {
    final r = await _query('ListBranches', {
      if (tableName != null) 'table_name': tableName,
      if (rowId != null) 'row_id': rowId,
    });
    return ((r['rows'] as List?) ?? const [])
        .cast<Map<Object?, Object?>>()
        .map((m) => m.cast<String, Object?>())
        .toList();
  }

  @override
  Future<Map<String, Object?>> getDigest() => _query('GetDigest', const {});

  @override
  Future<List<Map<String, Object?>>> getEventLog({int? sinceLamport}) async {
    final r = await _query('GetEventLog',
        sinceLamport == null ? const {} : {'since_lamport': sinceLamport});
    return ((r['rows'] as List?) ?? const [])
        .cast<Map<Object?, Object?>>()
        .map((m) => m.cast<String, Object?>())
        .toList();
  }
}
