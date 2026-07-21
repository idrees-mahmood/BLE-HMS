/// Timed step in a scenario timeline.
library;

import 'runtime/role_runtime.dart';

/// A single timed point in a scenario's execution timeline.
///
/// All [actions] for a step fire in parallel at wall-clock time
/// `anchor + at`; the [name] is human-readable for reporting.
class ScenarioStep {
  /// Offset from the scenario anchor at which [actions] fire.
  final Duration at;

  /// Human-readable label, e.g. `'T+5s edit'`.
  final String name;

  /// Actions to dispatch in parallel at [at]; preserved in declaration order.
  final List<RoleAction> actions;

  const ScenarioStep({
    required this.at,
    required this.name,
    required this.actions,
  });

  @override
  String toString() =>
      'ScenarioStep(at: $at, name: $name, actions: ${actions.length})';
}

/// Abstract base for any single action a role can perform inside a
/// [ScenarioStep].
///
/// Concrete actions (e.g. `CreatePatientAction`, `EditPatientAction`)
/// are emitted by the scenario builder's `RoleHandle` and executed by
/// the [ScenarioRunner] via [execute], passing in the [RoleRuntime]
/// bound to the action's role.
abstract class RoleAction {
  const RoleAction();

  /// Run this action against [runtime]. Must be idempotent on cancel.
  Future<void> execute(RoleRuntime runtime);

  /// JSON-serialisable description used by Scenario.toMetadataJson().
  /// Shape: `{kind: 'CamelCaseName', params: {role_id, ...}}`.
  /// Required params (role_id and any non-nullable constructor args)
  /// are always present; optional params are omitted when null so
  /// the JSON cleanly shows only what the scenario actually pinned.
  Map<String, Object?> describe();

  /// True for actions that represent fault-injection events — used by
  /// Scenario.toMetadataJson() to populate fault_plan. Defaults to
  /// false; override in fault-action subclasses.
  bool get isFault => false;

  /// True for actions that represent data seeding (T+0 row creates) —
  /// used by Scenario.toMetadataJson() to populate seed_plan. Defaults
  /// to false; override in seed-eligible subclasses (only the Create*
  /// CRUD variants — Edit/Delete never seed).
  bool get isSeed => false;
}
