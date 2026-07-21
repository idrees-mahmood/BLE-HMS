import 'package:harness_director/director.dart';
import 'package:test/test.dart';

void main() {
  group('TokenChecker', () {
    test('accepts the configured token verbatim', () {
      final checker = TokenChecker(expected: 'secret');
      expect(checker.accept('secret'), isTrue);
    });

    test('rejects a wrong token', () {
      final checker = TokenChecker(expected: 'secret');
      expect(checker.accept('wrong'), isFalse);
    });

    test('rejects an empty token even if expected is empty', () {
      // Empty expected is a misconfiguration; reject everything to fail
      // closed rather than allow anonymous connections.
      final checker = TokenChecker(expected: '');
      expect(checker.accept(''), isFalse);
      expect(checker.accept('anything'), isFalse);
    });

    test('rejects null', () {
      final checker = TokenChecker(expected: 'secret');
      expect(checker.accept(null), isFalse);
    });
  });
}
