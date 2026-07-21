import 'dart:convert';

import 'package:harness_scenarios/scenarios.dart';
import 'package:test/test.dart';

void main() {
  group('runScenarioCli', () {
    test('default mode prints prose to stdout', () {
      final s = scenario('cli-test', (b) {
        b.role(1, site: 'A', kind: RoleKind.sim);
      });

      final out = StringBuffer();
      runScenarioCli(s, const [], stdout: out);

      final text = out.toString();
      expect(text, contains('Scenario(name: cli-test'));
    });

    test('--metadata-only mode prints toMetadataJson() as JSON', () {
      final s = scenario('cli-meta', (b) {
        b.role(1, site: 'A', kind: RoleKind.sim);
        b.expect(b.convergesWithin(const Duration(seconds: 60)));
      });

      final out = StringBuffer();
      runScenarioCli(s, const ['--metadata-only'], stdout: out);

      final json = jsonDecode(out.toString()) as Map<String, Object?>;
      expect(json['name'], 'cli-meta');
      final assertions =
          (json['expected_assertions']! as List).cast<Map<Object?, Object?>>();
      expect(assertions, hasLength(1));
      expect(assertions[0]['primitive'], 'ConvergesWithin');
    });

    test('--metadata-only does not print the prose', () {
      final s = scenario('mixed', (b) {
        b.role(1, site: 'A', kind: RoleKind.sim);
      });
      final out = StringBuffer();
      runScenarioCli(s, const ['--metadata-only'], stdout: out);
      expect(out.toString(), isNot(contains('Scenario(name: mixed')));
    });
  });
}
