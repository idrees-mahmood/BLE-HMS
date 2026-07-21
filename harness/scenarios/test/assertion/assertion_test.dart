import 'package:harness_scenarios/src/assertion/assertion.dart';
import 'package:test/test.dart';

void main() {
  group('AssertionResult', () {
    test('pass + fail constructors set pass flag and default fields correctly',
        () {
      const passed = AssertionResult.pass();
      const failed = AssertionResult.fail('roles diverged');

      expect(passed.pass, isTrue);
      expect(passed.diagnostic, '');
      expect(passed.metrics, isEmpty);

      expect(failed.pass, isFalse);
      expect(failed.diagnostic, 'roles diverged');
      expect(failed.metrics, isEmpty);
    });

    test('diagnostic propagates verbatim on both pass and fail', () {
      const passWithMsg =
          AssertionResult.pass('all 3 roles converged in 12s');
      const failWithMsg = AssertionResult.fail('p99 over budget');

      expect(passWithMsg.diagnostic, 'all 3 roles converged in 12s');
      expect(failWithMsg.diagnostic, 'p99 over budget');
    });

    test('fail metrics round-trip preserves keys, values, and types', () {
      const r = AssertionResult.fail(
        'p99 over budget',
        metrics: <String, Object?>{
          'p99_ms': 8421,
          'budget_ms': 5000,
          'sample_size': 312,
          'worst_pair': 'role1->role2',
          'optional_null': null,
        },
      );

      expect(r.metrics, <String, Object?>{
        'p99_ms': 8421,
        'budget_ms': 5000,
        'sample_size': 312,
        'worst_pair': 'role1->role2',
        'optional_null': null,
      });
      // Spot-check types survive const-map round-trip.
      expect(r.metrics['p99_ms'], isA<int>());
      expect(r.metrics['worst_pair'], isA<String>());
      expect(r.metrics.containsKey('optional_null'), isTrue);
    });
  });
}
