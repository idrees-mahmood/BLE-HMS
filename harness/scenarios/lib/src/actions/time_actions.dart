/// Time-control `RoleAction`s.
///
/// Two actions:
///
///   * [AdvanceTimeAction] — manipulate the bound role's notion of
///                           "now" by [d]. For unit-test (sim) runs
///                           the runtime bumps the underlying fake
///                           clock used by `NowMs`; production runs
///                           use the wall clock and the call no-ops.
///   * [WaitForAction]     — explicit pause. Pure timing; doesn't
///                           need a runtime method, just delegates to
///                           `Future.delayed`.
library;

import 'package:meta/meta.dart';

import '../runtime/role_runtime.dart';
import '../scenario_step.dart';

/// Advance the bound role's notion of "now" by [d].
@immutable
class AdvanceTimeAction extends RoleAction {
  final int roleId;
  final Duration delta;

  const AdvanceTimeAction({
    required this.roleId,
    required this.delta,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.advanceTime(delta);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'AdvanceTime',
        'params': {
          'role_id': roleId,
          'delta_ms': delta.inMilliseconds,
        },
      };

  @override
  String toString() => 'AdvanceTime(role: $roleId, delta: $delta)';
}

/// Explicit pause inside a scenario step. Resolves after [duration].
///
/// `roleId` is recorded for symmetry with the rest of the action
/// surface (every action is bound to a role for dispatch purposes),
/// but the work is pure timing and doesn't touch the runtime.
@immutable
class WaitForAction extends RoleAction {
  final int roleId;
  final Duration duration;

  const WaitForAction({
    required this.roleId,
    required this.duration,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return Future<void>.delayed(duration);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'WaitFor',
        'params': {
          'role_id': roleId,
          'duration_ms': duration.inMilliseconds,
        },
      };

  @override
  String toString() => 'WaitFor(role: $roleId, duration: $duration)';
}
