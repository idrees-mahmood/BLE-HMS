import 'dart:convert';

import 'package:harness_director/src/orchestration/report_renderer.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

/// Build an in-memory events DB with the same schema as `SqliteStore`.
/// Synthetic helpers below let each test assemble exactly the rows it
/// needs without any disk side effects.
Database _freshDb() {
  final db = sqlite3.openInMemory();
  db.execute('''
CREATE TABLE IF NOT EXISTS events (
  id              INTEGER PRIMARY KEY AUTOINCREMENT,
  test_id         TEXT NOT NULL,
  scenario_step   TEXT,
  site            TEXT NOT NULL,
  role            INTEGER,
  device_id       TEXT NOT NULL,
  device_kind     TEXT NOT NULL,
  wall_time_ms    INTEGER NOT NULL,
  monotonic_us    INTEGER NOT NULL,
  lamport         INTEGER NOT NULL,
  event_type      TEXT NOT NULL,
  payload         TEXT NOT NULL,
  ingest_wall_ms  INTEGER NOT NULL
);
''');
  return db;
}

void _insert(
  Database db, {
  required String testId,
  required String eventType,
  required int wallMs,
  String site = 'A',
  String deviceId = 'd1',
  String? scenarioStep,
  Map<String, Object?> payload = const {},
  int? ingestWallMs,
}) {
  db.execute(
    'INSERT INTO events (test_id, scenario_step, site, role, device_id, '
    'device_kind, wall_time_ms, monotonic_us, lamport, event_type, '
    'payload, ingest_wall_ms) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
    <Object?>[
      testId,
      scenarioStep,
      site,
      1,
      deviceId,
      'sim',
      wallMs,
      0,
      0,
      eventType,
      jsonEncode(payload),
      ingestWallMs ?? wallMs,
    ],
  );
}

