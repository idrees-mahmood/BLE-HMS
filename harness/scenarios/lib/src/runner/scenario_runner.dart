/// `ScenarioRunner` — turns a [Scenario]'s declared steps into a
/// wall-clock-anchored execution timeline.
///
/// The runner takes an `anchorWallTimeMs` (the absolute time at which
/// `T+0` falls) and schedules each step's actions to fire at
/// `anchor + step.at`. Each scheduled firing iterates the step's
/// [RoleAction]s and dispatches them in parallel against the
/// [RoleRuntime] obtained from the injected factory.
///
/// Tests inject a deterministic `now` callback (paired with
/// `package:fake_async`) so the timeline can be advanced without
/// real-wall sleeping.
library;

import 'dart:async';

import '../runtime/role_runtime.dart';
import '../scenario.dart';
import '../scenario_step.dart';

/// Signature for the wall-clock provider injected into [ScenarioRunner].
///
/// Returns the current epoch wall time in milliseconds. In production,
/// this is `() => DateTime.now().millisecondsSinceEpoch`; in tests it
/// is supplied by `fake_async` (`fa.elapsed.inMilliseconds + offset`).
typedef NowMs = int Function();

/// Factory that produces the [RoleRuntime] for a given role id.
///
/// Tests inject mocks here; production wiring (Phase 6+) will return
/// adapters around `VirtualPhone` for `RoleKind.sim` and the
/// real-device bridges for `RoleKind.phone` / `RoleKind.esp32`.
typedef RoleRuntimeFactory = RoleRuntime Function(int roleId);

/// Schedule a [Scenario]'s steps onto Dart's event loop, anchored to a
/// wall-clock time.
///
/// One [Timer] per step. Late starts (anchor in the past) fire
/// immediately. [cancel] stops every pending timer and refuses any
/// further schedules.
class ScenarioRunner {
  /// Scenario to run.
  final Scenario scenario;

  /// Wall-clock at which `T+0` falls (epoch millis).
  final int anchorWallTimeMs;

  /// Current-time provider; defaults to [DateTime.now].
  final NowMs _now;

  /// Provides the [RoleRuntime] for an action's role.
  final RoleRuntimeFactory _roleRuntime;

  /// Pending timers, one per step.
  final List<Timer> _timers = <Timer>[];

  /// Per-step completion futures so callers can await `whenDone`.
  final List<Completer<void>> _stepDone = <Completer<void>>[];

  bool _started = false;
  bool _cancelled = false;

  ScenarioRunner({
    required this.scenario,
    required this.anchorWallTimeMs,
    required RoleRuntimeFactory roleRuntime,
    NowMs? now,
  })  : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch),
        _roleRuntime = roleRuntime;

  /// Whether [start] has been called.
  bool get isStarted => _started;

  /// Whether [cancel] has been called. Cancelled runners refuse [start].
  bool get isCancelled => _cancelled;

  /// Number of steps currently scheduled (and not yet fired or
  /// cancelled). Visible for tests.
  int get pendingTimers => _timers.where((t) => t.isActive).length;

  /// Schedule every step in declaration order. Each step fires at
  /// `anchor + step.at` (relative to [_now]); past-due steps fire on the
  /// next microtask via `Duration.zero`.
  ///
  /// Returns a future that completes once every step has fired (and
  /// every action future has resolved) or the runner is cancelled.
  Future<void> start() {
    if (_cancelled) {
      throw StateError('ScenarioRunner.start() called after cancel().');
    }
    if (_started) {
      throw StateError('ScenarioRunner.start() called twice.');
    }
    _started = true;

    if (scenario.steps.isEmpty) {
      return Future<void>.value();
    }

    for (final step in scenario.steps) {
      final completer = Completer<void>();
      _stepDone.add(completer);
      final fireAt = anchorWallTimeMs + step.at.inMilliseconds;
      final delayMs = fireAt - _now();
      final delay = Duration(
        milliseconds: delayMs < 0 ? 0 : delayMs,
      );
      _timers.add(Timer(delay, () => _fire(step, completer)));
    }
    return Future.wait(
      _stepDone.map((c) => c.future),
      eagerError: false,
    ).then((_) {});
  }

  Future<void> _fire(ScenarioStep step, Completer<void> done) async {
    if (_cancelled) {
      if (!done.isCompleted) done.complete();
      return;
    }
    try {
      // Dispatch all actions in parallel; preserves declaration order
      // for any deterministic side-effects in mock runtimes.
      final futures = <Future<void>>[];
      for (final action in step.actions) {
        // Look up the runtime per action — supports actions that name
        // different role ids inside the same parallel block.
        final runtime = _roleRuntime(_roleIdOf(action));
        futures.add(action.execute(runtime));
      }
      await Future.wait(futures);
    } finally {
      if (!done.isCompleted) done.complete();
    }
  }

  /// Cancel every pending timer; in-flight action futures are left to
  /// resolve naturally (their effects are scenario-author business).
  void cancel() {
    _cancelled = true;
    for (final t in _timers) {
      if (t.isActive) t.cancel();
    }
    for (final c in _stepDone) {
      if (!c.isCompleted) c.complete();
    }
  }

  /// Best-effort role-id extraction for an action.
  ///
  /// The shipped CRUD action types ([CreatePatientAction] /
  /// [EditPatientAction] / [DeletePatientAction] and the vital_signs /
  /// medical_records mirrors) expose `roleId` via duck-typing through
  /// [dynamic]. Future actions
  /// that ship without a `roleId` getter will need to surface one (or
  /// the runner's contract widens).
  int _roleIdOf(Object action) {
    final dyn = action as dynamic;
    final id = dyn.roleId;
    if (id is int) return id;
    throw StateError(
      'RoleAction ${action.runtimeType} did not expose an int roleId',
    );
  }
}
