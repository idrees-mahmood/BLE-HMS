import 'package:harness_scenarios/src/actions/time_actions.dart';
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
  Future<void> resolveConflict(
    String tableName,
    String rowId,
    String winningBranchId,
  ) async =>
      throw UnimplementedError();

  @override
  Future<void> advanceTime(Duration d) async {
    calls.add(_Call('advanceTime', <String, Object?>{'d': d}));
  }

  // The rest of the surface throws — these tests should never call it.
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
}

void main() {
  group('Time-control actions', () {
    group('AdvanceTimeAction', () {
      test('execute forwards delta to runtime.advanceTime', () async {
        final runtime = _MockRoleRuntime(1);
        const action = AdvanceTimeAction(
          roleId: 1,
          delta: Duration(seconds: 30),
        );

        await action.execute(runtime);

        expect(runtime.calls.single.method, 'advanceTime');
        expect(runtime.calls.single.args,
            <String, Object?>{'d': const Duration(seconds: 30)});
      });

      test('different deltas surface verbatim on the runtime', () async {
        final runtime = _MockRoleRuntime(1);
        const a1 = AdvanceTimeAction(
          roleId: 1,
          delta: Duration(milliseconds: 250),
        );
        const a2 = AdvanceTimeAction(
          roleId: 1,
          delta: Duration(minutes: 5),
        );

        await a1.execute(runtime);
        await a2.execute(runtime);

        expect(runtime.calls.map((c) => c.args['d']).toList(), <Duration>[
          const Duration(milliseconds: 250),
          const Duration(minutes: 5),
        ]);
      });
    });

    group('WaitForAction', () {
      test('execute resolves only after roughly `duration` elapses',
          () async {
        final runtime = _MockRoleRuntime(1);
        const action = WaitForAction(
          roleId: 1,
          duration: Duration(milliseconds: 50),
        );

        final sw = Stopwatch()..start();
        await action.execute(runtime);
        sw.stop();

        // Allow generous slack on overloaded CI.
        expect(sw.elapsedMilliseconds, greaterThanOrEqualTo(40));
        // The action is pure timing — no runtime methods should fire.
        expect(runtime.calls, isEmpty);
      });

      test('execute does not invoke advanceTime even though the action '
          'targets the same role', () async {
        final runtime = _MockRoleRuntime(2);
        const action = WaitForAction(
          roleId: 2,
          duration: Duration.zero,
        );

        await action.execute(runtime);

        expect(runtime.calls, isEmpty);
      });
    });
  });
}
