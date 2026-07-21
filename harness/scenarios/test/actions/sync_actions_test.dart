import 'package:harness_scenarios/src/actions/sync_actions.dart';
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
  Future<void> forceFlush({Duration? maxWait}) async {
    calls.add(_Call('forceFlush', <String, Object?>{'maxWait': maxWait}));
  }

  @override
  Future<void> forceDigest({Duration? maxWait}) async {
    calls.add(_Call('forceDigest', <String, Object?>{'maxWait': maxWait}));
  }

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) async {
    calls.add(_Call('crossRoleWaitForConvergence',
        <String, Object?>{'timeout': timeout}));
  }

  // CRUD surface is unused by these sync tests.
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
  group('Sync-control actions', () {
    group('ForceFlushAction', () {
      test('execute forwards maxWait to runtime.forceFlush', () async {
        final runtime = _MockRoleRuntime(1);
        const action = ForceFlushAction(
          roleId: 1,
          maxWait: Duration(seconds: 2),
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'forceFlush');
        expect(runtime.calls.single.args,
            <String, Object?>{'maxWait': const Duration(seconds: 2)});
      });

      test('execute forwards null maxWait when scenario omitted it',
          () async {
        final runtime = _MockRoleRuntime(2);
        const action = ForceFlushAction(roleId: 2);

        await action.execute(runtime);

        expect(runtime.calls.single.args,
            <String, Object?>{'maxWait': null});
      });

      test('execute does not invoke any other sync method', () async {
        final runtime = _MockRoleRuntime(3);
        const action = ForceFlushAction(roleId: 3);

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['forceFlush']);
      });
    });

    group('ForceDigestAction', () {
      test('execute forwards maxWait to runtime.forceDigest', () async {
        final runtime = _MockRoleRuntime(1);
        const action = ForceDigestAction(
          roleId: 1,
          maxWait: Duration(seconds: 1),
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'forceDigest');
        expect(runtime.calls.single.args,
            <String, Object?>{'maxWait': const Duration(seconds: 1)});
      });

      test('execute forwards null maxWait when scenario omitted it',
          () async {
        final runtime = _MockRoleRuntime(2);
        const action = ForceDigestAction(roleId: 2);

        await action.execute(runtime);

        expect(runtime.calls.single.args,
            <String, Object?>{'maxWait': null});
      });

      test('execute does not invoke forceFlush or waitForConvergence',
          () async {
        final runtime = _MockRoleRuntime(3);
        const action = ForceDigestAction(roleId: 3);

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['forceDigest']);
      });
    });

    group('WaitForConvergenceAction', () {
      test('execute routes to runtime.crossRoleWaitForConvergence with '
          'the supplied timeout', () async {
        final runtime = _MockRoleRuntime(1);
        const action = WaitForConvergenceAction(
          roleId: 1,
          timeout: Duration(seconds: 30),
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'crossRoleWaitForConvergence');
        expect(runtime.calls.single.args,
            <String, Object?>{'timeout': const Duration(seconds: 30)});
      });

      test('different timeouts surface verbatim on the runtime', () async {
        final runtime = _MockRoleRuntime(1);
        const a1 = WaitForConvergenceAction(
          roleId: 1,
          timeout: Duration(seconds: 5),
        );
        const a2 = WaitForConvergenceAction(
          roleId: 1,
          timeout: Duration(minutes: 2),
        );

        await a1.execute(runtime);
        await a2.execute(runtime);

        expect(runtime.calls.map((c) => c.args['timeout']).toList(), <Duration>[
          const Duration(seconds: 5),
          const Duration(minutes: 2),
        ]);
      });

      test('execute does not invoke forceFlush or forceDigest', () async {
        final runtime = _MockRoleRuntime(7);
        const action = WaitForConvergenceAction(
          roleId: 7,
          timeout: Duration(seconds: 1),
        );

        await action.execute(runtime);

        expect(runtime.calls.map((c) => c.method).toList(),
            <String>['crossRoleWaitForConvergence']);
      });
    });
  });
}
