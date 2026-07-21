/// Integration-style test for `example/04-conflict-detection.dart`.
///
/// Verifies that:
///   * the scenario builds without throwing;
///   * both roles are declared on the expected sites;
///   * every documented step is recorded with the right T-anchor and
///     the right number of parallel actions;
///   * the expectation roster registers `converges_within`,
///     `edits_lostlessness`, `all_roles_agree(patient)`, and
///     `no_lamport_regressions`;
///   * driving the scenario through `ScenarioRunner` with a mock
///     RoleRuntime fires every action exactly once with partition
///     before the concurrent edits before the heal before the digest
///     fan-out before the waitForConvergence.
///
/// As with scenarios 01-03's tests, the assertions themselves are
/// NOT evaluated here — a populated SQLite is needed for that and
/// only the orchestrated hardware run produces one.
library;

import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

import '../../example/04-conflict-detection.dart';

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
  test('04-conflict-detection builds and dispatches in order', () {
    final built = conflictDetection();
    expect(built.name, 'conflict-detection');
    expect(built.roles, hasLength(2));
    expect(built.roles[1]!.site, 'A');
    expect(built.roles[2]!.site, 'B');
    // Steps: 1 seed (T+0) + partition + 2 edits + heal + 2 digests + wait = 6.
    expect(built.steps, hasLength(6));
    expect(built.expectations, hasLength(4));
    final names = built.expectations.map((a) => a.name).toList();
    expect(names, contains('converges_within'));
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
      fa.elapse(const Duration(seconds: 60));

      // Total dispatches: 1 (seed) + 1 (partition) + 2 (edits)
      // + 1 (heal) + 2 (digest fan-out) + 1 (waitForConvergence) = 8.
      expect(log, hasLength(8));
      expect(log[0], 'createPatient@1');

      final partitionIdx = log.indexOf('partition@1');
      final editAIdx = log.indexOf('editPatient@1');
      final editBIdx = log.indexOf('editPatient@2');
      final healIdx = log.indexOf('healPartition@1');
      final firstDigestIdx =
          log.indexWhere((e) => e.startsWith('forceDigest'));
      final waitIdx = log.indexOf('waitForConvergence@1');

      expect(partitionIdx, greaterThan(0));
      expect(editAIdx, greaterThan(partitionIdx));
      expect(editBIdx, greaterThan(partitionIdx));
      expect(healIdx, greaterThan(editAIdx));
      expect(healIdx, greaterThan(editBIdx));
      expect(firstDigestIdx, greaterThan(healIdx));
      expect(waitIdx, greaterThan(firstDigestIdx));

      expect(log.where((e) => e.startsWith('forceDigest')).length, 2);
    });
  });
}
