import 'dart:async';
import 'dart:io';

import 'package:harness_director/src/orchestration/scenario_watcher.dart';
import 'package:test/test.dart';

const _validJson = '''
{"name":"demo","duration_seconds":10,"roles":[{"id":1,"site":"A","kind":"sim"}],
 "fault_plan":[],"seed_plan":[],"expected_assertions":[],"budgets":{}}
''';

void main() {
  group('ScenarioWatcher', () {
    late Directory tmpDir;
    setUp(() {
      tmpDir = Directory.systemTemp.createTempSync('scenario-watcher-');
    });
    tearDown(() {
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    });

    test('refresh parses successful scenarios', () async {
      File('${tmpDir.path}/demo.dart').writeAsStringSync('// stub');
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (path) async => ProcessResult(0, 0, _validJson, ''),
      );
      await watcher.refresh();
      final entries = watcher.entries();
      expect(entries, hasLength(1));
      expect(entries.first, isA<ScenarioReady>());
      expect((entries.first as ScenarioReady).metadata.name, 'demo');
    });

    test('refresh records ScenarioError when spawn returns non-zero', () async {
      File('${tmpDir.path}/broken.dart').writeAsStringSync('// stub');
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (_) async =>
            ProcessResult(0, 1, '', 'compilation failed: missing import\nfurther info'),
      );
      await watcher.refresh();
      final entries = watcher.entries();
      expect(entries, hasLength(1));
      expect(entries.first, isA<ScenarioError>());
      expect((entries.first as ScenarioError).errorFirstLine,
          'compilation failed: missing import');
    });

    test('refresh records ScenarioError when stdout is not valid JSON', () async {
      File('${tmpDir.path}/garbage.dart').writeAsStringSync('// stub');
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (_) async => ProcessResult(0, 0, 'not json at all', ''),
      );
      await watcher.refresh();
      final entries = watcher.entries();
      expect(entries, hasLength(1));
      expect(entries.first, isA<ScenarioError>());
    });

    test('refresh caches by mtime — unchanged file is not re-spawned', () async {
      final f = File('${tmpDir.path}/demo.dart')..writeAsStringSync('// stub');
      var spawnCount = 0;
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (_) async {
          spawnCount++;
          return ProcessResult(0, 0, _validJson, '');
        },
      );
      await watcher.refresh();
      await watcher.refresh();
      expect(spawnCount, 1, reason: 'unchanged mtime should not re-spawn');

      // Bump mtime by overwriting the file (and sleeping briefly so the
      // filesystem mtime granularity advances).
      await Future<void>.delayed(const Duration(seconds: 1));
      f.writeAsStringSync('// stub v2');
      await watcher.refresh();
      expect(spawnCount, 2, reason: 'mtime change should re-spawn');
    });

    test('byName finds Ready entries by their metadata name', () async {
      File('${tmpDir.path}/whatever.dart').writeAsStringSync('// stub');
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (_) async => ProcessResult(0, 0, '''
{"name":"actual-name","duration_seconds":10,"roles":[{"id":1,"site":"A","kind":"sim"}],
 "fault_plan":[],"seed_plan":[],"expected_assertions":[],"budgets":{}}
''', ''),
      );
      await watcher.refresh();
      final entry = watcher.byName('actual-name');
      expect(entry, isA<ScenarioReady>());
    });

    test('ignores non-.dart files', () async {
      File('${tmpDir.path}/README.md').writeAsStringSync('# not a scenario');
      File('${tmpDir.path}/demo.dart').writeAsStringSync('// stub');
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (_) async => ProcessResult(0, 0, _validJson, ''),
      );
      await watcher.refresh();
      expect(watcher.entries(), hasLength(1));
    });

    test('refresh prunes entries whose file was deleted', () async {
      File('${tmpDir.path}/demo.dart').writeAsStringSync('// stub');
      File('${tmpDir.path}/extra.dart').writeAsStringSync('// stub');
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (path) async {
          // Encode the path in the name so each file looks distinct.
          final basename = path.split('/').last.split('.').first;
          return ProcessResult(0, 0, '''
{"name":"$basename","duration_seconds":10,
 "roles":[{"id":1,"site":"A","kind":"sim"}],
 "fault_plan":[],"seed_plan":[],"expected_assertions":[],"budgets":{}}
''', '');
        },
      );
      await watcher.refresh();
      expect(watcher.entries(), hasLength(2));

      // Delete one of the files.
      File('${tmpDir.path}/extra.dart').deleteSync();
      await watcher.refresh();
      expect(watcher.entries(), hasLength(1),
          reason: 'deleted file should be pruned from the cache');
      expect((watcher.entries().single as ScenarioReady).metadata.name, 'demo');
    });

    test('refresh surfaces timeout from injected spawnRun as ScenarioError',
        () async {
      File('${tmpDir.path}/slow.dart').writeAsStringSync('// stub');
      final watcher = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (path) async {
          // Throw TimeoutException directly — the existing _ingest catch
          // turns this into a ScenarioError. This proves the contract
          // even with injected spawns.
          throw TimeoutException('simulated runaway');
        },
      );
      await watcher.refresh();
      final entries = watcher.entries();
      expect(entries, hasLength(1));
      expect(entries.first, isA<ScenarioError>());
      expect((entries.first as ScenarioError).errorFirstLine,
          contains('timed out'));
    });

    test('refresh fires onChanged callback', () async {
      File('${tmpDir.path}/demo.dart').writeAsStringSync('// stub');
      var calls = 0;
      final w = ScenarioWatcher(
        scenariosDir: tmpDir,
        spawnRun: (_) async => ProcessResult(0, 0, _validJson, ''),
        onChanged: () => calls++,
      );
      await w.refresh();
      expect(calls, 1);
    });
  });
}
