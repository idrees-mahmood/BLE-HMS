import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/control/adb_dispatcher.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

/// Stand up a tiny shelf server that records every received POST so
/// tests can verify the AdbDispatcher's path + body. Mirrors the
/// shape of the real `TestControlServer` in mobile-app (Phase 3
/// mobile test-control server).
Future<({HttpServer server, List<({String path, Map<String, Object?> body})>
    received, int port})> _startServer() async {
  final received = <({String path, Map<String, Object?> body})>[];
  Future<Response> handler(Request req) async {
    final raw = await req.readAsString();
    final body = raw.isEmpty
        ? const <String, Object?>{}
        : jsonDecode(raw) as Map<String, Object?>;
    received.add((path: '/${req.url.path}', body: body));
    return Response(204);
  }

  final server = await shelf_io.serve(handler, '127.0.0.1', 0);
  return (server: server, received: received, port: server.port);
}

void main() {
  test('testBegin POSTs /test/begin with test_id + step', () async {
    final s = await _startServer();
    addTearDown(() => s.server.close(force: true));

    final d = AdbDispatcher(baseUrl: 'http://127.0.0.1:${s.port}');
    await d.testBegin(testId: 't1', step: 'setup');

    expect(s.received, hasLength(1));
    expect(s.received.single.path, '/test/begin');
    expect(s.received.single.body, {'test_id': 't1', 'step': 'setup'});
  });

  test('testStep POSTs /test/step with step', () async {
    final s = await _startServer();
    addTearDown(() => s.server.close(force: true));

    final d = AdbDispatcher(baseUrl: 'http://127.0.0.1:${s.port}');
    await d.testStep('T+5s');

    expect(s.received, hasLength(1));
    expect(s.received.single.path, '/test/step');
    expect(s.received.single.body, {'step': 'T+5s'});
  });

  test('testEnd POSTs /test/end with empty body', () async {
    final s = await _startServer();
    addTearDown(() => s.server.close(force: true));

    final d = AdbDispatcher(baseUrl: 'http://127.0.0.1:${s.port}');
    await d.testEnd();

    expect(s.received, hasLength(1));
    expect(s.received.single.path, '/test/end');
    expect(s.received.single.body, isEmpty);
  });
}