void main() {
  group('ReportRenderer', () {
    test('header includes test_id, scenario, anchor wall time and duration',
        () async {
      final db = _freshDb();
      // A test_started + test_ended bracket gives us anchor + duration.
      _insert(
        db,
        testId: 't1',
        eventType: 'test_started',
        wallMs: 1000,
        payload: const {'scenario': 'concurrent-edit-and-add'},
      );
      _insert(db, testId: 't1', eventType: 'test_ended', wallMs: 91000);
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');

      expect(md, contains('# Test Report — t1'));
      expect(md, contains('concurrent-edit-and-add'));
      expect(md, contains('1000'));
      expect(md, contains('90000')); // duration ms
    });

    test('assertion roster surfaces pass and fail rows with diagnostics',
        () async {
      final db = _freshDb();
      _insert(
        db,
        testId: 't1',
        eventType: 'assertion',
        wallMs: 5000,
        payload: {
          'name': 'converges_within_5s',
          'pass': true,
          'diagnostic': 'all 3 sites converged at 4823ms',
          'metrics': {'convergence_ms': 4823},
        },
      );
      _insert(
        db,
        testId: 't1',
        eventType: 'assertion',
        wallMs: 5001,
        payload: {
          'name': 'no_full_resends',
          'pass': false,
          'diagnostic': 'observed 2 full_resend_started events',
          'metrics': {'count': 2},
        },
      );
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');

      expect(md, contains('## Assertions'));
      expect(md, contains('converges_within_5s'));
      expect(md, contains('PASS'));
      expect(md, contains('all 3 sites converged at 4823ms'));
      expect(md, contains('no_full_resends'));
      expect(md, contains('FAIL'));
      expect(md, contains('observed 2 full_resend_started events'));
    });

    test('key metrics: total events excludes assertion rows', () async {
      final db = _freshDb();
      _insert(db, testId: 't1', eventType: 'local_write', wallMs: 100);
      _insert(db, testId: 't1', eventType: 'data_update_sent', wallMs: 110);
      _insert(db, testId: 't1', eventType: 'data_update_received', wallMs: 120);
      _insert(
        db,
        testId: 't1',
        eventType: 'assertion',
        wallMs: 200,
        payload: const {'name': 'x', 'pass': true, 'diagnostic': '', 'metrics': {}},
      );
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');
      // 3 non-assertion events.
      expect(md, contains('Total events | 3'));
    });

    test('end-to-end latency P50/P99 computed from send→received pairs',
        () async {
      final db = _freshDb();
      // Build 100 send/receive pairs with deterministic latencies 1..100ms,
      // matched by payload.update_id.
      for (var i = 1; i <= 100; i++) {
        _insert(
          db,
          testId: 't1',
          eventType: 'data_update_sent',
          wallMs: 1000,
          deviceId: 'a',
          payload: {'update_id': 'u$i'},
        );
        _insert(
          db,
          testId: 't1',
          eventType: 'data_update_received',
          wallMs: 1000 + i,
          deviceId: 'b',
          payload: {'update_id': 'u$i'},
        );
      }
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');
      // P50 of 1..100 → 50 or 51; P99 → 99 or 100.
      expect(md, contains('End-to-end latency P50 (ms)'));
      expect(md, contains('End-to-end latency P99 (ms)'));
      // Just check that some plausible numbers appear; exact percentile
      // definition (nearest-rank) is documented inline in the renderer.
      final p50Match = RegExp(r'P50 \(ms\) \| (\d+)').firstMatch(md);
      final p99Match = RegExp(r'P99 \(ms\) \| (\d+)').firstMatch(md);
      expect(p50Match, isNotNull);
      expect(p99Match, isNotNull);
      final p50 = int.parse(p50Match!.group(1)!);
      final p99 = int.parse(p99Match!.group(1)!);
      expect(p50, inInclusiveRange(40, 60));
      expect(p99, inInclusiveRange(95, 100));
    });

    test('mesh fan-out efficiency reports n/a when no mesh_forward events',
        () async {
      final db = _freshDb();
      _insert(db, testId: 't1', eventType: 'local_write', wallMs: 100);
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');
      expect(md, contains('Mesh fan-out efficiency'));
      expect(md, contains('n/a'));
    });

    test('full-resend trigger count reports 0 gracefully when none', () async {
      final db = _freshDb();
      _insert(db, testId: 't1', eventType: 'local_write', wallMs: 100);
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');
      expect(md, contains('Full-resend triggers | 0'));
    });

    test('full-resend trigger count counts full_resend_started rows',
        () async {
      final db = _freshDb();
      _insert(db, testId: 't1', eventType: 'full_resend_started', wallMs: 100);
      _insert(db, testId: 't1', eventType: 'full_resend_started', wallMs: 200);
      _insert(db, testId: 't1', eventType: 'full_resend_completed', wallMs: 300);
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');
      expect(md, contains('Full-resend triggers | 2'));
    });

    test('timeline lists test_step transitions in wall-time order', () async {
      final db = _freshDb();
      _insert(
        db,
        testId: 't1',
        eventType: 'test_step',
        wallMs: 1000,
        payload: const {'step': 'setup'},
      );
      _insert(
        db,
        testId: 't1',
        eventType: 'test_step',
        wallMs: 5000,
        payload: const {'step': 'concurrent-edits'},
      );
      _insert(
        db,
        testId: 't1',
        eventType: 'test_step',
        wallMs: 9000,
        payload: const {'step': 'verify'},
      );
      addTearDown(db.dispose);

      final md = await ReportRenderer().render(db, 't1');
      expect(md, contains('## Timeline'));
      // Steps appear in chronological order.
      final iSetup = md.indexOf('setup');
      final iEdits = md.indexOf('concurrent-edits');
      final iVerify = md.indexOf('verify');
      expect(iSetup, greaterThan(0));
      expect(iEdits, greaterThan(iSetup));
      expect(iVerify, greaterThan(iEdits));
    });
  });
}
