import 'dart:async';
import 'dart:io' show stderr;

import 'package:harness_scenarios/scenarios.dart';
import 'package:harness_shared/shared.dart';

/// Drives a scenario's RoleAction timeline by issuing WsActionRequest
/// envelopes at each step's offset, correlating responses, and timing
/// out unanswered requests after [timeout]. Late-joiners get their
/// scheduled requests deferred until WsRoleJoined arrives.
///
/// The director's RunCoordinator owns the lifecycle: construct on WsBegin,
/// call [markImmediateJoins] with the
/// set of roles whose joinAt is null/zero, call [start] with the
/// anchor wall-clock, feed responses via [onResponse], feed late joins
/// via [onRoleJoined], and finally [dispose] on run end / abort.
class ActionScheduler {
  final String testId;
  final Scenario scenario;
  final Map<int, String> roleToDevice;
  final void Function(WsMessage) outbound;
  final void Function(String correlationId, bool ok, WsErrorBody? error)
      onOutcome;
  final Duration timeout;
  final int Function() nowMs;
  final String Function() newCorrelationId;

  final Set<int> _joined = <int>{};
  final Map<int, List<_DeferredStep>> _deferred = <int, List<_DeferredStep>>{};
  final Map<String, Timer> _inFlight = <String, Timer>{};
  final List<Timer> _timers = <Timer>[];
  bool _ended = false;

  ActionScheduler({
    required this.testId,
    required this.scenario,
    required this.roleToDevice,
    required this.outbound,
    required this.onOutcome,
    this.timeout = const Duration(seconds: 10),
    int Function()? nowMs,
    String Function()? newCorrelationId,
  })  : nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        newCorrelationId = newCorrelationId ?? _defaultId;

  static int _seq = 0;
  static String _defaultId() =>
      'c-${DateTime.now().microsecondsSinceEpoch}-${++_seq}';

  /// Mark roles as already joined so their first step fires without
  /// waiting for a WsRoleJoined.
  ///
  /// **Production no longer calls this** — even immediate-join roles
  /// (joinAtMs null/zero) take real time to become addressable (sim
  /// roles wait for the supervisor's worker subprocess to spawn +
  /// boot Flutter + send Ready, ~3-10s). RunCoordinator gates every
  /// role on the actual WsRoleJoined arrival via [onRoleJoined].
  ///
  /// Retained for tests + single-process scenarios that want the
  /// fast-path semantic (no real worker, no spawn latency).
  void markImmediateJoins(Iterable<int> roleIds) {
    _joined.addAll(roleIds);
  }

  /// Walk the scenario's steps; for each (step, action), schedule a
  /// Timer relative to [startMs], or defer onto `_deferred[roleId]` if
  /// the targeted role has not yet joined.
  void start({required int startMs}) {
    for (final step in scenario.steps) {
      for (final action in step.actions) {
        final desc = action.describe();
        final params =
            (desc['params'] as Map?)?.cast<String, Object?>() ?? const {};
        final roleId = params['role_id'] as int?;
        if (roleId == null) continue;
        final deviceId = roleToDevice[roleId];
        if (deviceId == null) continue;
        final offsetFromAnchorMs = step.at.inMilliseconds;
        final fireAt = startMs + offsetFromAnchorMs;
        final pending = _DeferredStep(
          fireAt: fireAt,
          offsetFromAnchorMs: offsetFromAnchorMs,
          kind: desc['kind']! as String,
          params: params,
          roleId: roleId,
          deviceId: deviceId,
        );
        if (_joined.contains(roleId)) {
          _scheduleAt(pending);
        } else {
          _deferred.putIfAbsent(roleId, () => <_DeferredStep>[]).add(pending);
        }
      }
    }
  }

  /// Called by the director's connection handler when a WsRoleJoined
  /// arrives. Flushes any deferred steps for [roleId]; the deferred
  /// step's original [_DeferredStep.fireAt] is preserved — past
  /// offsets fire immediately, future offsets keep their schedule.
  void onRoleJoined(int roleId, {required int joinedAtMs}) {
    if (_ended) return;
    if (_joined.add(roleId)) {
      final pending = _deferred.remove(roleId);
      if (pending == null) return;
      for (final p in pending) {
        // Re-anchor fireAt to the join time so the action's offset is
        // measured from the role's arrival, not from begin.
        final reanchored = _DeferredStep(
          fireAt: joinedAtMs + p.offsetFromAnchorMs,
          offsetFromAnchorMs: p.offsetFromAnchorMs,
          kind: p.kind,
          params: p.params,
          roleId: p.roleId,
          deviceId: p.deviceId,
        );
        _scheduleAt(reanchored);
      }
    }
  }

  void _scheduleAt(_DeferredStep p) {
    if (_ended) return;
    final delay = p.fireAt - nowMs();
    if (delay <= 0) {
      _emit(p);
    } else {
      _timers.add(Timer(Duration(milliseconds: delay), () {
        if (_ended) return;
        _emit(p);
      }));
    }
  }

  void _emit(_DeferredStep p) {
    final id = newCorrelationId();
    // Register the in-flight timer BEFORE invoking outbound — if the
    // outbound callback synchronously re-enters onResponse (test
    // doubles, in-process directors), the response must find a live
    // entry to resolve.
    _inFlight[id] = Timer(timeout, () {
      _inFlight.remove(id);
      if (_ended) return;
      onOutcome(
        id,
        false,
        WsErrorBody(
          code: 'action_timeout',
          message: '${p.kind} on ${p.deviceId} timed out',
        ),
      );
    });
    stderr.writeln('[ActionScheduler] testId=$testId emit ${p.kind} '
        'corr=$id → ${p.deviceId} (role=${p.roleId})');
    outbound(WsActionRequest(
      correlationId: id,
      targetDeviceId: p.deviceId,
      kind: p.kind,
      params: p.params,
    ));
  }

  /// Director's connection handler calls this for every inbound
  /// WsActionResponse. Resolves the matching in-flight entry; an
  /// unknown correlationId is silently dropped.
  void onResponse(WsActionResponse res) {
    final t = _inFlight.remove(res.correlationId);
    if (t == null) {
      stderr.writeln('[ActionScheduler] testId=$testId UNKNOWN response '
          'corr=${res.correlationId} (already timed out or stale)');
      return;
    }
    t.cancel();
    stderr.writeln(
        '[ActionScheduler] testId=$testId resolve corr=${res.correlationId} '
        'ok=${res.ok}${res.error != null ? " error=${res.error!.code}: ${res.error!.message}" : ""}');
    onOutcome(res.correlationId, res.ok, res.error);
  }

  /// Cancels all pending scheduled timers and all in-flight timeout
  /// timers. Idempotent.
  Future<void> dispose() async {
    _ended = true;
    for (final t in _timers) {
      t.cancel();
    }
    _timers.clear();
    for (final t in _inFlight.values) {
      t.cancel();
    }
    _inFlight.clear();
    _deferred.clear();
  }
}

class _DeferredStep {
  final int fireAt;

  /// The original step offset from the scenario's anchor (`step.at`).
  /// Preserved so onRoleJoined can re-anchor fireAt to the join time
  /// when an action was deferred for a late-joining role.
  final int offsetFromAnchorMs;
  final String kind;
  final Map<String, Object?> params;
  final int roleId;
  final String deviceId;
  _DeferredStep({
    required this.fireAt,
    required this.offsetFromAnchorMs,
    required this.kind,
    required this.params,
    required this.roleId,
    required this.deviceId,
  });
}
