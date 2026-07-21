/// Simple shared-secret token checker for laptop ↔ director auth.
///
/// Not authoritative against a determined attacker; the goal is to
/// prevent accidental cross-test contamination from public scanning.
class TokenChecker {
  final String _expected;

  /// [expected] is the shared secret. An empty string is treated as
  /// a misconfiguration and causes every connection to be rejected
  /// (fail closed).
  TokenChecker({required String expected}) : _expected = expected;

  bool accept(String? token) {
    if (_expected.isEmpty) return false;
    if (token == null) return false;
    return _constantTimeEquals(token, _expected);
  }

  /// Constant-time string compare to avoid leaking the token via
  /// timing. Strings of different lengths are still rejected.
  static bool _constantTimeEquals(String a, String b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
    }
    return diff == 0;
  }
}
