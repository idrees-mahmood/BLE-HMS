import 'dart:convert';

import 'package:http/http.dart' as http;

/// POSTs TEST_BEGIN/STEP/END to a phone's debug HTTP server
/// (mobile-app `TestControlServer`, mobile test-control server). The phone is
/// reached via `adb forward tcp:<port> tcp:<port>` set up
/// out-of-band; this dispatcher just talks to localhost on the
/// forwarded port.
///
/// Symmetric with `UartDispatcher` — both expose
/// `testBegin / testStep / testEnd`, and both are composed by
/// `TestModeDispatcher` into a fan-out broadcast.
class AdbDispatcher {
  /// e.g. `http://127.0.0.1:8765` — no trailing slash.
  final String baseUrl;
  final http.Client client;

  AdbDispatcher({required this.baseUrl, http.Client? client})
      : client = client ?? http.Client();

  Future<void> testBegin({required String testId, required String step}) =>
      _post('/test/begin', {'test_id': testId, 'step': step});

  Future<void> testStep(String step) => _post('/test/step', {'step': step});

  Future<void> testEnd() => _post('/test/end', const {});

  Future<void> close() async => client.close();

  Future<void> _post(String path, Map<String, Object?> body) async {
    final r = await client.post(
      Uri.parse('$baseUrl$path'),
      headers: const {'content-type': 'application/json'},
      body: jsonEncode(body),
    );
    if (r.statusCode != 204 && r.statusCode != 200) {
      throw StateError('AdbDispatcher: $path returned ${r.statusCode}');
    }
  }
}
