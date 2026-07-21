/// Structural test for `example/evaluation/divergence-sync.dart`.
///
/// Asserts the scenario builds, declares both roles (role 2 with a
/// non-zero `joinAt`), records the 1 createPatient at T+0 followed by
/// 10 createRecord diagnostics at T+1..T+10, registers the five
/// assertions including BOTH row-count parities (patient + medical_records),
/// and serialises `join_at_ms` for the late-joiner in the metadata.
///
/// Does NOT evaluate assertions — no live SQLite is in play here. The
/// end-to-end convergence is validated by the hardware smoke run.
library;

import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

void main() {
  group('divergence-sync scenario', () {
    test('builds with both roles, role 2 late-joining at 20s', () {
      final built = divergenceSync();
      expect(built.name, 'divergence-sync');
      expect(built.roles, hasLength(2));
      expect(built.roles[1]!.site, 'A');
      expect(built.roles[1]!.deviceId, 'sim-test-1');
      expect(built.roles[1]!.joinAt, Duration.zero);
      expect(built.roles[2]!.site, 'A');
      expect(built.roles[2]!.deviceId, 'sim-test-2');
      expect(built.roles[2]!.joinAt, const Duration(seconds: 20));
    });

    test(
        'records 1 createPatient at T+0 followed by 10 createRecord '
        'diagnostics at T+1..T+10, all on role 1', () {
      final built = divergenceSync();
      // 11 timed steps total: 1 patient + 10 diagnostics.
      expect(built.steps, hasLength(11));

      final patientStep = built.steps[0];
      expect(patientStep.at, Duration.zero);
      expect(patientStep.actions, hasLength(1));
      final patientDesc = patientStep.actions.single.describe();
      expect(patientDesc['kind'], 'CreatePatient');
      final patientParams = patientDesc['params']! as Map<String, Object?>;
      expect(patientParams['role_id'], 1);
      expect(patientParams['patient_id'], 'div-P1');

      for (var i = 0; i < 10; i++) {
        final step = built.steps[i + 1];
        expect(step.at, Duration(seconds: i + 1),
            reason: 'diagnostic $i should be anchored at T+${i + 1}s');
        expect(step.actions, hasLength(1));
        final desc = step.actions.single.describe();
        expect(desc['kind'], 'CreateRecord');
        final params = desc['params']! as Map<String, Object?>;
        expect(params['role_id'], 1);
        expect(params['record_id'], 'div-R${i + 1}');
        expect(params['patient_id'], 'div-P1');
        expect(params['record_type'], 'diagnosis');
        expect(params['status'], 'active');
        // recordData is deterministic — same index ⇒ same content.
        expect(params['record_data'], startsWith('Diagnosis #${i + 1}:'),
            reason: 'recordData must echo the index');
      }
    });

    test('cycles severity through {mild, moderate, severe}', () {
      final built = divergenceSync();
      final severities = <String>[];
      for (var i = 1; i <= 10; i++) {
        final desc = built.steps[i].actions.single.describe();
        final params = desc['params']! as Map<String, Object?>;
        severities.add(params['severity']! as String);
      }
      expect(severities, [
        'mild',
        'moderate',
        'severe',
        'mild',
        'moderate',
        'severe',
        'mild',
        'moderate',
        'severe',
        'mild',
      ]);
    });

    test('registers five assertions including BOTH row-count parities', () {
      final built = divergenceSync();
      expect(built.expectations, hasLength(5));
      final names = built.expectations.map((a) => a.name).toList();
      expect(names, contains('converges_within'));
      expect(names, contains('all_roles_agree(patients)'));
      expect(names, contains('no_lamport_regressions'));
      // Two row_count_parity entries — one per table.
      final parities =
          names.where((n) => n.startsWith('row_count_parity')).toList();
      expect(parities, hasLength(2),
          reason: 'scenario must assert parity on both patient and '
              'medical_records tables');
    });

    test('toMetadataJson serialises join_at_ms for the late-joiner', () {
      final json = divergenceSync().toMetadataJson();
      final roles = (json['roles']! as List).cast<Map<String, Object?>>();
      expect(roles, hasLength(2));
      final r1 = roles.firstWhere((r) => r['id'] == 1);
      final r2 = roles.firstWhere((r) => r['id'] == 2);
      expect(r1.containsKey('join_at_ms'), isFalse,
          reason: 'role 1 joins immediately; join_at_ms must be omitted');
      expect(r2['join_at_ms'], 20000);
    });

    test('registry exposes divergenceSync under the canonical key', () {
      expect(kScenarioBuilders.containsKey('divergence-sync'), isTrue);
      final built = scenarioBuilderByName('divergence-sync');
      expect(built, isNotNull);
      expect(built!.name, 'divergence-sync');
    });
  });
}
