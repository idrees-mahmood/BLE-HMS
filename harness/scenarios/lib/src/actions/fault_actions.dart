/// Fault-injection `RoleAction`s.
///
/// These actions don't manipulate real BLE — they signal the laptop's
/// sim-endpoint stack (or the in-process `MessageBus`) to drop / delay
/// / partition messages. Implementations reuse the
/// `MockBleAdapter.onWrite` and `MockBleAdapter.onRead` hooks so faults
/// inject at the in-memory adapter layer, and the in-process simulator
/// from `mobile-app/lib/testing/` can route mesh-sim faults through the
/// same primitives by mapping `(rate, range, scope)` onto its existing
/// `FaultConfig`.
///
/// The four actions are:
///
///   * [InjectDropAction]      — uniform-or-scoped per-message drop.
///   * [InjectLatencyAction]   — uniform-or-scoped artificial latency.
///   * [PartitionAction]       — split the cluster into two groups.
///   * [HealPartitionAction]   — restore connectivity.
///
/// **FaultConfig design note.** The actions expose a common parameter shape
/// so mesh-sim faults can use the same primitives. The
/// existing `FaultConfig` lives in `mobile-app/lib/testing/fault_config.dart`,
/// which is part of a Flutter app. A path-dep from `harness_scenarios`
/// (a pure-Dart package) onto the Flutter app would force every
/// scenario consumer to pull in flutter — that's the wrong coupling
/// direction. Instead, the action fields here mirror `FaultConfig`'s
/// shape (`dropRate` ⇄ rate, `latencyRange` ⇄ rangeMs, `dropRateByType`
/// ⇄ scope), so an in-process `RoleRuntime` adapter can construct a
/// real `FaultConfig` from these fields without a Flutter dependency.
library;

import 'package:meta/meta.dart';

import '../runtime/role_runtime.dart';
import '../scenario_step.dart';

/// Inject a uniform per-message drop probability on the bound role's
/// outbound traffic for [duration].
///
/// [rate] is in `[0.0, 1.0]`. [scope], if non-null, narrows the fault
/// to a single message-type (e.g. `'data_update'`) or peer id; if
/// null, the drop applies to every routed message.
@immutable
class InjectDropAction extends RoleAction {
  final int roleId;
  final double rate;
  final Duration? duration;
  final String? scope;

  const InjectDropAction({
    required this.roleId,
    required this.rate,
    this.duration,
    this.scope,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.injectDrop(rate, duration: duration, scope: scope);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'InjectDrop',
        'params': {
          'role_id': roleId,
          'rate': rate,
          if (duration != null) 'duration_ms': duration!.inMilliseconds,
          if (scope != null) 'scope': scope,
        },
      };

  @override
  bool get isFault => true;

  @override
  String toString() =>
      'InjectDrop(role: $roleId, rate: $rate, duration: $duration, scope: $scope)';
}

/// Inject artificial latency in `[min, max]` milliseconds (uniform) on
/// the bound role's outbound traffic for [duration]. [scope] narrows
/// the fault as in [InjectDropAction].
@immutable
class InjectLatencyAction extends RoleAction {
  final int roleId;
  final (int, int) rangeMs;
  final Duration? duration;
  final String? scope;

  const InjectLatencyAction({
    required this.roleId,
    required this.rangeMs,
    this.duration,
    this.scope,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.injectLatency(rangeMs, duration: duration, scope: scope);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'InjectLatency',
        'params': {
          'role_id': roleId,
          'range_ms': [rangeMs.$1, rangeMs.$2],
          if (duration != null) 'duration_ms': duration!.inMilliseconds,
          if (scope != null) 'scope': scope,
        },
      };

  @override
  bool get isFault => true;

  @override
  String toString() =>
      'InjectLatency(role: $roleId, rangeMs: $rangeMs, duration: $duration, scope: $scope)';
}

/// Partition the cluster into two groups by role-id; sim endpoints
/// route only within each group.
///
/// Like [WaitForConvergenceAction], the action is bound to a single
/// [roleId] for dispatch purposes (the runner needs a runtime to call
/// into) but the work itself is cluster-wide. Implementations route it
/// to the shared cross-role inspector via [RoleRuntime.partition].
@immutable
class PartitionAction extends RoleAction {
  final int roleId;
  final List<int> groupA;
  final List<int> groupB;

  const PartitionAction({
    required this.roleId,
    required this.groupA,
    required this.groupB,
  });

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.partition(groupA, groupB);
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'Partition',
        'params': {
          'role_id': roleId,
          'group_a': groupA,
          'group_b': groupB,
        },
      };

  @override
  bool get isFault => true;

  @override
  String toString() =>
      'Partition(via role: $roleId, groupA: $groupA, groupB: $groupB)';
}

/// Heal a partition installed by [PartitionAction]. No-op when the
/// cluster is already healed. Cluster-wide; routed via the bound
/// role's runtime.
@immutable
class HealPartitionAction extends RoleAction {
  final int roleId;

  const HealPartitionAction({required this.roleId});

  @override
  Future<void> execute(RoleRuntime runtime) {
    return runtime.healPartition();
  }

  @override
  Map<String, Object?> describe() => {
        'kind': 'HealPartition',
        'params': {
          'role_id': roleId,
        },
      };

  @override
  bool get isFault => true;

  @override
  String toString() => 'HealPartition(via role: $roleId)';
}
