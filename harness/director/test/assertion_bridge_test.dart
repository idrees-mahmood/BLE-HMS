import 'package:harness_director/src/orchestration/assertion_bridge.dart';
import 'package:harness_director/src/orchestration/scenario_loader.dart';
import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

void main() {
  group('assertionsFromMetadata', () {
    test('builds ConvergesWithin and NoLamportRegressions from metadata', () {
      final metadata = ScenarioLoader.fromJsonString('''
{
  "name": "test",
  "description": "test",
  "duration_seconds": 10,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [],
  "seed_plan": [],
  "expected_assertions": [
    {"primitive": "ConvergesWithin", "params": {"duration_ms": 5000}},
    {"primitive": "NoLamportRegressions", "params": {}}
  ],
  "budgets": {}
}
''');
      final assertions = assertionsFromMetadata(metadata);
      expect(assertions, hasLength(2));
      expect(assertions[0], isA<ConvergesWithin>());
      expect(assertions[1], isA<NoLamportRegressions>());
    });

    test('skips unknown primitive names gracefully', () {
      final metadata = ScenarioLoader.fromJsonString('''
{
  "name": "test",
  "description": "test",
  "duration_seconds": 10,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [],
  "seed_plan": [],
  "expected_assertions": [
    {"primitive": "FuturePrimitive", "params": {}},
    {"primitive": "NoDataLoss", "params": {}}
  ],
  "budgets": {}
}
''');
      final assertions = assertionsFromMetadata(metadata);
      expect(assertions, hasLength(1));
      expect(assertions[0], isA<NoDataLoss>());
    });

    test('empty assertions list produces empty result', () {
      final metadata = ScenarioLoader.fromJsonString('''
{
  "name": "test",
  "description": "test",
  "duration_seconds": 10,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [],
  "seed_plan": [],
  "expected_assertions": [],
  "budgets": {}
}
''');
      expect(assertionsFromMetadata(metadata), isEmpty);
    });
  });
}
