/// Integration-style test for `example/scenario_concurrent_edit_and_add.dart`.
///
/// Verifies that:
///   * the scenario builds without throwing;
///   * all four roles are declared;
///   * every step the example documents is recorded with the right
///     T-anchor and the right number of parallel actions;
///   * 18 expectations are registered (9 Phase-4 + 9 Phase-6);
///   * driving the scenario through `ScenarioRunner` with a mock
///     RoleRuntime fires every action exactly once in offset order.
///
/// We deliberately do NOT evaluate the assertions — there is no live
/// SQLite event stream, so passing/failing them is meaningless. The
/// test stops at "actions ran in the documented order".
library;

import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

import '../../example/scenario_concurrent_edit_and_add.dart';

/// Minimal mock that records every method call as `'<method>@<roleId>'`
/// in [log]. Throws on nothing — we want every action to "succeed" so
/// the scenario runner sees a clean execution.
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
  test('scenario builds and every action fires in offset order', () {
    final built = concurrentEditAndAdd();
    // Static shape — confirms the example wires roles, steps, and the
    // full 18-primitive assertion catalogue.
    expect(built.name, 'concurrent-edit-and-add');
    expect(built.roles, hasLength(4));
    // Steps: 3 seed (T+0) + 5 timed = 8 total.
    expect(built.steps, hasLength(8));
    expect(built.expectations, hasLength(18));
    final names = built.expectations.map((a) => a.name).toList();
    // Spot-check both halves of the catalogue.
    expect(names, contains('converges_within'));
    expect(names, contains('no_data_loss'));
    expect(names, contains('tombstone_wins'));
    expect(names, anyElement(startsWith('mesh_fan_out_efficiency')));
    expect(names, anyElement(startsWith('anti_entropy_round_count')));
    expect(names, contains('per_table_convergence(patient)'));
    expect(names, contains('conflict_resolution_determinism'));
    expect(names, contains('tombstone_finality'));
    expect(names, contains('no_buffer_overflow'));
    expect(names, contains('data_update_ordering_per_sender'));

    // Run the scenario end-to-end through ScenarioRunner with mock
    // runtimes — verifies every action gets dispatched and that the
    // T-anchors fire in the right order.
    fakeAsync((fa) {
      final log = <String>[];
      ScenarioRunner(
        scenario: built,
        anchorWallTimeMs: 0,
        roleRuntime: (id) => _RecordingRuntime(id, log),
        now: () => fa.elapsed.inMilliseconds,
      ).start();
      fa.elapse(const Duration(seconds: 45));

      // Expected total action count:
      //   T+0 seed: 3  (createPatient r1 + createVital r4 + createRecord r4)
      //   T+5s    : 5  (edit*2 + create*1 + editVital + editRecord)
      //   T+8s    : 4  (injectDrop, injectLatency, partition, advanceTime)
      //   T+15s   : 4  (forceDigest x4)
      //   T+30s   : 5  (heal, deletePatient, deleteVital, deleteRecord, waitFor)
      //   T+40s   : 5  (forceFlush x4 + waitForConvergence)
      //   Total   = 26 (the WaitForAction at T+30s does not call into
      //                 the runtime, so log gets 25 entries).
      expect(log, hasLength(25));

      // The first three entries are seed actions (any order at T+0).
      expect(log.take(3).toSet(), <String>{
        'createPatient@1',
        'createVital@4',
        'createRecord@4',
      });

      final firstEditIdx = log.indexOf('editPatient@1');
      final partitionIdx = log.indexOf('partition@1');
      final firstDigestIdx = log.indexOf('forceDigest@1');
      final healIdx = log.indexOf('healPartition@1');
      final waitIdx = log.indexOf('waitForConvergence@1');
      // Each successive timed step must come after the previous one.
      expect(firstEditIdx, greaterThan(2));
      expect(partitionIdx, greaterThan(firstEditIdx));
      expect(firstDigestIdx, greaterThan(partitionIdx));
      expect(healIdx, greaterThan(firstDigestIdx));
      expect(waitIdx, greaterThan(healIdx));

      // Spot-check the most distinctive action counts.
      expect(log.where((e) => e.startsWith('forceDigest')).length, 4);
      expect(log.where((e) => e.startsWith('forceFlush')).length, 4);
      expect(log.where((e) => e == 'partition@1').length, 1);
      expect(log.where((e) => e == 'advanceTime@1').length, 1);
    });
  });
}
