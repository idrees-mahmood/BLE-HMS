/// Assertion interface and result data class for the scenario engine.
///
/// An [Assertion] is a pure function over the per-test events database
/// (`events_{test_id}.db`) that produces an [AssertionResult]. Phase 4
/// ships only the abstract surface plus the result type; concrete
/// primitives include `ConvergesWithin` and `AllRolesAgree`.
library;

import 'package:meta/meta.dart';
import 'package:sqlite3/sqlite3.dart';

/// Pure-function assertion over the recorded events of a single test.
///
/// Implementations MUST be deterministic given the same database state
/// and SHOULD return promptly — they are evaluated synchronously by the
/// `AssertionRunner` once the test has finished and the DB is sealed.
abstract class Assertion {
  /// Stable, human-readable identifier used in reports and as the
  /// `assertion` event row's `name` column.
  String get name;

  /// Evaluate this assertion against [db] for the test identified by
  /// [testId]. Implementations should not mutate [db].
  AssertionResult evaluate(Database db, String testId);

  /// Returns a JSON-serialisable description of this assertion, used
  /// by Scenario.toMetadataJson() so the director's ScenarioWatcher
  /// can surface predeclared assertion thresholds without executing
  /// the scenario. Shape: `{primitive: 'CamelCaseName', params: {...}}`.
  Map<String, Object?> describe();
}

/// Outcome of evaluating an [Assertion].
///
/// Use [AssertionResult.pass] when the assertion holds (with an
/// optional [diagnostic] for additional context) and
/// [AssertionResult.fail] otherwise. The [metrics] map carries
/// structured numeric / string evidence (e.g. measured P99 latency,
/// converging digest count) that the report renderer surfaces.
@immutable
class AssertionResult {
  /// Whether the assertion holds.
  final bool pass;

  /// Free-form diagnostic; empty for vanilla passes.
  final String diagnostic;

  /// Structured evidence metrics; empty for vanilla passes.
  final Map<String, Object?> metrics;

  /// Successful assertion; [diagnostic] is optional context.
  const AssertionResult.pass([this.diagnostic = ''])
      : pass = true,
        metrics = const <String, Object?>{};

  /// Failed assertion; [diagnostic] is required, [metrics] optional.
  const AssertionResult.fail(
    this.diagnostic, {
    this.metrics = const <String, Object?>{},
  }) : pass = false;

  @override
  String toString() => pass
      ? 'AssertionResult.pass(${diagnostic.isEmpty ? '' : diagnostic})'
      : 'AssertionResult.fail($diagnostic, metrics: $metrics)';
}
