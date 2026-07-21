// Pluggable phone reachability check. Production uses
// [HttpPhonePinger] which GETs `<baseUrl>/test/ping` and verifies
// the response's `device_id` matches the expected one, guarding against
// misconfigured ADB forwards routing to the wrong phone. Tests
// inject a callback to control the outcome deterministically.
//
// Signature is a callback rather than an abstract class because
// most preflight tests want a single-line stub (e.g.
// `(id) async => id == 'phone-A'`) and an abstract class adds
// boilerplate. The HttpPhonePinger.ping method below matches the
// `PhonePinger` shape so production can pass `pinger.ping` directly.

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// Callback signature: returns true iff the phone identified by
/// [deviceId] responded successfully to a liveness probe (HTTP 200
/// with the expected `device_id` echo).
typedef PhonePinger = Future<bool> Function(String deviceId);

/// Production implementation. The site_runner constructs one per
/// attached phone with that phone's ADB-forwarded `baseUrl`
/// (e.g. `http://127.0.0.1:8765`). The router maps the deviceId
/// argument to the right baseUrl via the SiteRunner's phone map.
///
/// Verifies the response's `device_id` field matches the expected
/// one — protects against an ADB forward pointing at the wrong
/// phone (which has happened before in practice).
class HttpPhonePinger {
  HttpPhonePinger({
    required this.baseUrl,
    Duration timeout = const Duration(seconds: 2),
    http.Client? client,
  })  : _timeout = timeout,
        _client = client ?? http.Client();

  final String baseUrl;
  final Duration _timeout;
  final http.Client _client;

  Future<bool> ping(String expectedDeviceId) async {
    try {
      final r =
          await _client.get(Uri.parse('$baseUrl/test/ping')).timeout(_timeout);
      if (r.statusCode != 200) return false;
      final body = jsonDecode(r.body) as Map<String, Object?>;
      // Verify identity — if the ADB forward is wrong and we hit a
      // different phone, the deviceId echo will mismatch and we
      // surface phone_unreachable cleanly.
      return body['device_id'] == expectedDeviceId;
    } on TimeoutException {
      return false;
    } catch (_) {
      // Socket refused, JSON malformed, response shape unexpected —
      // all collapse to "not reachable" for preflight purposes.
      return false;
    }
  }

  void close() => _client.close();
}
