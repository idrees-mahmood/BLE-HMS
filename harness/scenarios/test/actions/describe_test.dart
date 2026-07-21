import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

void main() {
  group('RoleAction.describe()', () {
    // ResolveConflictAction coverage pins the abstract-method contract.

    test('ResolveConflict — required params only', () {
      final a = ResolveConflictAction(
        roleId: 1,
        tableName: 'patient',
        rowId: 'P-1',
        winningBranchId: 'B-2',
      );
      final d = a.describe();
      expect(d['kind'], 'ResolveConflict');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {
        'role_id': 1,
        'table_name': 'patient',
        'row_id': 'P-1',
        'winning_branch_id': 'B-2',
      });
    });

    // -------------------------------------------------------------------------
    // CRUD Patient Actions
    // -------------------------------------------------------------------------

    test('CreatePatient — required + optional params', () {
      final a = CreatePatientAction(
        roleId: 1,
        patientId: 'P-1',
        firstName: 'Alice',
        lastName: 'Smith',
        gender: 'F',
        ward: 'Ward-A',
      );
      final d = a.describe();
      expect(d['kind'], 'CreatePatient');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['patient_id'], 'P-1');
      expect(p['first_name'], 'Alice');
      expect(p['last_name'], 'Smith');
      expect(p['gender'], 'F');
      expect(p['ward'], 'Ward-A');
    });

    test('CreatePatient — only role_id populated', () {
      final a = CreatePatientAction(roleId: 2);
      final d = a.describe();
      expect(d['kind'], 'CreatePatient');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 2});
    });

    test('CreatePatient — partial params', () {
      final a = CreatePatientAction(
        roleId: 3,
        firstName: 'Bob',
        ward: 'Ward-B',
      );
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 3);
      expect(p['first_name'], 'Bob');
      expect(p['ward'], 'Ward-B');
      expect(p.containsKey('patient_id'), isFalse);
      expect(p.containsKey('last_name'), isFalse);
      expect(p.containsKey('gender'), isFalse);
    });

    test('EditPatient — required patient_id + optional params', () {
      final a = EditPatientAction(
        roleId: 1,
        patientId: 'P-1',
        firstName: 'Alice',
        lastName: 'Smith',
      );
      final d = a.describe();
      expect(d['kind'], 'EditPatient');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['patient_id'], 'P-1');
      expect(p['first_name'], 'Alice');
      expect(p['last_name'], 'Smith');
    });

    test('EditPatient — patient_id only', () {
      final a = EditPatientAction(roleId: 2, patientId: 'P-2');
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 2, 'patient_id': 'P-2'});
    });

    test('DeletePatient — minimal', () {
      final a = DeletePatientAction(roleId: 1, patientId: 'P-1');
      final d = a.describe();
      expect(d['kind'], 'DeletePatient');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 1, 'patient_id': 'P-1'});
    });

    // -------------------------------------------------------------------------
    // CRUD Vital Actions
    // -------------------------------------------------------------------------

    test('CreateVital — all params', () {
      final a = CreateVitalAction(
        roleId: 1,
        patientId: 'P-1',
        vitalId: 'V-1',
        temperature: 37.5,
        heartRate: 72,
        systolicBp: 120,
        diastolicBp: 80,
      );
      final d = a.describe();
      expect(d['kind'], 'CreateVital');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['patient_id'], 'P-1');
      expect(p['vital_id'], 'V-1');
      expect(p['temperature'], 37.5);
      expect(p['heart_rate'], 72);
      expect(p['systolic_bp'], 120);
      expect(p['diastolic_bp'], 80);
    });

    test('CreateVital — required params only', () {
      final a = CreateVitalAction(roleId: 2, patientId: 'P-2');
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 2, 'patient_id': 'P-2'});
    });

    test('CreateVital — some optional params', () {
      final a = CreateVitalAction(
        roleId: 3,
        patientId: 'P-3',
        temperature: 36.8,
        heartRate: 68,
      );
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 3);
      expect(p['patient_id'], 'P-3');
      expect(p['temperature'], 36.8);
      expect(p['heart_rate'], 68);
      expect(p.containsKey('vital_id'), isFalse);
      expect(p.containsKey('systolic_bp'), isFalse);
      expect(p.containsKey('diastolic_bp'), isFalse);
    });

    test('EditVital — all params', () {
      final a = EditVitalAction(
        roleId: 1,
        vitalId: 'V-1',
        temperature: 38.0,
        heartRate: 80,
        systolicBp: 130,
        diastolicBp: 85,
      );
      final d = a.describe();
      expect(d['kind'], 'EditVital');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['vital_id'], 'V-1');
      expect(p['temperature'], 38.0);
      expect(p['heart_rate'], 80);
      expect(p['systolic_bp'], 130);
      expect(p['diastolic_bp'], 85);
    });

    test('EditVital — vital_id only', () {
      final a = EditVitalAction(roleId: 2, vitalId: 'V-2');
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 2, 'vital_id': 'V-2'});
    });

    test('DeleteVital — minimal', () {
      final a = DeleteVitalAction(roleId: 1, vitalId: 'V-1');
      final d = a.describe();
      expect(d['kind'], 'DeleteVital');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 1, 'vital_id': 'V-1'});
    });

    // -------------------------------------------------------------------------
    // CRUD Record Actions
    // -------------------------------------------------------------------------

    test('CreateRecord — all params', () {
      final a = CreateRecordAction(
        roleId: 1,
        patientId: 'P-1',
        recordType: 'diagnosis',
        recordId: 'R-1',
        recordData: 'test data',
        severity: 'high',
        status: 'active',
      );
      final d = a.describe();
      expect(d['kind'], 'CreateRecord');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['patient_id'], 'P-1');
      expect(p['record_type'], 'diagnosis');
      expect(p['record_id'], 'R-1');
      expect(p['record_data'], 'test data');
      expect(p['severity'], 'high');
      expect(p['status'], 'active');
    });

    test('CreateRecord — required params only', () {
      final a = CreateRecordAction(
        roleId: 2,
        patientId: 'P-2',
        recordType: 'lab',
      );
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 2);
      expect(p['patient_id'], 'P-2');
      expect(p['record_type'], 'lab');
      expect(p.containsKey('record_id'), isFalse);
      expect(p.containsKey('record_data'), isFalse);
      expect(p.containsKey('severity'), isFalse);
      expect(p.containsKey('status'), isFalse);
    });

    test('EditRecord — all params', () {
      final a = EditRecordAction(
        roleId: 1,
        recordId: 'R-1',
        recordType: 'diagnosis',
        recordData: 'updated data',
        severity: 'low',
        status: 'resolved',
      );
      final d = a.describe();
      expect(d['kind'], 'EditRecord');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['record_id'], 'R-1');
      expect(p['record_type'], 'diagnosis');
      expect(p['record_data'], 'updated data');
      expect(p['severity'], 'low');
      expect(p['status'], 'resolved');
    });

    test('EditRecord — record_id only', () {
      final a = EditRecordAction(roleId: 2, recordId: 'R-2');
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 2, 'record_id': 'R-2'});
    });

    test('DeleteRecord — minimal', () {
      final a = DeleteRecordAction(roleId: 1, recordId: 'R-1');
      final d = a.describe();
      expect(d['kind'], 'DeleteRecord');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 1, 'record_id': 'R-1'});
    });

    // -------------------------------------------------------------------------
    // Sync Actions
    // -------------------------------------------------------------------------

    test('ForceFlush — with maxWait', () {
      final a = ForceFlushAction(
        roleId: 1,
        maxWait: const Duration(seconds: 5),
      );
      final d = a.describe();
      expect(d['kind'], 'ForceFlush');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['max_wait_ms'], 5000);
    });

    test('ForceFlush — without maxWait', () {
      final a = ForceFlushAction(roleId: 2);
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 2});
    });

    test('ForceDigest — with maxWait', () {
      final a = ForceDigestAction(
        roleId: 1,
        maxWait: const Duration(milliseconds: 2500),
      );
      final d = a.describe();
      expect(d['kind'], 'ForceDigest');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['max_wait_ms'], 2500);
    });

    test('ForceDigest — without maxWait', () {
      final a = ForceDigestAction(roleId: 2);
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 2});
    });

    test('WaitForConvergence — required timeout', () {
      final a = WaitForConvergenceAction(
        roleId: 1,
        timeout: const Duration(seconds: 10),
      );
      final d = a.describe();
      expect(d['kind'], 'WaitForConvergence');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['timeout_ms'], 10000);
    });

    // -------------------------------------------------------------------------
    // Fault Injection Actions
    // -------------------------------------------------------------------------

    test('InjectDrop — all params', () {
      final a = InjectDropAction(
        roleId: 1,
        rate: 0.5,
        duration: const Duration(seconds: 3),
        scope: 'data_update',
      );
      final d = a.describe();
      expect(d['kind'], 'InjectDrop');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['rate'], 0.5);
      expect(p['duration_ms'], 3000);
      expect(p['scope'], 'data_update');
    });

    test('InjectDrop — rate only', () {
      final a = InjectDropAction(roleId: 2, rate: 0.25);
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 2);
      expect(p['rate'], 0.25);
      expect(p.containsKey('duration_ms'), isFalse);
      expect(p.containsKey('scope'), isFalse);
    });

    test('InjectLatency — all params', () {
      final a = InjectLatencyAction(
        roleId: 1,
        rangeMs: (100, 500),
        duration: const Duration(seconds: 4),
        scope: 'digest',
      );
      final d = a.describe();
      expect(d['kind'], 'InjectLatency');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['range_ms'], [100, 500]);
      expect(p['duration_ms'], 4000);
      expect(p['scope'], 'digest');
    });

    test('InjectLatency — range_ms only', () {
      final a = InjectLatencyAction(
        roleId: 2,
        rangeMs: (50, 200),
      );
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 2);
      expect(p['range_ms'], [50, 200]);
      expect(p.containsKey('duration_ms'), isFalse);
      expect(p.containsKey('scope'), isFalse);
    });

    test('Partition — group_a and group_b are lists of role ids', () {
      final a = PartitionAction(
        roleId: 1,
        groupA: [1, 2],
        groupB: [3, 4],
      );
      final d = a.describe();
      expect(d['kind'], 'Partition');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['group_a'], [1, 2]);
      expect(p['group_b'], [3, 4]);
    });

    test('Partition — single-role groups', () {
      final a = PartitionAction(
        roleId: 1,
        groupA: [1],
        groupB: [2],
      );
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['group_a'], [1]);
      expect(p['group_b'], [2]);
    });

    test('HealPartition — only role_id', () {
      final a = HealPartitionAction(roleId: 1);
      final d = a.describe();
      expect(d['kind'], 'HealPartition');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p, {'role_id': 1});
    });

    // -------------------------------------------------------------------------
    // Time Control Actions
    // -------------------------------------------------------------------------

    test('AdvanceTime — delta in milliseconds', () {
      final a = AdvanceTimeAction(
        roleId: 1,
        delta: const Duration(milliseconds: 1500),
      );
      final d = a.describe();
      expect(d['kind'], 'AdvanceTime');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['delta_ms'], 1500);
    });

    test('AdvanceTime — delta in seconds', () {
      final a = AdvanceTimeAction(
        roleId: 2,
        delta: const Duration(seconds: 5),
      );
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 2);
      expect(p['delta_ms'], 5000);
    });

    test('WaitFor — duration required', () {
      final a = WaitForAction(
        roleId: 1,
        duration: const Duration(seconds: 2),
      );
      final d = a.describe();
      expect(d['kind'], 'WaitFor');
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 1);
      expect(p['duration_ms'], 2000);
    });

    test('WaitFor — short duration in ms', () {
      final a = WaitForAction(
        roleId: 2,
        duration: const Duration(milliseconds: 500),
      );
      final d = a.describe();
      final p = (d['params']! as Map).cast<String, Object?>();
      expect(p['role_id'], 2);
      expect(p['duration_ms'], 500);
    });

    test('isFault true for fault actions, false for others', () {
      expect(InjectDropAction(roleId: 1, rate: 0.1).isFault, isTrue);
      expect(InjectLatencyAction(roleId: 1, rangeMs: (50, 150)).isFault, isTrue);
      expect(PartitionAction(roleId: 1, groupA: [1], groupB: [2]).isFault, isTrue);
      expect(HealPartitionAction(roleId: 1).isFault, isTrue);
      expect(CreatePatientAction(roleId: 1).isFault, isFalse);
      expect(ForceFlushAction(roleId: 1).isFault, isFalse);
      expect(ResolveConflictAction(
        roleId: 1, tableName: 'patient', rowId: 'P-1', winningBranchId: 'B-2',
      ).isFault, isFalse);
    });

    test('isSeed true for Create* CRUD actions, false for Edit/Delete', () {
      expect(CreatePatientAction(roleId: 1).isSeed, isTrue);
      expect(CreateVitalAction(roleId: 1, patientId: 'P-1').isSeed, isTrue);
      expect(CreateRecordAction(roleId: 1, patientId: 'P-1', recordType: 'note').isSeed, isTrue);
      expect(EditPatientAction(roleId: 1, patientId: 'P-1').isSeed, isFalse);
      expect(DeletePatientAction(roleId: 1, patientId: 'P-1').isSeed, isFalse);
      expect(ForceDigestAction(roleId: 1).isSeed, isFalse);
      expect(InjectDropAction(roleId: 1, rate: 0.1).isSeed, isFalse);
    });
  });
}
