/// Integration-style test for `example/05-merkle-efficiency.dart`.
///
/// Verifies that:
///   * the scenario builds without throwing;
///   * both roles are declared;
///   * the bulk-seed loop records `2 * count` T+0 steps (one
///     createPatient per row per role), plus the three timed steps
///     (edits, digest fan-out, waitForConvergence);
///   * the expectation roster registers `converges_within`,
///     `merkle_bandwidth_ratio`, `all_roles_agree(patient)`, and
///     `no_lamport_regressions`;
///   * driving through `ScenarioRunner` with mock runtimes fires
///     every action exactly once with seed creates before the edits
///     before the digest fan-out before the waitForConvergence.
///
/// The default scenario size (count=20, divergent=2) is intentionally
/// SMALL for the unit test so `dart test` stays fast — the real
/// evaluation run uses count=200 (the example file's
/// default). The shape and ordering contracts hold at any size.
library;

import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

import '../../example/05-merkle-efficiency.dart';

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
  test('05-merkle-efficiency builds and dispatches in order', () {
    // Use a small count/divergent for the unit test so the recorded
    // step count is tractable to assert on.
    const count = 20;
    const divergent = 2;
    final built = merkleEfficiency(count: count, divergent: divergent);
    expect(built.name, 'merkle-efficiency-n$count-k$divergent');
    expect(built.roles, hasLength(2));
    expect(built.roles[1]!.site, 'A');
    expect(built.roles[2]!.site, 'B');
    // Steps: 2 * count seed steps + 1 (edits) + 1 (digest fan-out)
    //         + 1 (waitForConvergence) = 2*count + 3.
    expect(built.steps, hasLength(2 * count + 3));
    expect(built.expectations, hasLength(4));
    final names = built.expectations.map((a) => a.name).toList();
    expect(names, contains('converges_within'));
    expect(names, contains('merkle_bandwidth_ratio'));
    expect(names, contains('all_roles_agree(patient)'));
    expect(names, contains('no_lamport_regressions'));

    fakeAsync((fa) {
      final log = <String>[];
      ScenarioRunner(
        scenario: built,
        anchorWallTimeMs: 0,
        roleRuntime: (id) => _RecordingRuntime(id, log),
        now: () => fa.elapsed.inMilliseconds,
      ).start();
      fa.elapse(const Duration(seconds: 90));

      // Total dispatches:
      //   * seed: 2 * count create calls (count on each role)
      //   * edits: divergent edit calls on role 1
      //   * digest fan-out: 2 forceDigest calls
      //   * waitForConvergence: 1 call on role 1
      expect(log, hasLength(2 * count + divergent + 2 + 1));

      // First step is a seed createPatient; last is the convergence wait.
      expect(log.first, startsWith('createPatient@'));
      expect(log.last, 'waitForConvergence@1');

      final firstEditIdx = log.indexWhere((e) => e.startsWith('editPatient'));
      final firstDigestIdx =
          log.indexWhere((e) => e.startsWith('forceDigest'));
      final waitIdx = log.indexOf('waitForConvergence@1');

      // Every seed createPatient happens before any edit.
      expect(firstEditIdx, greaterThan(0));
      expect(firstEditIdx, greaterThanOrEqualTo(2 * count));
      // Edits before digests before wait.
      expect(firstDigestIdx, greaterThan(firstEditIdx));
      expect(waitIdx, greaterThan(firstDigestIdx));

      expect(log.where((e) => e.startsWith('editPatient')).length, divergent);
      expect(log.where((e) => e.startsWith('forceDigest')).length, 2);
    });
  });
}
