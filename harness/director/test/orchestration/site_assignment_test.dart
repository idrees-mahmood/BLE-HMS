import 'package:harness_director/src/orchestration/run_registry.dart';
import 'package:harness_director/src/orchestration/scenario_loader.dart';
import 'package:harness_director/src/orchestration/site_assignment.dart';
import 'package:test/test.dart';

RegisteredLaptop _laptop(String site,
        {int simSlots = 0,
        List<String> phones = const [],
        List<String> esps = const []}) =>
    RegisteredLaptop(
        site: site,
        simSlots: simSlots,
        attachedPhones: phones,
        availableEsps: esps);

RoleMetadata _role(int id, String site, RoleMetadataKind kind,
        {String? deviceId}) =>
    RoleMetadata(id: id, site: site, kind: kind, deviceId: deviceId);

void main() {
  group('assignRolesToSites', () {
    test('empty roles → empty map', () {
      final result = assignRolesToSites([], {});
      expect(result, isEmpty);
    });

    test('single-site single-role happy path', () {
      final result = assignRolesToSites(
        [_role(1, 'A', RoleMetadataKind.sim)],
        {
          'A': _laptop('A', simSlots: 1, esps: ['esp-A'])
        },
      );
      expect(result.keys, ['A']);
      expect(result['A'], hasLength(1));
      expect(result['A']!.first.roleId, 1);
      expect(result['A']!.first.kind, 'sim');
      expect(result['A']!.first.deviceId, isNull);
    });

    test('multi-site, multi-role groups by site', () {
      final result = assignRolesToSites(
        [
          _role(1, 'A', RoleMetadataKind.sim),
          _role(2, 'B', RoleMetadataKind.phone, deviceId: 'phone-B'),
          _role(3, 'A', RoleMetadataKind.esp32, deviceId: 'esp-A'),
        ],
        {
          'A': _laptop('A', simSlots: 1, phones: [], esps: ['esp-A']),
          'B': _laptop('B', phones: ['phone-B']),
        },
      );
      expect(result.keys, ['A', 'B']);
      expect(result['A']!.map((a) => a.roleId).toList(), [1, 3]);
      expect(result['B']!.map((a) => a.roleId).toList(), [2]);
      expect(result['A']![1].deviceId, 'esp-A');
      expect(result['B']![0].deviceId, 'phone-B');
    });

    test('throws NoSiteAvailable when a role names a missing site', () {
      expect(
        () => assignRolesToSites(
          [
            _role(1, 'A', RoleMetadataKind.sim),
            _role(2, 'C', RoleMetadataKind.sim),
          ],
          {'A': _laptop('A')},
        ),
        throwsA(isA<NoSiteAvailable>().having(
          (e) => e.missing,
          'missing',
          [const MissingSite(roleId: 2, site: 'C', kind: 'sim')],
        )),
      );
    });

    test('collects all missing-site errors before throwing', () {
      try {
        assignRolesToSites(
          [
            _role(1, 'A', RoleMetadataKind.sim),
            _role(2, 'C', RoleMetadataKind.phone, deviceId: 'p-C'),
            _role(3, 'D', RoleMetadataKind.esp32, deviceId: 'e-D'),
          ],
          {'A': _laptop('A')},
        );
        fail('should have thrown');
      } on NoSiteAvailable catch (e) {
        expect(e.missing, hasLength(2));
        expect(e.missing[0],
            const MissingSite(roleId: 2, site: 'C', kind: 'phone'));
        expect(e.missing[1],
            const MissingSite(roleId: 3, site: 'D', kind: 'esp32'));
        expect(e.availableSites, ['A']);
      }
    });

    test('laptops with no roles are absent from the result', () {
      final result = assignRolesToSites(
        [_role(1, 'A', RoleMetadataKind.sim)],
        {
          'A': _laptop('A', simSlots: 1, esps: ['esp-A']),
          'B': _laptop('B', simSlots: 1, esps: ['esp-B']),
        },
      );
      expect(result.keys, ['A']);
      expect(result.containsKey('B'), isFalse,
          reason: 'unused laptops should not appear in the assignment map');
    });

    test('result map iteration order follows laptops insertion order', () {
      // Different insertion orders produce different iteration orders.
      final laptopsBA = <String, RegisteredLaptop>{
        'B': _laptop('B', simSlots: 1, esps: ['esp-B']),
        'A': _laptop('A', simSlots: 1, esps: ['esp-A']),
      };
      final result = assignRolesToSites(
        [
          _role(1, 'A', RoleMetadataKind.sim),
          _role(2, 'B', RoleMetadataKind.sim),
        ],
        laptopsBA,
      );
      expect(result.keys.toList(), ['B', 'A'],
          reason: 'outer ordering follows laptops Map, not role declaration');
    });
  });

  group('NoCapacity', () {
    test('sim_slots_exceeded: more sim roles than simSlots', () {
      expect(
        () => assignRolesToSites(
          [
            _role(1, 'A', RoleMetadataKind.sim),
            _role(2, 'A', RoleMetadataKind.sim),
            _role(3, 'A', RoleMetadataKind.sim),
          ],
          {
            'A': _laptop('A', simSlots: 2, esps: ['esp-A'])
          },
        ),
        throwsA(isA<NoCapacity>()
            .having((e) => e.shortfalls, 'shortfalls', hasLength(1))
            .having((e) => e.shortfalls.first.reason, 'reason',
                'sim_slots_exceeded')
            .having((e) => e.shortfalls.first.requested, 'requested', 3)
            .having((e) => e.shortfalls.first.available, 'available', 2)
            .having((e) => e.shortfalls.first.site, 'site', 'A')
            .having((e) => e.availableSites, 'availableSites', ['A'])),
      );
    });

    test('no_esp32: sim role at a site with no available ESPs', () {
      expect(
        () => assignRolesToSites(
          [_role(1, 'A', RoleMetadataKind.sim)],
          {'A': _laptop('A', simSlots: 1)},
        ),
        throwsA(isA<NoCapacity>()
            .having((e) => e.shortfalls, 'shortfalls', hasLength(1))
            .having((e) => e.shortfalls.first.reason, 'reason', 'no_esp32')
            .having((e) => e.shortfalls.first.site, 'site', 'A')
            .having((e) => e.shortfalls.first.available, 'available', 0)),
      );
    });

    test('non-sim roles do not require ESP', () {
      // Phone-only site without ESPs should not trigger no_esp32.
      final result = assignRolesToSites(
        [_role(1, 'A', RoleMetadataKind.phone, deviceId: 'phone-A')],
        {
          'A': _laptop('A', simSlots: 0, phones: ['phone-A']),
        },
      );
      expect(result['A'], hasLength(1));
    });

    test('aggregates shortfalls across sites before throwing', () {
      try {
        assignRolesToSites(
          [
            _role(1, 'A', RoleMetadataKind.sim),
            _role(2, 'A', RoleMetadataKind.sim),
            _role(3, 'B', RoleMetadataKind.sim),
          ],
          {
            'A': _laptop('A', simSlots: 1, esps: ['esp-A']),
            'B': _laptop('B', simSlots: 1),
          },
        );
        fail('should have thrown');
      } on NoCapacity catch (e) {
        // A: sim_slots_exceeded (2 > 1), B: no_esp32 (sim w/ no ESP).
        expect(e.shortfalls, hasLength(2));
        final reasons =
            e.shortfalls.map((s) => '${s.site}:${s.reason}').toSet();
        expect(reasons, containsAll(['A:sim_slots_exceeded', 'B:no_esp32']));
      }
    });

    test('CapacityShortfall.toJson shape', () {
      const cs = CapacityShortfall(
          site: 'A', reason: 'no_esp32', requested: 1, available: 0);
      expect(cs.toJson(), {
        'site': 'A',
        'reason': 'no_esp32',
        'requested': 1,
        'available': 0,
      });
    });
  });

  group('MissingSite', () {
    test('toJson shape', () {
      const m = MissingSite(roleId: 7, site: 'X', kind: 'phone');
      expect(m.toJson(), {'role_id': 7, 'site': 'X', 'kind': 'phone'});
    });

    test('equality + hashCode', () {
      const a = MissingSite(roleId: 1, site: 'A', kind: 'sim');
      const b = MissingSite(roleId: 1, site: 'A', kind: 'sim');
      const c = MissingSite(roleId: 2, site: 'A', kind: 'sim');
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });
  });
}
