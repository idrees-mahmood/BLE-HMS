/// Top-level [scenario] entry point and the assembled [Scenario] data class.
library;

import 'assertion/assertion.dart';
import 'builder/scenario_builder.dart';
import 'role.dart';
import 'scenario_step.dart';

/// Assembled, immutable scenario produced by `scenario(name, build)`.
///
/// A [Scenario] is purely declarative: it bundles the roles, the timed
/// steps, and the post-test assertions. Execution is the
/// `ScenarioRunner`'s job.
class Scenario {
  /// Human-readable scenario name (e.g. `'two-site-edit-edit'`).
  final String name;

  /// Roles declared by the scenario, keyed by role id.
  final Map<int, Role> roles;

  /// Timed steps in declaration order.
  final List<ScenarioStep> steps;

  /// Assertions to evaluate after the test completes.
  final List<Assertion> expectations;

  Scenario({
    required this.name,
    required Map<int, Role> roles,
    required List<ScenarioStep> steps,
    required List<Assertion> expectations,
  })  : roles = Map<int, Role>.unmodifiable(roles),
        steps = List<ScenarioStep>.unmodifiable(steps),
        expectations = List<Assertion>.unmodifiable(expectations);

  @override
  String toString() => 'Scenario(name: $name, roles: ${roles.length}, '
      'steps: ${steps.length}, expectations: ${expectations.length})';

  /// JSON-serialisable widened metadata used by the director's
  /// ScenarioWatcher to surface predeclared parameters without
  /// executing the scenario.
  Map<String, Object?> toMetadataJson() {
    final maxStepSeconds = steps.isEmpty
        ? 0
        : steps.map((s) => s.at.inSeconds).reduce((a, b) => a > b ? a : b);
    final duration = maxStepSeconds == 0 ? 60 : maxStepSeconds + 1;

    final faultPlan = <Map<String, Object?>>[];
    final seedPlan = <Map<String, Object?>>[];
    for (final step in steps) {
      for (final action in step.actions) {
        if (action.isFault) {
          final desc = action.describe();
          faultPlan.add({
            'at_seconds': step.at.inSeconds,
            ...desc,
          });
        }
        if (step.at == Duration.zero && action.isSeed) {
          final desc = action.describe();
          seedPlan.add({
            'role_id': (desc['params']! as Map)['role_id'],
            'kind': desc['kind'],
            'params': desc['params'],
          });
        }
      }
    }

    final budgets = <String, Object?>{};
    for (final a in expectations) {
      final desc = a.describe();
      switch (desc['primitive']) {
        case 'MessageCountBelow':
          budgets['messages_max'] = (desc['params']! as Map)['n'];
        case 'EndToEndLatencyP99':
          budgets['e2e_p99_ms'] = (desc['params']! as Map)['under_ms'];
      }
    }

    final rolesJson = <Map<String, Object?>>[];
    for (final r in roles.values) {
      rolesJson.add({
        'id': r.id,
        'site': r.site,
        'kind': r.kind.name,
        if (r.deviceId != null) 'device_id': r.deviceId,
        if (r.joinAt > Duration.zero) 'join_at_ms': r.joinAt.inMilliseconds,
      });
    }

    return {
      'name': name,
      // Until scenarios carry descriptions, expose the stable name here too.
      'description': name,
      'duration_seconds': duration,
      'roles': rolesJson,
      'fault_plan': faultPlan,
      'seed_plan': seedPlan,
      'expected_assertions':
          expectations.map((a) => a.describe()).toList(growable: false),
      'budgets': budgets,
    };
  }
}

/// Top-level entry point for the scenario DSL.
///
/// Typical usage:
/// ```dart
/// final demo = scenario('demo', (s) {
///   s.role(1, site: 'A', kind: RoleKind.sim);
///   s.role(2, site: 'B', kind: RoleKind.sim);
///   s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'X');
///   s.at(seconds: 5).parallel([
///     s.role(1).editPatient('P1', firstName: 'X1'),
///     s.role(2).createPatient(firstName: 'Y'),
///   ]);
///   s.expect(s.convergesWithin(seconds(60))); // evaluated by assertion primitives
/// });
/// ```
Scenario scenario(String name, void Function(ScenarioBuilder s) build) {
  final builder = ScenarioBuilder();
  build(builder);
  return Scenario(
    name: name,
    roles: builder.roles,
    steps: builder.steps,
    expectations: builder.expectations,
  );
}
