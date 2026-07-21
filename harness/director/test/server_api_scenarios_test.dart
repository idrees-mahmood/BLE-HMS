import 'dart:convert';
import 'dart:io';

import 'package:harness_director/src/server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

const _validJson = '''
{"name":"demo","duration_seconds":10,
 "roles":[{"id":1,"site":"A","kind":"sim"}],
 "fault_plan":[],"seed_plan":[],"expected_assertions":[],"budgets":{}}
''';

void main() {
  group('GET /api/scenarios', () {
    late DirectorServer server;
    late String url;
    late Directory scenariosDir;
    late Directory dbDir;

    setUp(() async {
      scenariosDir = Directory.systemTemp.createTempSync('scenarios-api-');
      dbDir = Directory.systemTemp.createTempSync('scenarios-api-db-');
      File('${scenariosDir.path}/demo.dart').writeAsStringSync('// stub');
      server = await DirectorServer.start(
        port: 0,
        dbDir: dbDir.path,
        token: 'k',
        scenariosDir: scenariosDir.path,
        scenarioSpawnOverride: (_) async =>
            ProcessResult(0, 0, _validJson, ''),
      );
      url = 'http://127.0.0.1:${server.port}';
    });

    tearDown(() async {
      await server.close();
      if (scenariosDir.existsSync()) scenariosDir.deleteSync(recursive: true);
      if (dbDir.existsSync()) dbDir.deleteSync(recursive: true);
    });

    test('returns the scenario catalogue with widened metadata', () async {
      final r = await http.get(
        Uri.parse('$url/api/scenarios'),
        headers: const {'authorization': 'Bearer k'},
      );
      expect(r.statusCode, 200);
      final body = jsonDecode(r.body) as List;
      expect(body, hasLength(1));
      final entry = body.first as Map<String, Object?>;
      expect(entry['status'], 'ready');
      expect(entry['file_path'], contains('demo.dart'));
      final meta = entry['metadata'] as Map<String, Object?>;
      expect(meta['name'], 'demo');
      expect(meta['duration_seconds'], 10);
      expect(meta['roles'], isList);
    });

    test('returns 403 without bearer token', () async {
      final r = await http.get(Uri.parse('$url/api/scenarios'));
      expect(r.statusCode, 403);
    });

    test('returns 403 with wrong bearer token', () async {
      final r = await http.get(
        Uri.parse('$url/api/scenarios'),
        headers: const {'authorization': 'Bearer wrong'},
      );
      expect(r.statusCode, 403);
    });

    test('error entries surface as status=error with error_first_line',
        () async {
      // Tear down the default server and start one with a spawn that
      // simulates a compile failure.
      await server.close();
      server = await DirectorServer.start(
        port: 0,
        dbDir: dbDir.path,
        token: 'k',
        scenariosDir: scenariosDir.path,
        scenarioSpawnOverride: (_) async =>
            ProcessResult(0, 1, '', 'compilation failed: missing import\nfurther info'),
      );
      url = 'http://127.0.0.1:${server.port}';

      final r = await http.get(
        Uri.parse('$url/api/scenarios'),
        headers: const {'authorization': 'Bearer k'},
      );
      expect(r.statusCode, 200);
      final body = jsonDecode(r.body) as List;
      expect(body, hasLength(1));
      final entry = body.first as Map<String, Object?>;
      expect(entry['status'], 'error');
      expect(entry['error_first_line'], 'compilation failed: missing import');
    });
  });
}
