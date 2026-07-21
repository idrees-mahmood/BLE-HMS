import 'dart:convert';
import 'dart:io';

import 'package:harness_director/src/dashboard/runs_index.dart';
import 'package:harness_director/src/orchestration/run_metadata.dart';
import 'package:harness_director/src/sqlite_store.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('RunsIndex.scan', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('runs-index-test-');
    });
    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    void writeRun({
      required String testId,
      required String scenarioId,
      required int startedAtMs,
      int? endedAtMs,
      bool aborted = false,
      String? abortReason,
      int passed = 0,
      int failed = 0,
    }) {
      final s = SqliteStore.openForTest(testId, dbDir: tmp.path);
      s.writeRunMetadata(RunMetadata(
        testId: testId,
        scenarioId: scenarioId,
        topology: RunTopology.sim,
        startedAtMs: startedAtMs,
        endedAtMs: endedAtMs,
        aborted: aborted,
        abortReason: abortReason,
      ));
      // Write assertion event rows. Schema: event_type='assertion',
      // payload JSON has 'pass' bool.
      for (var i = 0; i < passed; i++) {
        s.rawDb.execute('''
INSERT INTO events (test_id, site, device_id, device_kind, wall_time_ms,
  monotonic_us, lamport, event_type, payload, ingest_wall_ms)
VALUES (?, '', '', 'sim', 0, 0, 0, 'assertion', ?, 0)
''', [testId, jsonEncode({'pass': true})]);
      }
      for (var i = 0; i < failed; i++) {
        s.rawDb.execute('''
INSERT INTO events (test_id, site, device_id, device_kind, wall_time_ms,
  monotonic_us, lamport, event_type, payload, ingest_wall_ms)
VALUES (?, '', '', 'sim', 0, 0, 0, 'assertion', ?, 0)
''', [testId, jsonEncode({'pass': false})]);
      }
      s.close();
    }

    test('empty dbDir → empty list', () {
      final result = RunsIndex(dbDir: tmp.path).scan();
      expect(result, isEmpty);
    });

    test('finds completed run with assertion counts', () {
      writeRun(
        testId: 't1', scenarioId: 's1',
        startedAtMs: 1000, endedAtMs: 2000,
        passed: 3, failed: 1,
      );
      final result = RunsIndex(dbDir: tmp.path).scan();
      expect(result, hasLength(1));
      expect(result[0].testId, 't1');
      expect(result[0].scenarioId, 's1');
      expect(result[0].endedAtMs, 2000);
      expect(result[0].aborted, false);
      expect(result[0].assertionsPassed, 3);
      expect(result[0].assertionsFailed, 1);
    });

    test('finds aborted run with abort_reason', () {
      writeRun(
        testId: 't1', scenarioId: 's1',
        startedAtMs: 1000, endedAtMs: 1500,
        aborted: true, abortReason: 'preflight failed',
      );
      final result = RunsIndex(dbDir: tmp.path).scan();
      expect(result.single.aborted, isTrue);
      expect(result.single.abortReason, 'preflight failed');
    });

    test('includes in-progress run (endedAtMs null)', () {
      writeRun(
        testId: 't1', scenarioId: 's1',
        startedAtMs: 1000,
      );
      final result = RunsIndex(dbDir: tmp.path).scan();
      expect(result.single.endedAtMs, isNull);
    });

    test('sorts by startedAtMs descending', () {
      writeRun(testId: 'old', scenarioId: 's', startedAtMs: 1000, endedAtMs: 1500);
      writeRun(testId: 'new', scenarioId: 's', startedAtMs: 3000, endedAtMs: 3500);
      writeRun(testId: 'mid', scenarioId: 's', startedAtMs: 2000, endedAtMs: 2500);
      final result = RunsIndex(dbDir: tmp.path).scan();
      expect(result.map((e) => e.testId).toList(), ['new', 'mid', 'old']);
    });

    test('skips events_*.db files with no run_metadata row', () {
      // Create an events_*.db file without writing RunMetadata.
      final s = SqliteStore.openForTest('orphan', dbDir: tmp.path);
      s.close();
      final result = RunsIndex(dbDir: tmp.path).scan();
      expect(result, isEmpty);
    });

    test('ignores non-events files in dbDir', () {
      File('${tmp.path}/README.md').writeAsStringSync('# nothing');
      File('${tmp.path}/random.txt').writeAsStringSync('garbage');
      writeRun(testId: 't1', scenarioId: 's', startedAtMs: 1000, endedAtMs: 2000);
      final result = RunsIndex(dbDir: tmp.path).scan();
      expect(result.single.testId, 't1');
    });

    test('returns dbDir absent → empty list', () {
      final result = RunsIndex(dbDir: '/tmp/does/not/exist').scan();
      expect(result, isEmpty);
    });
  });
}
