import 'dart:async';

import 'package:harness_scenarios/src/runtime/role_runtime.dart';
import 'package:harness_scenarios/src/scenario_step.dart';
import 'package:test/test.dart';

/// Mock runtime that records every action that ran against it.
class _MockRoleRuntime implements RoleRuntime {
  _MockRoleRuntime(this.roleId);

  @override
  final int roleId;

  final List<String> log = <String>[];

  // CRUD members of [RoleRuntime] are unused by these step tests; they
  // exist purely to satisfy the abstract interface.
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

/// Records its own label into the runtime log when executed.
class _RecordingAction extends RoleAction {
  _RecordingAction(this.label, {this.delay = Duration.zero});

  final String label;
  final Duration delay;

  @override
  Future<void> execute(RoleRuntime runtime) async {
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    (runtime as _MockRoleRuntime).log.add(label);
  }

  @override
  Map<String, Object?> describe() =>
      {'kind': 'RecordingAction', 'params': <String, Object?>{}};
}

void main() {
  group('ScenarioStep', () {
    test('stores at, name, and actions verbatim', () {
      final action = _RecordingAction('a');
      final step = ScenarioStep(
        at: const Duration(seconds: 5),
        name: 'T+5s edit',
        actions: <RoleAction>[action],
      );

      expect(step.at, const Duration(seconds: 5));
      expect(step.name, 'T+5s edit');
      expect(step.actions, hasLength(1));
      expect(step.actions.single, same(action));
    });

    test('preserves declaration order of multiple actions', () {
      final a = _RecordingAction('a');
      final b = _RecordingAction('b');
      final c = _RecordingAction('c');
      final step = ScenarioStep(
        at: Duration.zero,
        name: 'seed',
        actions: <RoleAction>[a, b, c],
      );

      expect(step.actions, orderedEquals(<RoleAction>[a, b, c]));
    });
  });

  group('RoleAction', () {
    test('execute() runs against the supplied runtime', () async {
      final runtime = _MockRoleRuntime(1);
      final action = _RecordingAction('hit');

      await action.execute(runtime);

      expect(runtime.log, <String>['hit']);
      expect(runtime.roleId, 1);
    });

    test('actions can be fired in parallel via Future.wait', () async {
      final runtime = _MockRoleRuntime(2);
      final fast = _RecordingAction('fast');
      final slow = _RecordingAction(
        'slow',
        delay: const Duration(milliseconds: 20),
      );

      // Kick `slow` first; if execution were serial the log would be
      // ['slow', 'fast']. Parallel dispatch lets `fast` complete first.
      await Future.wait<void>(<Future<void>>[
        slow.execute(runtime),
        fast.execute(runtime),
      ]);

      expect(runtime.log, <String>['fast', 'slow']);
    });

    test('multiple actions on a step share the same runtime instance',
        () async {
      final runtime = _MockRoleRuntime(3);
      final step = ScenarioStep(
        at: const Duration(seconds: 1),
        name: 'parallel-batch',
        actions: <RoleAction>[
          _RecordingAction('one'),
          _RecordingAction('two'),
          _RecordingAction('three'),
        ],
      );

      await Future.wait<void>(<Future<void>>[
        for (final a in step.actions) a.execute(runtime),
      ]);

      expect(runtime.log, containsAll(<String>['one', 'two', 'three']));
      expect(runtime.log, hasLength(3));
    });
  });
}
