// Single source of truth for the current run's state on this laptop.
//
// `RunStateBroadcaster` consumes the inbound `WsMessage` stream and
// produces a `Stream<RunStateSnapshot>` that any consumer can render
// — the future F6 local site_runner screen AND the dashboard's per-
// site widget on the director both hang off this same snapshot type.
//
// `RunStateSnapshot` lives in `harness/shared` so the director can emit
// the same shape to the dashboard
// without a parallel definition.

import 'dart:async';

import 'package:harness_shared/shared.dart';

// Re-export so existing site_runner consumers
// (`import 'package:harness_site_runner/src/run_state_broadcaster.dart';`)
// keep compiling unchanged.
export 'package:harness_shared/shared.dart' show RunStateSnapshot;

/// Consumes the inbound WS stream and emits a `RunStateSnapshot`
/// every time the run state changes. Same instance survives multiple
/// run cycles — `endedAt` getting set transitions back to idle on the
/// next `WsBegin`.
class RunStateBroadcaster {
  RunStateBroadcaster({
    required Stream<WsMessage> inbound,
    int? Function()? clockOffsetMsProvider,
    DateTime Function()? wallClock,
  })  : _wallClock = wallClock ?? DateTime.now,
        _clockOffsetMsProvider = clockOffsetMsProvider {
    _current = RunStateSnapshot.idle(clockOffsetMs: _readSkew());
    _ctrl.add(_current);
    _sub = inbound.listen(_handle);
  }

  final DateTime Function() _wallClock;
  final int? Function()? _clockOffsetMsProvider;
  final StreamController<RunStateSnapshot> _ctrl =
      StreamController<RunStateSnapshot>.broadcast();
  StreamSubscription<WsMessage>? _sub;
  late RunStateSnapshot _current;

  /// Latest snapshot. Always non-null — initial state is `idle`.
  RunStateSnapshot get current => _current;

  /// Broadcast stream of snapshots. Subscribers see every change
  /// from the moment they subscribe; use `current` to seed the UI
  /// before the first new event arrives.
  Stream<RunStateSnapshot> get snapshots => _ctrl.stream;

  /// Force-republish the current snapshot. Useful when the clock
  /// offset becomes known after registration but the WS hasn't
  /// produced a new run-lifecycle event yet — UI consumers can
  /// poll this to pick up the freshly-set skew.
  void republish() {
    _current = _current.copyWith(clockOffsetMs: _readSkew());
    _ctrl.add(_current);
  }

  int? _readSkew() => _clockOffsetMsProvider?.call();

  void _handle(WsMessage msg) {
    switch (msg) {
      case WsBegin(:final testId, :final topology):
        _current = RunStateSnapshot(
          testId: testId,
          topology: topology,
          scenarioStep: 'setup',
          startedAt: _wallClock(),
          clockOffsetMs: _readSkew(),
        );
        _ctrl.add(_current);
      case WsStep(:final step):
        // Belt-and-braces: a stray Step without a preceding Begin
        // is not a state machine we can usefully represent, so we
        // ignore. Tests pin this so a misbehaving director can't
        // poison the snapshot.
        if (_current.testId == null) return;
        _current = _current.copyWith(scenarioStep: step);
        _ctrl.add(_current);
      case WsEnd(:final aborted, :final abortReason):
        if (_current.testId == null) return;
        _current = _current.copyWith(
          endedAt: _wallClock(),
          aborted: aborted,
          abortReason: abortReason,
        );
        _ctrl.add(_current);
      case WsAbort():
        // The matching `WsEnd { aborted: true }` (echoed by the
        // site_runner's abort handler) is what actually flips the
        // snapshot to ended. WsAbort itself is observation-only here.
        break;
      // Other message types have no bearing on run state. The
      // preflight pair (WsPrepare / WsPrepareResult) flows BEFORE
      // WsBegin and never overlaps with an active run — so the
      // broadcaster ignores it; a future "preparing…" pre-run state
      // could light up here if we wanted to render preflight progress
      // in the dashboard, but for v1 the dashboard waits for
      // WsBegin to render anything.
      case WsRegister():
      case WsRegisterAck():
      case WsReady():
      case WsEventBatch():
      case WsPrepare():
      case WsPrepareResult():
      case WsActionRequest():
      case WsActionResponse():
      case WsQueryRequest():
      case WsQueryResponse():
      case WsRoleJoined():
      case WsRoleLeft():
        // Role lifecycle events don't change the broadcaster's per-run
        // snapshot in V1 (joinedRoles set is tracked by RunCoordinator
        // and pushed via DashboardHub). Future enhancement: surface
        // here too.
        break;
    }
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
    if (!_ctrl.isClosed) {
      await _ctrl.close();
    }
  }
}
