import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/testing/test_control_server.dart';
import 'package:hms_offline/features/testing/test_mode_service.dart';
import 'package:http/http.dart' as http;

void main() {
  late TestModeService svc;
  late TestControlServer server;
  const fixtureDeviceId = 'phone-fixture-7e';
  setUp(() async {
    svc = TestModeService();
    server = await TestControlServer.start(
      port: 0,
      service: svc,
      deviceId: fixtureDeviceId,
    );
  });
  tearDown(() async => server.close());

  test('POST /test/begin sets state', () async {
    final r = await http.post(
      Uri.parse('http://127.0.0.1:${server.port}/test/begin'),
      headers: {'content-type': 'application/json'},
      body: jsonEncode({'test_id': 't1', 'role': 1, 'step': 'setup'}),
    );
    expect(r.statusCode, 204);
    expect(svc.testId, 't1');
    expect(svc.step, 'setup');
  });

  test('POST /test/end clears state', () async {
    svc.begin(testId: 't1', step: 's');
    await http.post(Uri.parse('http://127.0.0.1:${server.port}/test/end'));
    expect(svc.isActive, isFalse);
  });

  test('GET /test/ping returns 200 with the configured device_id', () async {
    final r = await http.get(
      Uri.parse('http://127.0.0.1:${server.port}/test/ping'),
    );
    expect(r.statusCode, 200);
    expect(r.headers['content-type'], contains('application/json'));
    final body = jsonDecode(r.body) as Map<String, Object?>;
    expect(body['ok'], isTrue);
    expect(body['device_id'], fixtureDeviceId);
  });

  test('GET /test/ping works even when no test is active', () async {
    // Liveness — independent of TestModeService state.
    expect(svc.isActive, isFalse);
    final r = await http.get(
      Uri.parse('http://127.0.0.1:${server.port}/test/ping'),
    );
    expect(r.statusCode, 200);
  });
}
