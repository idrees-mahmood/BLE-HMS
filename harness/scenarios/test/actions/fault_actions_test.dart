import 'package:harness_scenarios/src/actions/fault_actions.dart';
import 'package:harness_scenarios/src/runtime/role_runtime.dart';
import 'package:test/test.dart';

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
  Future<void> injectDrop(
    double rate, {
    Duration? duration,
    String? scope,
  }) async {
    calls.add(_Call('injectDrop', <String, Object?>{
      'rate': rate,
      'duration': duration,
      'scope': scope,
    }));
  }

  @override
  Future<void> injectLatency(
    (int, int) rangeMs, {
    Duration? duration,
    String? scope,
  }) async {
    calls.add(_Call('injectLatency', <String, Object?>{
      'rangeMs': rangeMs,
      'duration': duration,
      'scope': scope,
    }));
  }

  @override
  Future<void> partition(List<int> groupA, List<int> groupB) async {
    calls.add(_Call('partition', <String, Object?>{
      'groupA': groupA,
      'groupB': groupB,
    }));
  }

  @override
  Future<void> healPartition() async {
    calls.add(_Call('healPartition', <String, Object?>{}));
  }

  // Unused surface — every other method throws so accidental fan-out
  // shows up as a test failure rather than silent passing.
  @override
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> deletePatient(String patientId) async =>
      throw UnimplementedError();

  @override
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> editVital(
    String vitalId, {
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> deleteVital(String vitalId) async =>
      throw UnimplementedError();

  @override
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) async =>
      throw UnimplementedError();

  @override
  Future<void> deleteRecord(String recordId) async =>
      throw UnimplementedError();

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
  Future<void> resolveConflict(
    String tableName,
    String rowId,
    String winningBranchId,
  ) async =>
      throw UnimplementedError();

  @override
  Future<void> advanceTime(Duration d) async => throw UnimplementedError();
}

void main() {
  group('Fault-injection actions', () {
    group('InjectDropAction', () {
      test('execute forwards rate, duration, and scope to runtime.injectDrop',
          () async {
        final runtime = _MockRoleRuntime(1);
        const action = InjectDropAction(
          roleId: 1,
          rate: 0.25,
          duration: Duration(seconds: 10),
          scope: 'data_update',
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'injectDrop');
        expect(runtime.calls.single.args, <String, Object?>{
          'rate': 0.25,
          'duration': const Duration(seconds: 10),
          'scope': 'data_update',
        });
      });

      test('execute forwards null duration and scope when omitted',
          () async {
        final runtime = _MockRoleRuntime(2);
        const action = InjectDropAction(roleId: 2, rate: 1.0);

        await action.execute(runtime);

        expect(runtime.calls.single.args, <String, Object?>{
          'rate': 1.0,
          'duration': null,
          'scope': null,
        });
      });

      test('execute does not invoke any other fault method', () async {
        final runtime = _MockRoleRuntime(3);
        const action = InjectDropAction(roleId: 3, rate: 0.1);

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['injectDrop']);
      });
    });

    group('InjectLatencyAction', () {
      test('execute forwards rangeMs, duration, and scope to '
          'runtime.injectLatency', () async {
        final runtime = _MockRoleRuntime(1);
        const action = InjectLatencyAction(
          roleId: 1,
          rangeMs: (50, 200),
          duration: Duration(seconds: 5),
          scope: 'digest',
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'injectLatency');
        expect(runtime.calls.single.args, <String, Object?>{
          'rangeMs': (50, 200),
          'duration': const Duration(seconds: 5),
          'scope': 'digest',
        });
      });

      test('execute forwards null duration and scope when omitted',
          () async {
        final runtime = _MockRoleRuntime(2);
        const action = InjectLatencyAction(
          roleId: 2,
          rangeMs: (10, 30),
        );

        await action.execute(runtime);

        expect(runtime.calls.single.args, <String, Object?>{
          'rangeMs': (10, 30),
          'duration': null,
          'scope': null,
        });
      });

      test('execute does not invoke any other fault method', () async {
        final runtime = _MockRoleRuntime(3);
        const action = InjectLatencyAction(
          roleId: 3,
          rangeMs: (1, 2),
        );

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['injectLatency']);
      });
    });

    group('PartitionAction', () {
      test('execute forwards groupA and groupB to runtime.partition',
          () async {
        final runtime = _MockRoleRuntime(1);
        const action = PartitionAction(
          roleId: 1,
          groupA: [1, 2],
          groupB: [3, 4],
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'partition');
        expect(runtime.calls.single.args, <String, Object?>{
          'groupA': [1, 2],
          'groupB': [3, 4],
        });
      });

      test('groups are passed through verbatim regardless of size',
          () async {
        final runtime = _MockRoleRuntime(1);
        const a1 = PartitionAction(
          roleId: 1,
          groupA: [1],
          groupB: [2, 3, 4, 5],
        );
        const a2 = PartitionAction(
          roleId: 1,
          groupA: [10, 20, 30],
          groupB: [40],
        );

        await a1.execute(runtime);
        await a2.execute(runtime);

        expect(runtime.calls.map((c) => c.args).toList(),
            <Map<String, Object?>>[
              <String, Object?>{
                'groupA': [1],
                'groupB': [2, 3, 4, 5],
              },
              <String, Object?>{
                'groupA': [10, 20, 30],
                'groupB': [40],
              },
            ]);
      });

      test('execute does not invoke healPartition or any inject method',
          () async {
        final runtime = _MockRoleRuntime(7);
        const action = PartitionAction(
          roleId: 7,
          groupA: [1],
          groupB: [2],
        );

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['partition']);
      });
    });

    group('HealPartitionAction', () {
      test('execute invokes runtime.healPartition with no args', () async {
        final runtime = _MockRoleRuntime(1);
        const action = HealPartitionAction(roleId: 1);

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'healPartition');
        expect(runtime.calls.single.args, isEmpty);
      });

      test('multiple heals fan out to multiple runtime calls', () async {
        final runtime = _MockRoleRuntime(1);
        const action = HealPartitionAction(roleId: 1);

        await action.execute(runtime);
        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['healPartition', 'healPartition']);
      });

      test('execute does not invoke partition or any inject method',
          () async {
        final runtime = _MockRoleRuntime(9);
        const action = HealPartitionAction(roleId: 9);

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['healPartition']);
      });
    });
  });
}
