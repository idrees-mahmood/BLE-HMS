import 'dart:convert';
import 'dart:io';

import 'package:harness_director/src/server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

// Stub scenario JSON returned by injected spawnRun.
const _validScenarioJson = '''
{
  "name": "01-baseline",
  "duration_seconds": 30,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [], "seed_plan": [], "expected_assertions": [], "budgets": {}
}
''';

void main() {
  group('POST /api/runs', () {
    late DirectorServer server;
    late Directory dbDir;
    late Directory scenariosDir;
    late String url;

    setUp(() async {
      dbDir = Directory.systemTemp.createTempSync('api-runs-db-');
      scenariosDir = Directory.systemTemp.createTempSync('api-runs-scn-');
      File('${scenariosDir.path}/01-baseline.dart').writeAsStringSync('// stub');

      server = await DirectorServer.start(
        port: 0,
        dbDir: dbDir.path,
        token: 'k',
        scenariosDir: scenariosDir.path,
        scenarioSpawnOverride: (_) async =>
            ProcessResult(0, 0, _validScenarioJson, ''),
      );
      url = 'http://127.0.0.1:${server.port}';
    });

    tearDown(() async {
      await server.close();
      if (dbDir.existsSync()) dbDir.deleteSync(recursive: true);
      if (scenariosDir.existsSync()) scenariosDir.deleteSync(recursive: true);
    });

    test('returns 403 without bearer token', () async {
      final r = await http.post(
        Uri.parse('$url/api/runs'),
        headers: const {'content-type': 'application/json'},
        body: jsonEncode({'scenario_id': '01-baseline', 'topology': 'sim'}),
      );
      expect(r.statusCode, 403);
    });

    test('returns 400 on missing scenario_id', () async {
      final r = await http.post(
        Uri.parse('$url/api/runs'),
        headers: const {
          'content-type': 'application/json',
          'authorization': 'Bearer k',
        },
        body: jsonEncode({'topology': 'sim'}),
      );
      expect(r.statusCode, 400);
      final body = jsonDecode(r.body) as Map<String, Object?>;
      expect(body['error'], 'bad_request');
      expect((body['message'] as String).toLowerCase(), contains('scenario_id'));
    });

    test('returns 400 on malformed JSON body', () async {
      final r = await http.post(
        Uri.parse('$url/api/runs'),
        headers: const {
          'content-type': 'application/json',
          'authorization': 'Bearer k',
        },
        body: 'not json',
      );
      expect(r.statusCode, 400);
    });

    test('returns 404 when scenario does not exist', () async {
      final r = await http.post(
        Uri.parse('$url/api/runs'),
        headers: const {
          'content-type': 'application/json',
          'authorization': 'Bearer k',
        },
        body: jsonEncode({
          'scenario_id': 'does-not-exist',
          'topology': 'sim',
        }),
      );
      expect(r.statusCode, 404);
      final body = jsonDecode(r.body) as Map<String, Object?>;
      expect(body['error'], 'no_such_scenario');
      expect(body['scenario_id'], 'does-not-exist');
    });

    test('returns 409 no_site_available when no laptop is registered',
        () async {
      // The scenarios dir has 01-baseline (site=A) but no laptop registered.
      final r = await http.post(
        Uri.parse('$url/api/runs'),
        headers: const {
          'content-type': 'application/json',
          'authorization': 'Bearer k',
        },
        body: jsonEncode({
          'scenario_id': '01-baseline',
          'topology': 'sim',
        }),
      );
      expect(r.statusCode, 409);
      final body = jsonDecode(r.body) as Map<String, Object?>;
      expect(body['error'], 'no_site_available');
      expect(body['available_sites'], isList);
      expect(body['missing'], isList);
    });
  });
}
