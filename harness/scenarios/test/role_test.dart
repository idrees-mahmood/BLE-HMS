import 'package:harness_scenarios/src/role.dart';
import 'package:test/test.dart';

void main() {
  group('Role', () {
    test('instantiates with required fields and defaults deviceId to null',
        () {
      const role = Role(id: 1, site: 'A', kind: RoleKind.sim);

      expect(role.id, 1);
      expect(role.site, 'A');
      expect(role.kind, RoleKind.sim);
      expect(role.deviceId, isNull);
    });

    test('value-equality + hashCode based on all fields', () {
      const a = Role(id: 1, site: 'A', kind: RoleKind.sim, deviceId: 'd1');
      const b = Role(id: 1, site: 'A', kind: RoleKind.sim, deviceId: 'd1');
      const differentId =
          Role(id: 2, site: 'A', kind: RoleKind.sim, deviceId: 'd1');
      const differentSite =
          Role(id: 1, site: 'B', kind: RoleKind.sim, deviceId: 'd1');
      const differentKind =
          Role(id: 1, site: 'A', kind: RoleKind.phone, deviceId: 'd1');
      const differentDevice =
          Role(id: 1, site: 'A', kind: RoleKind.sim, deviceId: 'd2');

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(differentId)));
      expect(a, isNot(equals(differentSite)));
      expect(a, isNot(equals(differentKind)));
      expect(a, isNot(equals(differentDevice)));
    });

    test('toMap serialises all fields including null deviceId', () {
      const withDevice =
          Role(id: 7, site: 'B', kind: RoleKind.esp32, deviceId: 'esp-7');
      const withoutDevice = Role(id: 3, site: 'A', kind: RoleKind.phone);

      expect(withDevice.toMap(), <String, Object?>{
        'id': 7,
        'site': 'B',
        'kind': 'esp32',
        'deviceId': 'esp-7',
      });
      expect(withoutDevice.toMap(), <String, Object?>{
        'id': 3,
        'site': 'A',
        'kind': 'phone',
        'deviceId': null,
      });
    });
  });

  group('Role.joinAt', () {
    test('defaults to Duration.zero', () {
      const r = Role(id: 1, site: 'A', kind: RoleKind.sim);
      expect(r.joinAt, Duration.zero);
    });

    test('carries a non-zero joinAt', () {
      const r = Role(
          id: 2,
          site: 'A',
          kind: RoleKind.sim,
          joinAt: Duration(seconds: 30));
      expect(r.joinAt, const Duration(seconds: 30));
    });

    test('toMap emits joinAtMs when nonzero', () {
      const r = Role(
          id: 2,
          site: 'A',
          kind: RoleKind.sim,
          joinAt: Duration(seconds: 30));
      expect(r.toMap()['joinAtMs'], 30000);
    });

    test('toMap omits joinAtMs when zero', () {
      const r = Role(id: 1, site: 'A', kind: RoleKind.sim);
      expect(r.toMap().containsKey('joinAtMs'), isFalse);
    });
  });
}
