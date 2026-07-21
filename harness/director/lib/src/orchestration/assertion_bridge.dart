import 'package:harness_scenarios/scenarios.dart';
import 'package:sqlite3/sqlite3.dart';

import 'scenario_loader.dart';

List<Assertion> assertionsFromMetadata(ScenarioMetadata metadata) {
  final result = <Assertion>[];
  for (final entry in metadata.expectedAssertions) {
    final a = _build(entry.primitive, entry.params);
    if (a != null) result.add(a);
  }
  return result;
}

Assertion? _build(String primitive, Map<String, Object?> params) {
  return switch (primitive) {
    'ConvergesWithin' => ConvergesWithin(
        Duration(milliseconds: _int(params, 'duration_ms', 30000))),
    'AllRolesAgree' => AllRolesAgree(_str(params, 'table', 'patients')),
    'RowConverges' => RowConverges(_str(params, 'row_id', '')),
    'NoDataLoss' => NoDataLoss(),
    'EndToEndLatencyP99' => EndToEndLatencyP99(
        under: Duration(milliseconds: _int(params, 'under_ms', 5000))),
    'NoLamportRegressions' => NoLamportRegressions(),
    'MessageCountBelow' => MessageCountBelow(_int(params, 'n', 10000)),
    'TombstoneWins' => TombstoneWins(),
    'NoStuckFullResend' => NoStuckFullResend(),
    'EditsLostlessness' => EditsLostlessness(),
    'RippleDepthBound' => RippleDepthBound(bound: _int(params, 'max_hops', 3)),
    'MerkleBandwidthRatio' => MerkleBandwidthRatio(
        ratio: _double(params, 'max_ratio', 0.5)),
    'MeshFanOutEfficiency' => MeshFanOutEfficiency(
        min: _double(params, 'min_ratio', 0.5)),
    'AntiEntropyRoundCount' => AntiEntropyRoundCount(
        below: _int(params, 'max_rounds', 10)),
    'BandwidthBudget' => BandwidthBudget(
        below: _int(params, 'max_bytes', 1000000)),
    'PerTableConvergence' => PerTableConvergence(
        _str(params, 'table', 'patients')),
    'ConflictResolutionDeterminism' => ConflictResolutionDeterminism(),
    'TombstoneFinality' => TombstoneFinality(),
    'DigestRoundCooldownObserved' => DigestRoundCooldownObserved(
        Duration(milliseconds: _int(params, 'cooldown_ms', 5000))),
    'DataUpdateOrderingPerSender' => DataUpdateOrderingPerSender(),
    'NoBufferOverflow' => NoBufferOverflow(),
    'RowCountParity' => RowCountParity(
        table: _str(params, 'table', 'patients'),
        expected: _int(params, 'expected', 0)),
    _ => null,
  };
}

int _int(Map<String, Object?> p, String key, int fallback) {
  final v = p[key];
  return v is int ? v : fallback;
}

double _double(Map<String, Object?> p, String key, double fallback) {
  final v = p[key];
  if (v is double) return v;
  if (v is int) return v.toDouble();
  return fallback;
}

String _str(Map<String, Object?> p, String key, String fallback) {
  final v = p[key];
  return v is String ? v : fallback;
}

({Database db, List<AssertionResult> results}) runAssertions({
  required String testId,
  required String dbDir,
  required ScenarioMetadata metadata,
}) {
  final dbPath = '$dbDir/events_$testId.db';
  final db = sqlite3.open(dbPath);
  final assertions = assertionsFromMetadata(metadata);
  if (assertions.isEmpty) {
    return (db: db, results: const <AssertionResult>[]);
  }
  final runner = AssertionRunner(db: db, testId: testId);
  final results = runner.run(assertions);
  return (db: db, results: results);
}
