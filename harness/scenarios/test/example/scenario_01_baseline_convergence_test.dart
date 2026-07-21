/// Integration-style test for `example/01-baseline-convergence.dart`.
///
/// Verifies that:
///   * the scenario builds without throwing;
///   * both roles are declared;
///   * every documented step is recorded with the right T-anchor and
///     the right number of parallel actions;
///   * 4 expectations are registered (the headline assertion four-pack);
///   * driving the scenario through `ScenarioRunner` with a mock
///     RoleRuntime fires every action exactly once in offset order.
///
/// We deliberately do NOT evaluate the assertions — there is no live
/// SQLite event stream, so passing/failing them is meaningless.
library;

import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

import '../../example/01-baseline-convergence.dart';

class _RecordingRuntime implements RoleRuntime {
  _RecordingRuntime(this.roleId, this.log);
  @override
  final int roleId;
  final List<String> log;

  void _record(String name) => log.add('$name@$roleId');

  @override
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) async =>
      _record('createPatient');

  @override
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) async =>
      _record('editPatient');

  @override
  Future<void> deletePatient(String patientId) async =>
      _record('deletePatient');

  @override
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async =>
      _record('createVital');

  @override
  Future<void> editVital(
    String vitalId, {
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) async =>
      _record('editVital');

  @override
  Future<void> deleteVital(String vitalId) async => _record('deleteVital');

  @override
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) async =>
      _record('createRecord');

  @override
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) async =>
      _record('editRecord');

  @override
  Future<void> deleteRecord(String recordId) async => _record('deleteRecord');

  @override
  Future<void> forceFlush({Duration? maxWait}) async => _record('forceFlush');

  @override
  Future<void> forceDigest({Duration? maxWait}) async => _record('forceDigest');

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) async =>
      _record('waitForConvergence');

  @override
  Future<void> injectDrop(
    double rate, {
    Duration? duration,
    String? scope,
  }) async =>
      _record('injectDrop');

  @override
  Future<void> injectLatency(
    (int, int) rangeMs, {
    Duration? duration,
    String? scope,
  }) async =>
      _record('injectLatency');

  @override
  Future<void> partition(List<int> groupA, List<int> groupB) async =>
      _record('partition');

  @override
  Future<void> healPartition() async => _record('healPartition');

  @override
  Future<void> resolveConflict(
    String tableName,
    String rowId,
    String winningBranchId,
  ) async =>
      throw UnimplementedError();

  @override
  Future<void> advanceTime(Duration d) async => _record('advanceTime');
}

void main() {
  test('01-baseline-convergence builds and dispatches in order', () {
    final built = baselineConvergence();
    expect(built.name, 'baseline-convergence');
    expect(built.roles, hasLength(2));
    expect(built.roles[1]!.site, 'A');
    expect(built.roles[2]!.site, 'B');
    // Steps: 1 seed (T+0) + 2 timed = 3 total.
    expect(built.steps, hasLength(3));
    expect(built.expectations, hasLength(4));
    final names = built.expectations.map((a) => a.name).toList();
    expect(names, contains('converges_within'));
    expect(names, contains('all_roles_agree(patient)'));
    expect(names, anyElement(startsWith('end_to_end_latency_p99')));
    expect(names, contains('no_lamport_regressions'));

    fakeAsync((fa) {
      final log = <String>[];
      ScenarioRunner(
        scenario: built,
        anchorWallTimeMs: 0,
        roleRuntime: (id) => _RecordingRuntime(id, log),
        now: () => fa.elapsed.inMilliseconds,
      ).start();
      fa.elapse(const Duration(seconds: 15));

      // Expected total action count:
      //   T+0 seed: 1 (createPatient r1)
      //   T+5s    : 1 (editPatient r1)
      //   T+10s   : 1 (createPatient r2)
      expect(log, hasLength(3));
      expect(log[0], 'createPatient@1');
      expect(log[1], 'editPatient@1');
      expect(log[2], 'createPatient@2');
    });
  });
}
