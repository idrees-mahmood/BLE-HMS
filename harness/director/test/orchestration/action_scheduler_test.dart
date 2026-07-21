import 'package:fake_async/fake_async.dart';
import 'package:harness_director/src/orchestration/action_scheduler.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

/// Minimal stub RoleAction whose `describe()` returns the kind/params
/// the scheduler needs. We don't need execute() to do anything because
/// ActionScheduler never calls it — it only consumes describe().
class _StubAction extends RoleAction {
  final int roleId;
  final String kind;
  final Map<String, Object?> extraParams;

  const _StubAction({
    required this.roleId,
    required this.kind,
    this.extraParams = const {},
  });

  @override
  Future<void> execute(RoleRuntime runtime) async {}

  @override
  Map<String, Object?> describe() => {
        'kind': kind,
        'params': {
          'role_id': roleId,
          ...extraParams,
        },
      };
}

/// Build a tiny single-step scenario carrying one action.
Scenario _scenarioWithStep({
  required Duration at,
  required int roleId,
  String kind = 'CreatePatient',
  Map<String, Object?> extraParams = const {},
}) {
  return scenario('s', (b) {
    b.role(roleId, site: 'A', kind: RoleKind.sim);
    b.at(millis: at.inMilliseconds).parallel([
      _StubAction(roleId: roleId, kind: kind, extraParams: extraParams),
    ]);
  });
}

