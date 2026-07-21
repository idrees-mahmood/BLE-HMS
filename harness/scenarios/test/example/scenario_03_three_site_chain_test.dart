/// Integration-style test for `example/03-three-site-chain.dart`.
///
/// Verifies that:
///   * the scenario builds without throwing;
///   * three roles, one per site, are declared;
///   * every step is recorded with the right T-anchor and the right
///     number of parallel actions;
///   * 6 expectations are registered (4 Phase-4 + 2 Phase-6 extended
///     primitives);
///   * driving through `ScenarioRunner` with mock RoleRuntimes fires
///     every action exactly once in offset order, with role 1's edit
///     before role 2's create before role 3's create before the
///     digest fan-out before waitForConvergence.
library;

import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

import '../../example/03-three-site-chain.dart';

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
  test('03-three-site-chain builds and dispatches in order', () {
    final built = threeSiteChain();
    expect(built.name, 'three-site-chain');
    expect(built.roles, hasLength(3));
    expect(built.roles[1]!.site, 'A');
    expect(built.roles[2]!.site, 'B');
    expect(built.roles[3]!.site, 'C');
    // Steps: 1 seed (T+0) + edit + create r2 + create r3 + digest fan-out
    // + wait = 6.
    expect(built.steps, hasLength(6));
    expect(built.expectations, hasLength(6));
    final names = built.expectations.map((a) => a.name).toList();
    expect(names, contains('converges_within'));
    expect(names, contains('all_roles_agree(patient)'));
    expect(names, anyElement(startsWith('end_to_end_latency_p99')));
    expect(names, contains('no_lamport_regressions'));
    expect(names, anyElement(startsWith('mesh_fan_out_efficiency')));
    expect(names, anyElement(startsWith('anti_entropy_round_count')));

    fakeAsync((fa) {
      final log = <String>[];
      ScenarioRunner(
        scenario: built,
        anchorWallTimeMs: 0,
        roleRuntime: (id) => _RecordingRuntime(id, log),
        now: () => fa.elapsed.inMilliseconds,
      ).start();
      fa.elapse(const Duration(seconds: 50));

      // Total dispatches: 1 (seed) + 1 (edit r1) + 1 (create r2)
      // + 1 (create r3) + 3 (digest fan-out) + 1 (waitForConvergence)
      // = 8.
      expect(log, hasLength(8));
      expect(log[0], 'createPatient@1');

      final editIdx = log.indexOf('editPatient@1');
      final betaIdx = log.indexOf('createPatient@2');
      final gammaIdx = log.indexOf('createPatient@3');
      final firstDigestIdx = log.indexWhere((e) => e.startsWith('forceDigest'));
      final waitIdx = log.indexOf('waitForConvergence@1');

      expect(editIdx, greaterThan(0));
      expect(betaIdx, greaterThan(editIdx));
      expect(gammaIdx, greaterThan(betaIdx));
      expect(firstDigestIdx, greaterThan(gammaIdx));
      expect(waitIdx, greaterThan(firstDigestIdx));

      expect(log.where((e) => e.startsWith('forceDigest')).length, 3);
    });
  });
}
