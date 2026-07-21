import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('Clocks', () {
    test('wallTimeMs returns roughly current epoch ms', () {
      final t = wallTimeMs();
      // Sanity bound: between 2026-01-01 and 2099-01-01.
      expect(t, greaterThan(1767225600000));
      expect(t, lessThan(4070908800000));
    });

    test('monotonicUs is non-decreasing across rapid calls', () {
      final a = monotonicUs();
      final b = monotonicUs();
      expect(b, greaterThanOrEqualTo(a));
    });

    test('monotonicUs reports microseconds, not milliseconds', () async {
      // After ~2 ms of waiting, monotonic should advance > 1500 microseconds.
      final a = monotonicUs();
      await Future<void>.delayed(const Duration(milliseconds: 2));
      final b = monotonicUs();
      expect(b - a, greaterThan(1500));
    });
  });
}
