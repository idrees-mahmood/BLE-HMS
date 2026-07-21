// harness/site_runner/test/site_config_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/site_config.dart';

void main() {
  group('SiteConfig', () {
    const yaml = '''
site: A
sim_slots: 2
attached_phones:
  - device_id: phone-uuid-1
home_pc:
  url: https://hms-test.example.dev
  token: shared-secret
''';

    test('parses all fields', () {
      final c = SiteConfig.parseYaml(yaml);
      expect(c.site, 'A');
      expect(c.simSlots, 2);
      expect(c.attachedPhones.single.deviceId, 'phone-uuid-1');
      expect(c.homePc.url, 'https://hms-test.example.dev');
      expect(c.homePc.token, 'shared-secret');
    });

    test('attached_phones may be omitted', () {
      const noPhones = '''
site: B
sim_slots: 3
home_pc:
  url: x
  token: y
''';
      final c = SiteConfig.parseYaml(noPhones);
      expect(c.attachedPhones, isEmpty);
    });

    test('throws on missing required field', () {
      const incomplete = '''
site: B
home_pc:
  url: x
  token: y
''';
      expect(() => SiteConfig.parseYaml(incomplete), throwsArgumentError);
    });

    test('interpolates \${VAR} from the supplied env map', () {
      const withEnv = '''
site: A
sim_slots: 2
home_pc:
  url: \${HOME_PC_URL}
  token: \${HOME_PC_TOKEN}
''';
      final c = SiteConfig.parseYaml(
        withEnv,
        env: const {
          'HOME_PC_URL': 'https://hms-test.example.dev',
          'HOME_PC_TOKEN': 'real-secret',
        },
      );
      expect(c.homePc.url, 'https://hms-test.example.dev');
      expect(c.homePc.token, 'real-secret');
    });

    test('throws when an interpolated env var is unset', () {
      const withEnv = '''
site: A
sim_slots: 2
home_pc:
  url: x
  token: \${MISSING_TOKEN}
''';
      expect(
        () => SiteConfig.parseYaml(withEnv, env: const {}),
        throwsArgumentError,
      );
    });
  });
}
