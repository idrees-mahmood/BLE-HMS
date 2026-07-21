/// CLI wrapper for the divergence-sync scenario.
///
/// The executable Scenario lives in
/// `lib/src/registry/scenario_registry.dart` so the director can
/// import it for ActionScheduler dispatch. This file is the
/// `--metadata-only` discovery surface for ScenarioWatcher.
library;

import 'package:harness_scenarios/scenarios.dart';

void main(List<String> args) {
  runScenarioCli(divergenceSync(), args);
}
