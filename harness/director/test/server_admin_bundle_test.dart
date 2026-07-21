import 'dart:convert';
import 'dart:io';

import 'package:harness_director/src/orchestration/run_metadata.dart';
import 'package:harness_director/src/server.dart';
import 'package:harness_director/src/sqlite_store.dart';
import 'package:harness_shared/shared.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

const _validScenarioJson = '''
{
  "name": "demo-scenario",
  "duration_seconds": 30,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [], "seed_plan": [], "expected_assertions": [], "budgets": {}
}
''';

void main() {
  group('GET /admin/runs/<id>/bundle.zip', () {
    late DirectorServer server;
    late Directory dbDir;
    late Directory scenariosDir;
    late String url;

    setUp(() async {
      dbDir = Directory.systemTemp.createTempSync('admin-bundle-db-');
      scenariosDir = Directory.systemTemp.createTempSync('admin-bundle-scn-');
      File('${scenariosDir.path}/demo-scenario.dart')
          .writeAsStringSync('// scenario source\nvoid main() {}\n');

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

    test('403 without bearer token', () async {
      final r = await http.get(Uri.parse('$url/admin/runs/x/bundle.zip'));
      expect(r.statusCode, 403);
    });

    test('404 when events DB does not exist', () async {
      final r = await http.get(
        Uri.parse('$url/admin/runs/never-existed/bundle.zip'),
        headers: const {'authorization': 'Bearer k'},
      );
      expect(r.statusCode, 404);
      final body = jsonDecode(r.body) as Map<String, Object?>;
      expect(body['error'], 'no_such_run');
    });

    test('409 when run is still in progress', () async {
      // Create a per-test store with RunMetadata.endedAtMs == null.
      final s = SqliteStore.openForTest('in-flight', dbDir: dbDir.path);
      s.writeRunMetadata(const RunMetadata(
        testId: 'in-flight',
        scenarioId: 'demo-scenario',
        topology: RunTopology.sim,
        startedAtMs: 1000,
        // endedAtMs deliberately null
      ));
      s.close();

      final r = await http.get(
        Uri.parse('$url/admin/runs/in-flight/bundle.zip'),
        headers: const {'authorization': 'Bearer k'},
      );
      expect(r.statusCode, 409);
      final body = jsonDecode(r.body) as Map<String, Object?>;
      expect(body['error'], 'run_in_progress');
    });

    test('200 with zip stream for a completed run', () async {
      // Create a completed run.
      final s = SqliteStore.openForTest('done', dbDir: dbDir.path);
      s.writeRunMetadata(const RunMetadata(
        testId: 'done',
        scenarioId: 'demo-scenario',
        topology: RunTopology.sim,
        startedAtMs: 1000,
        endedAtMs: 2000,
        aborted: false,
      ));
      s.close();

      final r = await http.get(
        Uri.parse('$url/admin/runs/done/bundle.zip'),
        headers: const {'authorization': 'Bearer k'},
      );
      expect(r.statusCode, 200);
      expect(r.headers['content-type'], 'application/zip');
      expect(r.headers['content-disposition'], contains('done.zip'));
      // Body is the zip bytes. Quick sanity: first 4 bytes are the
      // PKZIP local-file-header magic.
      expect(r.bodyBytes.length, greaterThan(50));
      expect(r.bodyBytes[0], 0x50); // P
      expect(r.bodyBytes[1], 0x4B); // K
      expect(r.bodyBytes[2], 0x03);
      expect(r.bodyBytes[3], 0x04);
    });
  });
}
