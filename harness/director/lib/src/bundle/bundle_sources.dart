// Inputs the bundle route handler collects before invoking
// `BundleAssembler.assemble`. Decoupling the assembler from direct
// dependencies on `ScenarioWatcher`, `ReportRenderer`, and the
// events SQLite directory lets the assembler be unit-tested without
// standing up the entire director.
//
// The route handler in `server.dart` populates a `BundleSources` from:
//   - `ScenarioWatcher.byId(scenarioId).filePath` → `scenarioSource`
//   - `File(eventsDbPath).readAsBytes()`          → `eventsDbBytes`
//   - `ReportRenderer.render(db, testId)`         → `reportMarkdown`
//   - `RunMetadata` + `RunRegistry`               → `manifest`

import 'bundle_manifest.dart';

class BundleSources {
  /// The scenario's Dart source file, verbatim. Goes into
  /// `scenario.dart` inside the zip. A reviewer can re-run the
  /// scenario by copying this file into `harness/scenarios/example/`
  /// and `dart run` against the same versions in `tool_versions`.
  final String scenarioSource;

  /// Raw bytes of `events_<testId>.db`. Streamed into `events.db`
  /// inside the zip. The route handler refuses to bundle if the
  /// run is still in progress (RunMetadata.endedAt == null) so
  /// these bytes always represent a closed database.
  final List<int> eventsDbBytes;

  /// Rendered Markdown report — output of
  /// `ReportRenderer.render(db, testId)` against the same events.db
  /// above. Pre-rendered so the assembler doesn't need a SQLite
  /// dependency.
  final String reportMarkdown;

  /// All metadata the manifest needs — assembled by the route
  /// handler from its existing types. The assembler never derives
  /// manifest fields from the other sources; if a field's wrong
  /// here it's a bug in the route handler, not the assembler.
  final BundleManifest manifest;

  const BundleSources({
    required this.scenarioSource,
    required this.eventsDbBytes,
    required this.reportMarkdown,
    required this.manifest,
  });
}
