/// Sync-control `RoleAction`s.
///
/// Each action is a small value class storing the timing parameters
/// captured at scenario-build time. On [RoleAction.execute] it forwards
/// to a matching method on [RoleRuntime], which in turn routes to the
/// scenario's underlying scheduler / digest / cross-role inspector.
///
/// The three actions are:
///
///   * [ForceFlushAction]            — wait for / trigger the next
///                                     `performSync` on this role.
///   * [ForceDigestAction]           — invoke `announceDigest` on this
///                                     role.
///   * [WaitForConvergenceAction]    — poll digests across every role
///                                     until they match or timeout.
///                                     Cluster-wide; any role's runtime
///                                     can dispatch it.
library;

import 'package:meta/meta.dart';

import '../runtime/role_runtime.dart';
import '../scenario_step.dart';

/// Force the next AutoSyncScheduler tick to fire immediately on the
/// bound role, or actively trigger `performSync`.
@immutable
class ForceFlushAction extends RoleAction {
  final int roleId;
  final Duration? maxWait;

  const ForceFlushAction({
    required this.roleId,
    this.maxWait,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.forceFlush(maxWait: maxWait);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'ForceFlush',
        'params': {
          'role_id': roleId,
          if (maxWait != null) 'max_wait_ms': maxWait!.inMilliseconds,
        },
      };

  @override
  String toString() => 'ForceFlush(role: $roleId, maxWait: $maxWait)';
}

/// Invoke `announceDigest` on the bound role.
@immutable
class ForceDigestAction extends RoleAction {
  final int roleId;
  final Duration? maxWait;

  const ForceDigestAction({
    required this.roleId,
    this.maxWait,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.forceDigest(maxWait: maxWait);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'ForceDigest',
        'params': {
          'role_id': roleId,
          if (maxWait != null) 'max_wait_ms': maxWait!.inMilliseconds,
        },
      };

  @override
  String toString() => 'ForceDigest(role: $roleId, maxWait: $maxWait)';
}

/// Poll digests across every role in the scenario until they match
/// (per-table) or [timeout] elapses.
///
/// The action is bound to a single [roleId] for dispatch purposes (the
/// runner needs to pick a runtime to call into) but the work itself is
/// cluster-wide: implementations route it to a cross-role inspector
/// rather than per-role state.
@immutable
class WaitForConvergenceAction extends RoleAction {
  final int roleId;
  final Duration timeout;

  const WaitForConvergenceAction({
    required this.roleId,
    required this.timeout,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.crossRoleWaitForConvergence(timeout);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'WaitForConvergence',
        'params': {
          'role_id': roleId,
          'timeout_ms': timeout.inMilliseconds,
        },
      };

  @override
  String toString() =>
      'WaitForConvergence(via role: $roleId, timeout: $timeout)';
}
