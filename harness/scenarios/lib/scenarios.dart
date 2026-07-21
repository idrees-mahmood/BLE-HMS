/// Test-harness scenario DSL and assertion engine.
///
/// Public surface — re-exports the bits scenario authors and runners
/// touch. Internal types (`ActionRecorder`, `RoleHandle`'s private
/// action classes) stay un-exported; tests import `src/...` directly
/// when they need to peek inside.
library;

export 'src/scenario.dart' show scenario, Scenario;
export 'src/role.dart' show Role, RoleKind;
export 'src/scenario_step.dart';
export 'src/assertion/assertion.dart';
export 'src/assertion/primitives.dart';
export 'src/assertion/extended_primitives.dart';
export 'src/assertion/edits_lostlessness.dart';
export 'src/assertion/merkle_bandwidth_ratio.dart';
export 'src/assertion/ripple_depth_bound.dart';
export 'src/assertion/metric_queries.dart';
export 'src/assertion/assertion_runner.dart';
export 'src/runner/scenario_runner.dart';
export 'src/runtime/role_runtime.dart';
export 'src/runtime/cli.dart' show runScenarioCli;
export 'src/builder/scenario_builder.dart';
export 'src/actions/crud_actions.dart';
export 'src/actions/sync_actions.dart';
export 'src/actions/fault_actions.dart';
export 'src/actions/time_actions.dart';
export 'src/registry/scenario_registry.dart'
    show
        kScenarioBuilders,
        scenarioBuilderByName,
        twelveRecordLateJoin,
        divergenceSync;
