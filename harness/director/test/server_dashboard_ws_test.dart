import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_director/src/server.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/io.dart';

const _validScenarioJson = '''
{
  "name": "demo",
  "duration_seconds": 30,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [], "seed_plan": [], "expected_assertions": [], "budgets": {}
}
''';

void main() {
  group('GET /dashboard/ws', () {
    late DirectorServer server;
    late Directory dbDir;
    late Directory scenariosDir;

    setUp(() async {
      dbDir = Directory.systemTemp.createTempSync('dash-ws-db-');
      scenariosDir = Directory.systemTemp.createTempSync('dash-ws-scn-');
      File('${scenariosDir.path}/demo.dart').writeAsStringSync('// stub');
      server = await DirectorServer.start(
        port: 0,
        dbDir: dbDir.path,
        token: 'k',
        scenariosDir: scenariosDir.path,
        scenarioSpawnOverride: (_) async => ProcessResult(0, 0, _validScenarioJson, ''),
      );
    });

    tearDown(() async {
      await server.close();
      if (dbDir.existsSync()) dbDir.deleteSync(recursive: true);
      if (scenariosDir.existsSync()) scenariosDir.deleteSync(recursive: true);
    });

    test('rejects connection without ?token query parameter', () async {
      // Use bare HttpClient so the 403 upgrade response is observable
      // as a normal HTTP status. IOWebSocketChannel.connect surfaces
      // a failed upgrade as an unhandled exception on the stream zone,
      // which the test framework treats as a failure — observing the
      // status code directly is cleaner.
      final client = HttpClient();
      try {
        final req = await client.openUrl(
          'GET',
          Uri.parse('http://127.0.0.1:${server.port}/dashboard/ws'),
        );
        req.headers
          ..set('Connection', 'upgrade')
          ..set('Upgrade', 'websocket')
          ..set('Sec-WebSocket-Version', '13')
          ..set('Sec-WebSocket-Key', 'dGhlIHNhbXBsZSBub25jZQ==');
        final resp = await req.close().timeout(const Duration(seconds: 2));
        expect(resp.statusCode, 403);
        await resp.drain<void>();
      } finally {
        client.close(force: true);
      }
    });

    test('rejects connection with wrong token', () async {
      final client = HttpClient();
      try {
        final req = await client.openUrl(
          'GET',
          Uri.parse(
              'http://127.0.0.1:${server.port}/dashboard/ws?token=wrong'),
        );
        req.headers
          ..set('Connection', 'upgrade')
          ..set('Upgrade', 'websocket')
          ..set('Sec-WebSocket-Version', '13')
          ..set('Sec-WebSocket-Key', 'dGhlIHNhbXBsZSBub25jZQ==');
        final resp = await req.close().timeout(const Duration(seconds: 2));
        expect(resp.statusCode, 403);
        await resp.drain<void>();
      } finally {
        client.close(force: true);
      }
    });

    test('accepts connection with correct token and pushes initial snapshot',
        () async {
      final ws = IOWebSocketChannel.connect(
        Uri.parse('ws://127.0.0.1:${server.port}/dashboard/ws?token=k'),
      );
      final messages = <Map<String, Object?>>[];
      final completer = Completer<void>();
      ws.stream.listen((raw) {
        messages.add(jsonDecode(raw as String) as Map<String, Object?>);
        if (messages.length >= 4) completer.complete();
      });
      await completer.future.timeout(const Duration(seconds: 2));
      final kinds = messages.map((m) => m['kind']).toList();
      expect(kinds,
          containsAll(['sites_update', 'scenarios_update', 'run_state', 'history_update']));
      await ws.sink.close();
    });

    test('broadcasts sites_update when a laptop registers', () async {
      final dash = IOWebSocketChannel.connect(
        Uri.parse('ws://127.0.0.1:${server.port}/dashboard/ws?token=k'),
      );
      final dashMsgs = <Map<String, Object?>>[];
      final firstFour = Completer<void>();
      final fifth = Completer<void>();
      dash.stream.listen((raw) {
        dashMsgs.add(jsonDecode(raw as String) as Map<String, Object?>);
        if (dashMsgs.length == 4) firstFour.complete();
        if (dashMsgs.length == 5) fifth.complete();
      });
      await firstFour.future.timeout(const Duration(seconds: 2));

      // Now register a fake laptop.
      final laptop = IOWebSocketChannel.connect(
        Uri.parse('ws://127.0.0.1:${server.port}/'),
      );
      laptop.sink.add(jsonEncode(WsRegister(
        token: 'k', site: 'A', simSlots: 1, attachedPhones: const [],
      ).toJson()));
      await fifth.future.timeout(const Duration(seconds: 2));
      final fifthMsg = dashMsgs.last;
      expect(fifthMsg['kind'], 'sites_update');
      final sites = (fifthMsg['sites']! as List).cast<Map<String, Object?>>();
      expect(sites, hasLength(1));
      expect(sites.first['site'], 'A');

      await dash.sink.close();
      await laptop.sink.close();
    });
  });
}
