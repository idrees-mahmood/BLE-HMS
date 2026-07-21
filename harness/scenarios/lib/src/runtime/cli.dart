/// Standard CLI front-end for a `void main()` in a scenario file.
///
/// Each scenario's `main(List<String> args)` calls
/// `runScenarioCli(myScenarioBuilder(), args)`. Default mode prints
/// the scenario's prose `toString()` and the assertion list — the
/// existing developer-facing output. With `--metadata-only`, prints
/// the widened metadata JSON to stdout and returns; this is how the
/// director's ScenarioWatcher discovers scenarios without executing
/// them.
library;

import 'dart:convert';
import 'dart:io' as io;

import '../scenario.dart';

void runScenarioCli(
  Scenario scenario,
  List<String> args, {
  StringSink? stdout,
}) {
  final out = stdout ?? io.stdout;
  if (args.contains('--metadata-only')) {
    out.writeln(jsonEncode(scenario.toMetadataJson()));
    return;
  }
  out.writeln(scenario);
  out.writeln(
    '  expectations: ${scenario.expectations.map((a) => a.name).toList()}',
  );
}
