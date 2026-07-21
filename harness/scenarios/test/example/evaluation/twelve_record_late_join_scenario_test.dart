/// Structural test for `example/evaluation/12-record-late-join.dart`.
///
/// Asserts the scenario builds, declares both roles (role 2 with a
/// non-zero `joinAt`), records 12 `createPatient` steps on role 1,
/// registers the headline five-pack of assertions, and serialises
/// `join_at_ms` for the late-joiner in the director-facing metadata.
///
/// As with the other example-scenario tests, we deliberately do NOT
/// evaluate the assertions — no live SQLite is in play here. The
/// end-to-end convergence smoke lives in
/// `harness/site_runner/test/integration/twelve_record_late_join_test.dart`.
library;

import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

void main() {
  group('12-record-late-join scenario', () {
    test('builds with both roles, role 2 late-joining at 30s', () {
      final built = twelveRecordLateJoin();
      expect(built.name, '12-record-late-join');
      expect(built.roles, hasLength(2));
      expect(built.roles[1]!.site, 'A');
      expect(built.roles[1]!.deviceId, 'sim-A1');
      expect(built.roles[1]!.joinAt, Duration.zero);
      expect(built.roles[2]!.site, 'A');
      expect(built.roles[2]!.deviceId, 'sim-A2');
      expect(built.roles[2]!.joinAt, const Duration(seconds: 30));
    });

    test('records 12 createPatient steps on role 1, one per second', () {
      final built = twelveRecordLateJoin();
      // 12 timed steps (T+0..T+11), one createPatient each, all role 1.
      expect(built.steps, hasLength(12));
      for (var i = 0; i < 12; i++) {
        final step = built.steps[i];
        expect(step.at, Duration(seconds: i),
            reason: 'step $i should be anchored at T+${i}s');
        expect(step.actions, hasLength(1));
        final desc = step.actions.single.describe();
        expect(desc['kind'], 'CreatePatient');
        final params = desc['params']! as Map<String, Object?>;
        expect(params['role_id'], 1);
        expect(params['patient_id'], 'P${i + 1}');
        expect(params['first_name'], 'Patient${i + 1}');
      }
    });

    test('registers the five headline assertions', () {
      final built = twelveRecordLateJoin();
      expect(built.expectations, hasLength(5));
      final names = built.expectations.map((a) => a.name).toList();
      expect(names, contains('converges_within'));
      expect(names, contains('all_roles_agree(patients)'));
      expect(names, anyElement(startsWith('row_count_parity')));
      expect(names, contains('no_lamport_regressions'));
      expect(names, anyElement(startsWith('end_to_end_latency_p99')));
    });

    test('toMetadataJson serialises join_at_ms for the late-joiner', () {
      final json = twelveRecordLateJoin().toMetadataJson();
      final roles = (json['roles']! as List).cast<Map<String, Object?>>();
      expect(roles, hasLength(2));
      final r1 = roles.firstWhere((r) => r['id'] == 1);
      final r2 = roles.firstWhere((r) => r['id'] == 2);
      expect(r1.containsKey('join_at_ms'), isFalse,
          reason: 'role 1 joins immediately; join_at_ms must be omitted');
      expect(r2['join_at_ms'], 30000);
    });
  });
}