void main() {
  group('ActionScheduler.start', () {
    test('action at Duration.zero fires immediately on start()', () {
      fakeAsync((fa) {
        final outbound = <WsMessage>[];
        var idCounter = 0;
        final sched = ActionScheduler(
          testId: 't1',
          scenario: _scenarioWithStep(at: Duration.zero, roleId: 1),
          roleToDevice: const {1: 'sim-A1'},
          outbound: outbound.add,
          onOutcome: (_, __, ___) {},
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-${++idCounter}',
        );
        sched.markImmediateJoins(const [1]);
        sched.start(startMs: 0);
        fa.flushMicrotasks();
        expect(outbound, hasLength(1));
        final req = outbound.single as WsActionRequest;
        expect(req.targetDeviceId, 'sim-A1');
        expect(req.kind, 'CreatePatient');
        expect(req.correlationId, 'c-1');
        sched.dispose();
      });
    });

    test('action at Duration(seconds: 5) does NOT fire before s4; fires at s5',
        () {
      fakeAsync((fa) {
        final outbound = <WsMessage>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario:
              _scenarioWithStep(at: const Duration(seconds: 5), roleId: 1),
          roleToDevice: const {1: 'sim-A1'},
          outbound: outbound.add,
          onOutcome: (_, __, ___) {},
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-x',
        );
        sched.markImmediateJoins(const [1]);
        sched.start(startMs: 0);

        fa.elapse(const Duration(seconds: 4));
        expect(outbound, isEmpty);

        fa.elapse(const Duration(seconds: 1));
        expect(outbound, hasLength(1));
        sched.dispose();
      });
    });
  });

  group('ActionScheduler.onResponse', () {
    test('matching WsActionResponse resolves as success', () {
      fakeAsync((fa) {
        final outbound = <WsMessage>[];
        final outcomes = <(String, bool, WsErrorBody?)>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario: _scenarioWithStep(at: Duration.zero, roleId: 1),
          roleToDevice: const {1: 'sim-A1'},
          outbound: outbound.add,
          onOutcome: (id, ok, err) => outcomes.add((id, ok, err)),
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-1',
        );
        sched.markImmediateJoins(const [1]);
        sched.start(startMs: 0);
        fa.flushMicrotasks();
        expect(outbound, hasLength(1));

        sched.onResponse(WsActionResponse(correlationId: 'c-1', ok: true));
        expect(outcomes, hasLength(1));
        expect(outcomes.single.$1, 'c-1');
        expect(outcomes.single.$2, isTrue);
        expect(outcomes.single.$3, isNull);
        sched.dispose();
      });
    });

    test('unknown correlationId on onResponse is silently dropped', () {
      fakeAsync((fa) {
        final outcomes = <(String, bool, WsErrorBody?)>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario: _scenarioWithStep(at: Duration.zero, roleId: 1),
          roleToDevice: const {1: 'sim-A1'},
          outbound: (_) {},
          onOutcome: (id, ok, err) => outcomes.add((id, ok, err)),
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-1',
        );
        sched.onResponse(WsActionResponse(correlationId: 'no-such', ok: true));
        expect(outcomes, isEmpty);
        sched.dispose();
      });
    });
  });

  group('ActionScheduler timeout', () {
    test('no response within 10s records action_timeout via onOutcome', () {
      fakeAsync((fa) {
        final outcomes = <(String, bool, WsErrorBody?)>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario: _scenarioWithStep(at: Duration.zero, roleId: 1),
          roleToDevice: const {1: 'sim-A1'},
          outbound: (_) {},
          onOutcome: (id, ok, err) => outcomes.add((id, ok, err)),
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-1',
        );
        sched.markImmediateJoins(const [1]);
        sched.start(startMs: 0);
        fa.flushMicrotasks();

        fa.elapse(const Duration(seconds: 9));
        expect(outcomes, isEmpty);

        fa.elapse(const Duration(seconds: 2));
        expect(outcomes, hasLength(1));
        expect(outcomes.single.$1, 'c-1');
        expect(outcomes.single.$2, isFalse);
        expect(outcomes.single.$3, isNotNull);
        expect(outcomes.single.$3!.code, 'action_timeout');
        sched.dispose();
      });
    });
  });

  group('ActionScheduler late-join', () {
    test('action for non-joined role is deferred; fires after onRoleJoined',
        () {
      fakeAsync((fa) {
        final outbound = <WsMessage>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario: _scenarioWithStep(at: Duration.zero, roleId: 2),
          roleToDevice: const {2: 'sim-A2'},
          outbound: outbound.add,
          onOutcome: (_, __, ___) {},
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-late',
        );
        // role 2 is a late joiner — DO NOT pre-mark.
        sched.start(startMs: 0);

        fa.elapse(const Duration(seconds: 3));
        expect(outbound, isEmpty, reason: 'still deferred, no join yet');

        // Late join arrives at t=3s; original fireAt was 0 → fire now.
        sched.onRoleJoined(2, joinedAtMs: 3000);
        fa.flushMicrotasks();
        expect(outbound, hasLength(1));
        sched.dispose();
      });
    });

    test('deferred action re-anchors fireAt to joinedAtMs + offset', () {
      // An action is scheduled relative to role arrival, so an action
      // at offset 10s for a role that joins at t=2s should fire at
      // t=12s (2s join + 10s offset), NOT at t=10s.
      fakeAsync((fa) {
        final outbound = <WsMessage>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario:
              _scenarioWithStep(at: const Duration(seconds: 10), roleId: 2),
          roleToDevice: const {2: 'sim-A2'},
          outbound: outbound.add,
          onOutcome: (_, __, ___) {},
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-late',
        );
        sched.start(startMs: 0);

        fa.elapse(const Duration(seconds: 2));
        // Role joins at t=2s; offset 10s; new fireAt = 2000 + 10000 = 12s.
        sched.onRoleJoined(2, joinedAtMs: 2000);
        fa.flushMicrotasks();
        expect(outbound, isEmpty);

        // From t=2s, the action should NOT fire until t=12s — 10s more.
        fa.elapse(const Duration(seconds: 9));
        expect(outbound, isEmpty, reason: 'still 1s before re-anchored fireAt');
        fa.elapse(const Duration(seconds: 1));
        expect(outbound, hasLength(1));
        sched.dispose();
      });
    });
  });

  group('ActionScheduler.dispose', () {
    test('cancels pending scheduled timers (no firing post-dispose)', () {
      fakeAsync((fa) {
        final outbound = <WsMessage>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario:
              _scenarioWithStep(at: const Duration(seconds: 5), roleId: 1),
          roleToDevice: const {1: 'sim-A1'},
          outbound: outbound.add,
          onOutcome: (_, __, ___) {},
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-1',
        );
        sched.markImmediateJoins(const [1]);
        sched.start(startMs: 0);

        sched.dispose();
        fa.elapse(const Duration(seconds: 10));
        expect(outbound, isEmpty);
      });
    });

    test('cancels in-flight timeout timers and is idempotent', () {
      fakeAsync((fa) {
        final outcomes = <(String, bool, WsErrorBody?)>[];
        final sched = ActionScheduler(
          testId: 't1',
          scenario: _scenarioWithStep(at: Duration.zero, roleId: 1),
          roleToDevice: const {1: 'sim-A1'},
          outbound: (_) {},
          onOutcome: (id, ok, err) => outcomes.add((id, ok, err)),
          nowMs: () => fa.elapsed.inMilliseconds,
          newCorrelationId: () => 'c-1',
        );
        sched.markImmediateJoins(const [1]);
        sched.start(startMs: 0);
        fa.flushMicrotasks();

        sched.dispose();
        sched.dispose(); // idempotent
        fa.elapse(const Duration(seconds: 30));
        expect(outcomes, isEmpty);
      });
    });
  });
}
