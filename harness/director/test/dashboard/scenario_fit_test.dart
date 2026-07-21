import 'package:harness_director/src/dashboard/scenario_fit.dart';
import 'package:harness_director/src/dashboard/site_snapshot.dart';
import 'package:test/test.dart';

SiteSnapshot _snap(String site,
        {bool connected = true,
        int simSlots = 0,
        List<String> phones = const [],
        List<String> esps = const []}) =>
    SiteSnapshot(
      site: site,
      connected: connected,
      simSlots: simSlots,
      attachedPhones: phones,
      availableEsps: esps,
    );

Map<String, Object?> _role(String site, String kind) =>
    {'site': site, 'kind': kind};

void main() {
  group('computeFit', () {
    test('all-fit single sim role with ESP available', () {
      final fit = computeFit(
        roles: [_role('A', 'sim')],
        snapshots: {'A': _snap('A', simSlots: 1, esps: ['esp-A'])},
      );
      expect(fit.fits, isTrue);
      expect(fit.reasons, isEmpty);
      expect(fit.toJson(), {'fits': true, 'reasons': const <String>[]});
    });

    test('missing-site: scenario references a site not in snapshots', () {
      final fit = computeFit(
        roles: [_role('A', 'sim'), _role('C', 'sim')],
        snapshots: {'A': _snap('A', simSlots: 1, esps: ['esp-A'])},
      );
      expect(fit.fits, isFalse);
      expect(fit.reasons, isNotEmpty);
      expect(fit.reasons.join(), contains('C'));
    });

    test('disconnected site: snapshot exists but connected=false', () {
      final fit = computeFit(
        roles: [_role('A', 'sim')],
        snapshots: {
          'A': _snap('A', connected: false, simSlots: 1, esps: ['esp-A'])
        },
      );
      expect(fit.fits, isFalse);
      expect(fit.reasons.join(), contains('not connected'));
    });

    test('sim-overflow: more sim roles than simSlots', () {
      final fit = computeFit(
        roles: [_role('A', 'sim'), _role('A', 'sim'), _role('A', 'sim')],
        snapshots: {'A': _snap('A', simSlots: 2, esps: ['esp-A'])},
      );
      expect(fit.fits, isFalse);
      expect(fit.reasons.join(), contains('3 sim roles'));
      expect(fit.reasons.join(), contains('2 slots'));
    });

    test('no-esp32: sim role at site with empty availableEsps', () {
      final fit = computeFit(
        roles: [_role('A', 'sim')],
        snapshots: {'A': _snap('A', simSlots: 1)},
      );
      expect(fit.fits, isFalse);
      expect(fit.reasons.join(), contains('ESP32'));
    });

    test('phone-only role at site with no ESP fits', () {
      // Phones are not tethered to ESPs; their absence shouldn't block.
      final fit = computeFit(
        roles: [_role('A', 'phone')],
        snapshots: {
          'A': _snap('A', simSlots: 0, phones: ['phone-A']),
        },
      );
      expect(fit.fits, isTrue);
    });

    test('multiple reasons aggregate', () {
      final fit = computeFit(
        roles: [_role('A', 'sim'), _role('B', 'sim'), _role('B', 'sim')],
        snapshots: {
          'A': _snap('A', simSlots: 1), // no ESPs
          'B': _snap('B', simSlots: 1, esps: ['esp-B']), // sim-overflow
        },
      );
      expect(fit.fits, isFalse);
      expect(fit.reasons, hasLength(greaterThanOrEqualTo(2)));
    });
  });
}
