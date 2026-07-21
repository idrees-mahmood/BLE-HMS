import 'package:harness_director/src/dashboard/site_snapshot.dart';
import 'package:test/test.dart';

void main() {
  group('SiteSnapshot', () {
    test('toJson with all fields populated', () {
      const s = SiteSnapshot(
        site: 'A',
        connected: true,
        clockOffsetMs: 47,
        simSlots: 2,
        attachedPhones: ['phone-A'],
        availableEsps: ['esp32-A'],
      );
      expect(s.toJson(), {
        'site': 'A',
        'connected': true,
        'clock_offset_ms': 47,
        'sim_slots': 2,
        'attached_phones': ['phone-A'],
        'available_esps': ['esp32-A'],
      });
    });

    test('toJson omits clock_offset_ms and available_esps when empty', () {
      const s = SiteSnapshot(
        site: 'A',
        connected: false,
        simSlots: 0,
        attachedPhones: [],
      );
      final json = s.toJson();
      expect(json.containsKey('clock_offset_ms'), isFalse);
      expect(json.containsKey('available_esps'), isFalse);
      expect(json['connected'], false);
    });

    test('equality + hashCode', () {
      const a = SiteSnapshot(
        site: 'A', connected: true, simSlots: 2, attachedPhones: [],
      );
      const b = SiteSnapshot(
        site: 'A', connected: true, simSlots: 2, attachedPhones: [],
      );
      const c = SiteSnapshot(
        site: 'B', connected: true, simSlots: 2, attachedPhones: [],
      );
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });
  });
}
