/// Internal collector used by [ScenarioBuilder] to gather steps as
/// they are declared by the DSL.
///
/// Not part of the public API: scenario authors interact through
/// `s.seed(...)`, `s.at(...).parallel([...])`, `s.role(N).<action>(...)`,
/// and the recorder is the bookkeeping layer underneath.
library;

import '../scenario_step.dart';

/// Append-only buffer of [ScenarioStep]s, in declaration order.
class ActionRecorder {
  final List<ScenarioStep> _steps = <ScenarioStep>[];

  /// All steps recorded so far, in the order they were added.
  List<ScenarioStep> get steps => List<ScenarioStep>.unmodifiable(_steps);

  /// Append [step] to the buffer. Returns the same step for chaining.
  ScenarioStep add(ScenarioStep step) {
    _steps.add(step);
    return step;
  }
}
