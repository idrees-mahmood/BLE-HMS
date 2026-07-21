/// `AssertionRunner` — opens a per-test events SQLite, evaluates each
/// registered [Assertion] against it, and writes the results back as
/// `event_type='assertion'` rows so the Phase 5 report renderer can
/// surface them uniformly with the rest of the timeline.
///
/// The result row's `payload` column carries a JSON object with three
/// keys:
///   - `pass`       (bool)
///   - `diagnostic` (string)
///   - `metrics`    (object — primitive-defined evidence)
/// The row's `event_type` is the literal string `assertion`; the
/// assertion's [Assertion.name] is stored under `payload.name` so reports
/// can group by it without parsing the diagnostic.
library;

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'assertion.dart';

/// Iterates a list of [Assertion]s against the per-test events DB and
/// writes structured results back as `assertion` event rows.
///
/// Usage:
/// ```dart
/// final db = sqlite3.open('events_$testId.db');
/// final runner = AssertionRunner(db: db, testId: testId);
/// final results = runner.run([ConvergesWithin(window), AllRolesAgree('patient')]);
/// db.dispose();
/// ```
///
/// The runner does not own the [Database] handle — the caller opens and
/// closes it. This keeps the runner trivially testable with in-memory
/// databases and avoids surprising filesystem side effects.
class AssertionRunner {
  /// Open events database for the test under inspection.
  final Database db;

  /// Test id whose rows the runner reads + writes.
  final String testId;

  /// Wall-clock provider for the synthetic `assertion` rows. Tests
  /// inject a deterministic clock; production uses [DateTime.now].
  final int Function() _now;

  AssertionRunner({
    required this.db,
    required this.testId,
    int Function()? now,
  }) : _now = now ?? (() => DateTime.now().millisecondsSinceEpoch);

  /// Open the per-test events database at `{dbDir}/events_{testId}.db`,
  /// returning a runner that owns nothing (the caller must close [db]).
  factory AssertionRunner.openPath({
    required String dbPath,
    required String testId,
    int Function()? now,
  }) {
    final db = sqlite3.open(dbPath);
    return AssertionRunner(db: db, testId: testId, now: now);
  }

  /// Evaluate every assertion in [assertions] in order, writing a row
  /// per result and returning the in-memory list for the caller's
  /// convenience.
  List<AssertionResult> run(List<Assertion> assertions) {
    final results = <AssertionResult>[];
    for (final a in assertions) {
      AssertionResult result;
      try {
        result = a.evaluate(db, testId);
      } on Object catch (e, st) {
        result = AssertionResult.fail(
          'assertion threw: $e',
          metrics: <String, Object?>{'stack': st.toString()},
        );
      }
      _writeResultRow(a, result);
      results.add(result);
    }
    return results;
  }

  void _writeResultRow(Assertion a, AssertionResult r) {
    final payload = jsonEncode(<String, Object?>{
      'name': a.name,
      'pass': r.pass,
      'diagnostic': r.diagnostic,
      'metrics': r.metrics,
    });
    final wall = _now();
    db.execute(
      'INSERT INTO events ('
      'test_id, scenario_step, site, role, device_id, device_kind, '
      'wall_time_ms, monotonic_us, lamport, event_type, payload, '
      'ingest_wall_ms) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
      <Object?>[
        testId,
        null,
        '_assertion',
        null,
        '_assertion',
        'sim',
        wall,
        0,
        0,
        'assertion',
        payload,
        wall,
      ],
    );
  }
}
