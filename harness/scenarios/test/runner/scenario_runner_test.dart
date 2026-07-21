import 'package:fake_async/fake_async.dart';
import 'package:harness_scenarios/src/runtime/role_runtime.dart';
import 'package:harness_scenarios/src/scenario.dart';
import 'package:harness_scenarios/src/scenario_step.dart';
import 'package:harness_scenarios/src/role.dart';
import 'package:harness_scenarios/src/runner/scenario_runner.dart';
import 'package:test/test.dart';

class _MockRuntime implements RoleRuntime {
  _MockRuntime(this.roleId);
  @override
  final int roleId;

  // The runner test never invokes CRUD methods directly (it uses
  // [_RecordedAction] which only reads `runtime.roleId`), so the rest
  // of the [RoleRuntime] surface is intentionally stubbed.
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

class _RecordedAction extends RoleAction {
  _RecordedAction(this.roleId, this.tag, this.log);
  final int roleId;
  final String tag;
  final List<String> log;

  @override
  Future<void> execute(RoleRuntime runtime) async {
    log.add('$tag@role${runtime.roleId}');
  }

  @override
  Map<String, Object?> describe() =>
      {'kind': 'RecordedAction', 'params': <String, Object?>{}};
}

Scenario _scenario(List<ScenarioStep> steps) => Scenario(
      name: 'test',
      roles: <int, Role>{
        1: const Role(id: 1, site: 'A', kind: RoleKind.sim),
        2: const Role(id: 2, site: 'B', kind: RoleKind.sim),
      },
      steps: steps,
      expectations: const [],
    );

void main() {
  group('ScenarioRunner', () {
    test('fires each step exactly once at anchor + step.at', () {
      fakeAsync((fa) {
        final log = <String>[];
        final s = _scenario([
          ScenarioStep(
            at: Duration.zero,
            name: 'seed',
            actions: [_RecordedAction(1, 'seed', log)],
          ),
          ScenarioStep(
            at: const Duration(seconds: 5),
            name: 't+5',
            actions: [_RecordedAction(2, 'edit', log)],
          ),
        ]);
        final runner = ScenarioRunner(
          scenario: s,
          anchorWallTimeMs: 1000,
          roleRuntime: (id) => _MockRuntime(id),
          now: () => 1000 + fa.elapsed.inMilliseconds,
        );
        runner.start();
        fa.elapse(const Duration(milliseconds: 1));
        expect(log, ['seed@role1']);
        fa.elapse(const Duration(seconds: 5));
        expect(log, ['seed@role1', 'edit@role2']);
      });
    });

    test('preserves step ordering when offsets are monotonic', () {
      fakeAsync((fa) {
        final log = <String>[];
        final s = _scenario([
          ScenarioStep(
            at: const Duration(seconds: 1),
            name: 'a',
            actions: [_RecordedAction(1, 'a', log)],
          ),
          ScenarioStep(
            at: const Duration(seconds: 2),
            name: 'b',
            actions: [_RecordedAction(2, 'b', log)],
          ),
          ScenarioStep(
            at: const Duration(seconds: 3),
            name: 'c',
            actions: [_RecordedAction(1, 'c', log)],
          ),
        ]);
        ScenarioRunner(
          scenario: s,
          anchorWallTimeMs: 0,
          roleRuntime: (id) => _MockRuntime(id),
          now: () => fa.elapsed.inMilliseconds,
        ).start();
        fa.elapse(const Duration(seconds: 4));
        expect(log, ['a@role1', 'b@role2', 'c@role1']);
      });
    });

    test('parallel actions in a single step all fire at the step time', () {
      fakeAsync((fa) {
        final log = <String>[];
        final s = _scenario([
          ScenarioStep(
            at: const Duration(seconds: 5),
            name: 'parallel',
            actions: [
              _RecordedAction(1, 'r1', log),
              _RecordedAction(2, 'r2', log),
              _RecordedAction(1, 'r1b', log),
            ],
          ),
        ]);
        ScenarioRunner(
          scenario: s,
          anchorWallTimeMs: 100,
          roleRuntime: (id) => _MockRuntime(id),
          now: () => 100 + fa.elapsed.inMilliseconds,
        ).start();
        fa.elapse(const Duration(seconds: 4));
        expect(log, isEmpty);
        fa.elapse(const Duration(seconds: 1));
        expect(log, containsAll(['r1@role1', 'r2@role2', 'r1b@role1']));
        expect(log.length, 3);
      });
    });

    test('respects anchor offset — fires relative to anchor, not absolute zero',
        () {
      fakeAsync((fa) {
        final log = <String>[];
        final s = _scenario([
          ScenarioStep(
            at: const Duration(seconds: 2),
            name: 'a',
            actions: [_RecordedAction(1, 'a', log)],
          ),
        ]);
        // Anchor 10s in the future. Step at T+2s -> fires at wall=12000.
        ScenarioRunner(
          scenario: s,
          anchorWallTimeMs: 10000,
          roleRuntime: (id) => _MockRuntime(id),
          now: () => fa.elapsed.inMilliseconds,
        ).start();
        fa.elapse(const Duration(seconds: 11));
        expect(log, isEmpty);
        fa.elapse(const Duration(seconds: 1));
        expect(log, ['a@role1']);
      });
    });

    test('cancel() stops pending timers cleanly and stops further fires', () {
      fakeAsync((fa) {
        final log = <String>[];
        final s = _scenario([
          ScenarioStep(
            at: const Duration(seconds: 1),
            name: 'a',
            actions: [_RecordedAction(1, 'a', log)],
          ),
          ScenarioStep(
            at: const Duration(seconds: 5),
            name: 'b',
            actions: [_RecordedAction(2, 'b', log)],
          ),
        ]);
        final runner = ScenarioRunner(
          scenario: s,
          anchorWallTimeMs: 0,
          roleRuntime: (id) => _MockRuntime(id),
          now: () => fa.elapsed.inMilliseconds,
        );
        runner.start();
        fa.elapse(const Duration(seconds: 1));
        expect(log, ['a@role1']);
        expect(runner.pendingTimers, 1);
        runner.cancel();
        expect(runner.pendingTimers, 0);
        expect(runner.isCancelled, isTrue);
        fa.elapse(const Duration(seconds: 10));
        // 'b' must never have fired.
        expect(log, ['a@role1']);
      });
    });

    test('start() twice or after cancel() throws StateError', () {
      final s = _scenario(const []);
      final runner = ScenarioRunner(
        scenario: s,
        anchorWallTimeMs: 0,
        roleRuntime: (id) => _MockRuntime(id),
        now: () => 0,
      );
      runner.start();
      expect(runner.start, throwsStateError);

      final runner2 = ScenarioRunner(
        scenario: s,
        anchorWallTimeMs: 0,
        roleRuntime: (id) => _MockRuntime(id),
        now: () => 0,
      );
      runner2.cancel();
      expect(runner2.start, throwsStateError);
    });
  });
}
