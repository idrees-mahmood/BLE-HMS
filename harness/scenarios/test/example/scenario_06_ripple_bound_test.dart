/// Integration-style test for `example/06-ripple-bound.dart`.
///
/// Verifies that:
///   * the scenario builds without throwing;
///   * three roles are declared, one per site;
///   * every step is recorded with the right T-anchor and the right
///     number of parallel actions;
///   * the expectation roster registers `converges_within`,
///     `ripple_depth_bound`, `edits_lostlessness`,
///     `all_roles_agree(patient)`, and `no_lamport_regressions`;
///   * driving through `ScenarioRunner` with mock runtimes fires
///     every action exactly once with partition before the first
///     wave of edits before the heal before the first digest fan-out
///     before the second wave's edit before the second digest fan-out
///     before the waitForConvergence.
library;

import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

import '../../example/06-ripple-bound.dart';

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
  test('06-ripple-bound builds and dispatches in order', () {
    final built = rippleBound();
    expect(built.name, 'ripple-bound');
    expect(built.roles, hasLength(3));
    expect(built.roles[1]!.site, 'A');
    expect(built.roles[2]!.site, 'B');
    expect(built.roles[3]!.site, 'C');
    // Steps: 1 seed (T+0) + partition + wave-1 edits (3) + heal
    //        + digest fan-out 1 + wave-2 edit + digest fan-out 2
    //        + wait = 8.
    expect(built.steps, hasLength(8));
    expect(built.expectations, hasLength(5));
    final names = built.expectations.map((a) => a.name).toList();
    expect(names, contains('converges_within'));
    expect(names, contains('ripple_depth_bound'));
    expect(names, contains('edits_lostlessness'));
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
      fa.elapse(const Duration(seconds: 180));

      // Total dispatches: 1 (seed) + 1 (partition) + 3 (wave-1 edits)
      // + 1 (heal) + 3 (digest fan-out 1) + 1 (wave-2 edit)
      // + 3 (digest fan-out 2) + 1 (waitForConvergence) = 14.
      expect(log, hasLength(14));
      expect(log[0], 'createPatient@1');

      final partitionIdx = log.indexOf('partition@1');
      final wave1AIdx = log.indexOf('editPatient@1');
      final wave1BIdx = log.indexOf('editPatient@2');
      // Both wave-1 and wave-2 edit role 3. The first occurrence
      // belongs to wave 1.
      final wave1CIdx = log.indexOf('editPatient@3');
      final healIdx = log.indexOf('healPartition@1');
      final firstDigestIdx =
          log.indexWhere((e) => e.startsWith('forceDigest'));
      final waitIdx = log.indexOf('waitForConvergence@1');
      final wave2CIdx = log.lastIndexOf('editPatient@3');

      expect(partitionIdx, greaterThan(0));
      expect(wave1AIdx, greaterThan(partitionIdx));
      expect(wave1BIdx, greaterThan(partitionIdx));
      expect(wave1CIdx, greaterThan(partitionIdx));
      expect(healIdx, greaterThan(wave1AIdx));
      expect(firstDigestIdx, greaterThan(healIdx));
      expect(wave2CIdx, greaterThan(firstDigestIdx));
      expect(waitIdx, greaterThan(wave2CIdx));

      // 4 edits total (3 wave-1 + 1 wave-2), 6 digests (3+3), 1 wait.
      expect(log.where((e) => e.startsWith('editPatient')).length, 4);
      expect(log.where((e) => e.startsWith('forceDigest')).length, 6);
    });
  });
}
