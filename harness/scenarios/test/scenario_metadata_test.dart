import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

void main() {
  group('Scenario.toMetadataJson()', () {
    test('full coverage fixture', () {
      final s = scenario('demo-meta', (b) {
        b.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
        b.role(2, site: 'B', kind: RoleKind.sim);

        b.seed(role: 1).createPatient(patientId: 'P-1', firstName: 'Alice');
        b.seed(role: 2).createVital(patientId: 'P-1', temperature: 36.8);

        b.at(seconds: 5).parallel([
          const PartitionAction(roleId: 1, groupA: [1], groupB: [2]),
        ]);
        b.at(seconds: 10).parallel([
          b.role(1).editPatient('P-1', firstName: 'A1'),
        ]);
        b.at(seconds: 65).parallel([
          const HealPartitionAction(roleId: 1),
        ]);

        b.expect(b.convergesWithin(const Duration(seconds: 95)));
        b.expect(b.messageCountBelow(400));
        b.expect(b.endToEndLatencyP99(under: const Duration(seconds: 5)));
      });

      final m = s.toMetadataJson();

      expect(m['name'], 'demo-meta');
      expect(m['description'], 'demo-meta');
      expect(m['duration_seconds'], greaterThanOrEqualTo(66));

      final roles = (m['roles']! as List).cast<Map<Object?, Object?>>();
      expect(roles, hasLength(2));
      expect(roles[0]['id'], 1);
      expect(roles[0]['site'], 'A');
      expect(roles[0]['kind'], 'sim');
      expect(roles[0]['device_id'], 'sim-A1');
      expect(roles[1].containsKey('device_id'), isFalse,
          reason: 'device_id omitted when null');

      final faults = (m['fault_plan']! as List).cast<Map<Object?, Object?>>();
      expect(faults.map((f) => f['kind']).toList(),
          ['Partition', 'HealPartition']);
      expect(faults[0]['at_seconds'], 5);
      expect(faults[1]['at_seconds'], 65);

      final seeds = (m['seed_plan']! as List).cast<Map<Object?, Object?>>();
      expect(seeds.map((s) => s['kind']).toList(),
          ['CreatePatient', 'CreateVital']);

      final assertions =
          (m['expected_assertions']! as List).cast<Map<Object?, Object?>>();
      expect(
        assertions.map((a) => a['primitive']).toList(),
        ['ConvergesWithin', 'MessageCountBelow', 'EndToEndLatencyP99'],
      );

      final budgets =
          (m['budgets']! as Map<Object?, Object?>).cast<String, Object?>();
      expect(budgets['messages_max'], 400);
      expect(budgets['e2e_p99_ms'], 5000);
    });

    test('empty scenario produces stable defaults', () {
      final s = scenario('empty', (b) {
        b.role(1, site: 'A', kind: RoleKind.sim);
      });
      final m = s.toMetadataJson();
      expect(m['name'], 'empty');
      expect(m['description'], 'empty');
      expect((m['fault_plan']! as List).isEmpty, isTrue);
      expect((m['seed_plan']! as List).isEmpty, isTrue);
      expect((m['expected_assertions']! as List).isEmpty, isTrue);
      expect((m['budgets']! as Map).isEmpty, isTrue);
      expect(m['duration_seconds'], 60);
    });

    test('includes join_at_ms per role when nonzero', () {
      final s = scenario('joinat-meta', (b) {
        b.role(1, site: 'A', kind: RoleKind.sim);
        b.role(2,
            site: 'A', kind: RoleKind.sim, joinAt: const Duration(seconds: 30));
      });
      final json = s.toMetadataJson();
      final roles = (json['roles']! as List).cast<Map<String, Object?>>();
      expect(roles[0].containsKey('join_at_ms'), isFalse);
      expect(roles[1]['join_at_ms'], 30000);
    });
  });
}
