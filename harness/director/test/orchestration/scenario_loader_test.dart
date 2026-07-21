import 'dart:io';

import 'package:harness_director/src/orchestration/scenario_loader.dart';
import 'package:test/test.dart';

const _validYaml = '''
name: concurrent-edit-and-add
roles:
  - { id: 1, site: A, kind: sim }
  - { id: 2, site: A, kind: sim }
  - { id: 3, site: B, kind: phone }
duration_seconds: 90
''';

void main() {
  group('ScenarioLoader', () {
    test('parses all fields from a well-formed yaml', () {
      final m = ScenarioLoader.fromYamlString(_validYaml);
      expect(m.name, 'concurrent-edit-and-add');
      expect(m.durationSeconds, 90);
      expect(m.roles, hasLength(3));
      expect(m.roles[0].id, 1);
      expect(m.roles[0].site, 'A');
      expect(m.roles[0].kind, RoleMetadataKind.sim);
      expect(m.roles[2].kind, RoleMetadataKind.phone);
    });

    test('throws FormatException when a required top-level field is missing',
        () {
      const bad = '''
name: x
roles:
  - { id: 1, site: A, kind: sim }
''';
      expect(
        () => ScenarioLoader.fromYamlString(bad),
        throwsA(isA<FormatException>()),
      );
    });

    test('roleById returns the role with the matching id, null otherwise', () {
      final m = ScenarioLoader.fromYamlString(_validYaml);
      expect(m.roleById(2)!.site, 'A');
      expect(m.roleById(3)!.kind, RoleMetadataKind.phone);
      expect(m.roleById(99), isNull);
    });

    test('rolesForSite indexes roles by their site label', () {
      final m = ScenarioLoader.fromYamlString(_validYaml);
      expect(m.rolesForSite('A').map((r) => r.id), [1, 2]);
      expect(m.rolesForSite('B').map((r) => r.id), [3]);
      expect(m.rolesForSite('Z'), isEmpty);
    });

    test('duration_seconds of zero is rejected as invalid', () {
      const bad = '''
name: x
roles:
  - { id: 1, site: A, kind: sim }
duration_seconds: 0
''';
      expect(
        () => ScenarioLoader.fromYamlString(bad),
        throwsA(isA<FormatException>()),
      );
    });

    test('multiple roles per site are preserved and listed in order — fromYaml(File)', () async {
      const yaml = '''
name: many-on-a
roles:
  - { id: 1, site: A, kind: sim }
  - { id: 2, site: A, kind: sim }
  - { id: 3, site: A, kind: phone }
  - { id: 4, site: B, kind: sim }
duration_seconds: 30
''';
      final dir = await Directory.systemTemp.createTemp('scn_loader_');
      addTearDown(() => dir.delete(recursive: true));
      final f = File('${dir.path}/many.scenario.yaml');
      await f.writeAsString(yaml);
      final m = ScenarioLoader.fromYaml(f);
      expect(m.rolesForSite('A'), hasLength(3));
      expect(m.rolesForSite('A').map((r) => r.id), [1, 2, 3]);
      expect(m.sites, ['A', 'B']);
    });

    test('RoleMetadata deviceId defaults to null', () {
      final m = ScenarioLoader.fromYamlString(_validYaml);
      expect(m.roles[0].deviceId, isNull);
    });

    test('existing fromYamlString still parses YAML — back-compat', () {
      const yaml = '''
name: yaml-demo
duration_seconds: 30
roles:
  - id: 1
    site: A
    kind: sim
''';
      final m = ScenarioLoader.fromYamlString(yaml);
      expect(m.name, 'yaml-demo');
      expect(m.description, 'yaml-demo'); // default
      expect(m.faultPlan, isEmpty);
      expect(m.seedPlan, isEmpty);
      expect(m.expectedAssertions, isEmpty);
      expect(m.budgets.messagesMax, isNull);
      expect(m.budgets.e2eP99Ms, isNull);
    });
  });

  group('ScenarioMetadata.fromJsonString', () {
    test('parses widened metadata from runScenarioCli --metadata-only output',
        () {
      const raw = '''
{
  "name": "demo",
  "description": "demo description",
  "duration_seconds": 95,
  "roles": [
    {"id": 1, "site": "A", "kind": "sim", "device_id": "sim-A1"},
    {"id": 2, "site": "B", "kind": "sim"}
  ],
  "fault_plan": [
    {"at_seconds": 5,  "kind": "Partition",     "params": {"role_id": 1, "group_a": [1], "group_b": [2]}},
    {"at_seconds": 65, "kind": "HealPartition", "params": {"role_id": 1}}
  ],
  "seed_plan": [
    {"role_id": 1, "kind": "CreatePatient", "params": {"role_id": 1, "patient_id": "P-1", "first_name": "Alice"}}
  ],
  "expected_assertions": [
    {"primitive": "ConvergesWithin", "params": {"duration_ms": 95000}},
    {"primitive": "MessageCountBelow", "params": {"n": 400}}
  ],
  "budgets": {"messages_max": 400}
}''';
      final m = ScenarioLoader.fromJsonString(raw);
      expect(m.name, 'demo');
      expect(m.description, 'demo description');
      expect(m.durationSeconds, 95);
      expect(m.roles, hasLength(2));
      expect(m.roles[0].id, 1);
      expect(m.roles[0].deviceId, 'sim-A1');
      expect(m.roles[1].deviceId, isNull);
      expect(m.faultPlan, hasLength(2));
      expect(m.faultPlan[0].atSeconds, 5);
      expect(m.faultPlan[0].kind, 'Partition');
      expect(m.seedPlan, hasLength(1));
      expect(m.seedPlan[0].kind, 'CreatePatient');
      expect(m.expectedAssertions, hasLength(2));
      expect(m.expectedAssertions[0].primitive, 'ConvergesWithin');
      expect(m.budgets.messagesMax, 400);
      expect(m.budgets.e2eP99Ms, isNull);
    });

    test('description defaults to name when omitted', () {
      const raw = '''
{
  "name": "x",
  "duration_seconds": 10,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [],
  "seed_plan": [],
  "expected_assertions": [],
  "budgets": {}
}''';
      final m = ScenarioLoader.fromJsonString(raw);
      expect(m.description, 'x');
    });
  });
}
