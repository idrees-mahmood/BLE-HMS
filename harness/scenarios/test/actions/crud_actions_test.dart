import 'package:harness_scenarios/src/actions/crud_actions.dart';
import 'package:harness_scenarios/src/runtime/role_runtime.dart';
import 'package:test/test.dart';

/// Records every CRUD method invocation for inspection by tests.
///
/// `RoleAction.execute` returns `Future<void>` — `_MockRoleRuntime`
/// captures the args (and method name) into a flat list of calls so
/// tests can assert on what the action forwarded.
class _Call {
  _Call(this.method, this.args);
  final String method;
  final Map<String, Object?> args;

  @override
  String toString() => '$method($args)';
}

class _MockRoleRuntime implements RoleRuntime {
  _MockRoleRuntime(this.roleId);

  @override
  final int roleId;

  final List<_Call> calls = <_Call>[];

  @override
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) async {
    calls.add(_Call('createPatient', <String, Object?>{
      'patientId': patientId,
      'firstName': firstName,
      'lastName': lastName,
      'gender': gender,
      'ward': ward,
    }));
  }

  @override
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) async {
    calls.add(_Call('editPatient', <String, Object?>{
      'patientId': patientId,
      'firstName': firstName,
      'lastName': lastName,
    }));
  }

  @override
  Future<void> deletePatient(String patientId) async {
    calls.add(_Call('deletePatient', <String, Object?>{
      'patientId': patientId,
    }));
  }

  @override
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async {
    calls.add(_Call('createVital', <String, Object?>{
      'patientId': patientId,
      'vitalId': vitalId,
      'temperature': temperature,
      'heartRate': heartRate,
      'systolicBp': systolicBp,
      'diastolicBp': diastolicBp,
    }));
  }

  @override
  Future<void> editVital(
    String vitalId, {
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async {
    calls.add(_Call('editVital', <String, Object?>{
      'vitalId': vitalId,
      'temperature': temperature,
      'heartRate': heartRate,
      'systolicBp': systolicBp,
      'diastolicBp': diastolicBp,
    }));
  }

  @override
  Future<void> deleteVital(String vitalId) async {
    calls.add(_Call('deleteVital', <String, Object?>{
      'vitalId': vitalId,
    }));
  }

  @override
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) async {
    calls.add(_Call('createRecord', <String, Object?>{
      'patientId': patientId,
      'recordType': recordType,
      'recordId': recordId,
      'recordData': recordData,
      'severity': severity,
      'status': status,
    }));
  }

  @override
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) async {
    calls.add(_Call('editRecord', <String, Object?>{
      'recordId': recordId,
      'recordType': recordType,
      'recordData': recordData,
      'severity': severity,
      'status': status,
    }));
  }

  @override
  Future<void> deleteRecord(String recordId) async {
    calls.add(_Call('deleteRecord', <String, Object?>{
      'recordId': recordId,
    }));
  }

  // ResolveConflictAction surface — overridden to record into the call
  // log so we can assert arg forwarding from the action.
  @override
  Future<void> resolveConflict(
    String tableName,
    String rowId,
    String winningBranchId,
  ) async {
    calls.add(_Call('resolveConflict', <String, Object?>{
      'tableName': tableName,
      'rowId': rowId,
      'winningBranchId': winningBranchId,
    }));
  }

  // Sync-control surface is unused by these CRUD tests.
  @override
  Future<void> forceFlush({Duration? maxWait}) async =>
      throw UnimplementedError();

  @override
  Future<void> forceDigest({Duration? maxWait}) async =>
      throw UnimplementedError();

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) async =>
      throw UnimplementedError();

  @override
  Future<void> injectDrop(
    double rate, {
    Duration? duration,
    String? scope,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> injectLatency(
    (int, int) rangeMs, {
    Duration? duration,
    String? scope,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> partition(List<int> groupA, List<int> groupB) async =>
      throw UnimplementedError();

  @override
  Future<void> healPartition() async => throw UnimplementedError();

  @override
  Future<void> advanceTime(Duration d) async => throw UnimplementedError();
}

void main() {
  group('Patient CRUD actions', () {
    group('CreatePatientAction', () {
      test('execute forwards every captured field to runtime.createPatient',
          () async {
        final runtime = _MockRoleRuntime(1);
        const action = CreatePatientAction(
          roleId: 1,
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'Smith',
          gender: 'F',
          ward: 'A',
        );

        await action.execute(runtime);

        expect(runtime.calls, hasLength(1));
        expect(runtime.calls.single.method, 'createPatient');
        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': 'P1',
          'firstName': 'Alice',
          'lastName': 'Smith',
          'gender': 'F',
          'ward': 'A',
        });
      });

      test('execute forwards null fields when scenario omitted them', () async {
        final runtime = _MockRoleRuntime(2);
        const action = CreatePatientAction(roleId: 2);

        await action.execute(runtime);

        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': null,
          'firstName': null,
          'lastName': null,
          'gender': null,
          'ward': null,
        });
      });

      test('execute does not invoke any other repo method', () async {
        final runtime = _MockRoleRuntime(3);
        const action = CreatePatientAction(roleId: 3, firstName: 'Bob');

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['createPatient']);
      });
    });

    group('EditPatientAction', () {
      test('execute forwards patientId + provided fields', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditPatientAction(
          roleId: 1,
          patientId: 'P1',
          firstName: 'Alice2',
          lastName: 'Smith2',
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'editPatient');
        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': 'P1',
          'firstName': 'Alice2',
          'lastName': 'Smith2',
        });
      });

      test('execute leaves untouched fields null', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditPatientAction(
          roleId: 1,
          patientId: 'P1',
          firstName: 'OnlyFirst',
        );

        await action.execute(runtime);

        expect(runtime.calls.single.args['firstName'], 'OnlyFirst');
        expect(runtime.calls.single.args['lastName'], isNull);
      });

      test('execute does not invoke createPatient or deletePatient', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditPatientAction(roleId: 1, patientId: 'P1');

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['editPatient']);
      });
    });

    group('DeletePatientAction', () {
      test('execute forwards patientId to runtime.deletePatient', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeletePatientAction(roleId: 1, patientId: 'P1');

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'deletePatient');
        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': 'P1',
        });
      });

      test('execute is a single-shot — exactly one call recorded', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeletePatientAction(roleId: 1, patientId: 'P9');

        await action.execute(runtime);

        expect(runtime.calls, hasLength(1));
      });

      test('execute does not invoke createPatient or editPatient', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeletePatientAction(roleId: 1, patientId: 'P9');

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['deletePatient']);
      });
    });
  });

  group('Vital_signs CRUD actions', () {
    group('CreateVitalAction', () {
      test('execute forwards every captured field to runtime.createVital',
          () async {
        final runtime = _MockRoleRuntime(1);
        const action = CreateVitalAction(
          roleId: 1,
          patientId: 'P1',
          vitalId: 'V1',
          temperature: 37.2,
          heartRate: 72,
          systolicBp: 120,
          diastolicBp: 80,
        );

        await action.execute(runtime);

        expect(runtime.calls, hasLength(1));
        expect(runtime.calls.single.method, 'createVital');
        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': 'P1',
          'vitalId': 'V1',
          'temperature': 37.2,
          'heartRate': 72,
          'systolicBp': 120,
          'diastolicBp': 80,
        });
      });

      test('execute forwards null measurements when scenario omitted them',
          () async {
        final runtime = _MockRoleRuntime(2);
        const action = CreateVitalAction(roleId: 2, patientId: 'P9');

        await action.execute(runtime);

        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': 'P9',
          'vitalId': null,
          'temperature': null,
          'heartRate': null,
          'systolicBp': null,
          'diastolicBp': null,
        });
      });

      test('execute does not invoke any other repo method', () async {
        final runtime = _MockRoleRuntime(3);
        const action = CreateVitalAction(roleId: 3, patientId: 'P1');

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['createVital']);
      });
    });

    group('EditVitalAction', () {
      test('execute forwards vitalId + provided fields', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditVitalAction(
          roleId: 1,
          vitalId: 'V1',
          temperature: 38.5,
          heartRate: 90,
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'editVital');
        expect(runtime.calls.single.args, <String, Object?>{
          'vitalId': 'V1',
          'temperature': 38.5,
          'heartRate': 90,
          'systolicBp': null,
          'diastolicBp': null,
        });
      });

      test('execute leaves untouched fields null', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditVitalAction(
          roleId: 1,
          vitalId: 'V1',
          temperature: 37.0,
        );

        await action.execute(runtime);

        expect(runtime.calls.single.args['temperature'], 37.0);
        expect(runtime.calls.single.args['heartRate'], isNull);
        expect(runtime.calls.single.args['systolicBp'], isNull);
        expect(runtime.calls.single.args['diastolicBp'], isNull);
      });

      test('execute does not invoke createVital or deleteVital', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditVitalAction(roleId: 1, vitalId: 'V1');

        await action.execute(runtime);

        expect(
            runtime.calls.map((c) => c.method).toList(), <String>['editVital']);
      });
    });

    group('DeleteVitalAction', () {
      test('execute forwards vitalId to runtime.deleteVital', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeleteVitalAction(roleId: 1, vitalId: 'V1');

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'deleteVital');
        expect(runtime.calls.single.args, <String, Object?>{
          'vitalId': 'V1',
        });
      });

      test('execute is a single-shot — exactly one call recorded', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeleteVitalAction(roleId: 1, vitalId: 'V42');

        await action.execute(runtime);

        expect(runtime.calls, hasLength(1));
      });

      test('execute does not invoke createVital or editVital', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeleteVitalAction(roleId: 1, vitalId: 'V42');

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['deleteVital']);
      });
    });
  });

  group('Medical_records CRUD actions', () {
    group('CreateRecordAction', () {
      test('execute forwards every captured field to runtime.createRecord',
          () async {
        final runtime = _MockRoleRuntime(1);
        const action = CreateRecordAction(
          roleId: 1,
          patientId: 'P1',
          recordType: 'note',
          recordId: 'R1',
          recordData: 'Initial assessment',
          severity: 'low',
          status: 'open',
        );

        await action.execute(runtime);

        expect(runtime.calls, hasLength(1));
        expect(runtime.calls.single.method, 'createRecord');
        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': 'P1',
          'recordType': 'note',
          'recordId': 'R1',
          'recordData': 'Initial assessment',
          'severity': 'low',
          'status': 'open',
        });
      });

      test('execute forwards null optional fields when omitted', () async {
        final runtime = _MockRoleRuntime(2);
        const action = CreateRecordAction(
          roleId: 2,
          patientId: 'P9',
          recordType: 'observation',
        );

        await action.execute(runtime);

        expect(runtime.calls.single.args, <String, Object?>{
          'patientId': 'P9',
          'recordType': 'observation',
          'recordId': null,
          'recordData': null,
          'severity': null,
          'status': null,
        });
      });

      test('execute does not invoke any other repo method', () async {
        final runtime = _MockRoleRuntime(3);
        const action = CreateRecordAction(
          roleId: 3,
          patientId: 'P1',
          recordType: 'note',
        );

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['createRecord']);
      });
    });

    group('EditRecordAction', () {
      test('execute forwards recordId + provided fields', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditRecordAction(
          roleId: 1,
          recordId: 'R1',
          recordData: 'Updated body',
          status: 'closed',
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'editRecord');
        expect(runtime.calls.single.args, <String, Object?>{
          'recordId': 'R1',
          'recordType': null,
          'recordData': 'Updated body',
          'severity': null,
          'status': 'closed',
        });
      });

      test('execute leaves untouched fields null', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditRecordAction(
          roleId: 1,
          recordId: 'R1',
          severity: 'high',
        );

        await action.execute(runtime);

        expect(runtime.calls.single.args['severity'], 'high');
        expect(runtime.calls.single.args['recordType'], isNull);
        expect(runtime.calls.single.args['recordData'], isNull);
        expect(runtime.calls.single.args['status'], isNull);
      });

      test('execute does not invoke createRecord or deleteRecord', () async {
        final runtime = _MockRoleRuntime(1);
        const action = EditRecordAction(roleId: 1, recordId: 'R1');

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['editRecord']);
      });
    });

    group('DeleteRecordAction', () {
      test('execute forwards recordId to runtime.deleteRecord', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeleteRecordAction(roleId: 1, recordId: 'R1');

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'deleteRecord');
        expect(runtime.calls.single.args, <String, Object?>{
          'recordId': 'R1',
        });
      });

      test('execute is a single-shot — exactly one call recorded', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeleteRecordAction(roleId: 1, recordId: 'R42');

        await action.execute(runtime);

        expect(runtime.calls, hasLength(1));
      });

      test('execute does not invoke createRecord or editRecord', () async {
        final runtime = _MockRoleRuntime(1);
        const action = DeleteRecordAction(roleId: 1, recordId: 'R42');

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['deleteRecord']);
      });
    });
  });

  // ───────────────────────────────────────────────────────────────────
  // ResolveConflictAction
  //
  // The one action added beyond the existing 18-action vocabulary, to
  // cover field-level conflict resolution from scenarios + the
  // operator action channel.
  // ───────────────────────────────────────────────────────────────────

  group('ResolveConflictAction', () {
    test('execute forwards (tableName, rowId, winningBranchId) to runtime',
        () async {
      final runtime = _MockRoleRuntime(1);
      const action = ResolveConflictAction(
        roleId: 1,
        tableName: 'patients',
        rowId: 'P-abc',
        winningBranchId: 'branch-42',
      );

      await action.execute(runtime);

      expect(runtime.calls, hasLength(1));
      expect(runtime.calls.single.method, 'resolveConflict');
      expect(runtime.calls.single.args, <String, Object?>{
        'tableName': 'patients',
        'rowId': 'P-abc',
        'winningBranchId': 'branch-42',
      });
    });

    test('execute works for medical_records table too', () async {
      final runtime = _MockRoleRuntime(2);
      const action = ResolveConflictAction(
        roleId: 2,
        tableName: 'medical_records',
        rowId: 'R-xyz',
        winningBranchId: 'branch-1',
      );

      await action.execute(runtime);

      expect(runtime.calls.single.args['tableName'], 'medical_records');
      expect(runtime.calls.single.args['rowId'], 'R-xyz');
    });

    test('execute is a single-shot — exactly one resolveConflict call',
        () async {
      final runtime = _MockRoleRuntime(1);
      const action = ResolveConflictAction(
        roleId: 1,
        tableName: 'patients',
        rowId: 'P1',
        winningBranchId: 'b1',
      );

      await action.execute(runtime);

      expect(runtime.calls, hasLength(1));
      expect(runtime.calls.single.method, 'resolveConflict');
    });

    test('execute does not invoke any CRUD method', () async {
      final runtime = _MockRoleRuntime(1);
      const action = ResolveConflictAction(
        roleId: 1,
        tableName: 'patients',
        rowId: 'P1',
        winningBranchId: 'b1',
      );

      await action.execute(runtime);

      // Sanity guard: the resolve path is its own runtime method and
      // must not be implemented in terms of editPatient / editRecord
      // (which would bypass the ConflictResolutionService's sentinel-
      // hashing logic).
      expect(
        runtime.calls.where((c) => c.method != 'resolveConflict'),
        isEmpty,
      );
    });
  });
}
