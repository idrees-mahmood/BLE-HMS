import 'dart:convert';
import 'dart:io';

import 'package:harness_shared/shared.dart';
import 'package:sqlite3/sqlite3.dart';

import 'orchestration/run_metadata.dart';

/// One SQLite database per `test_id`, stored as
/// `{dbDir}/events_{test_id}.db`. Single-file artefacts the
/// reproducibility bundle can attach.
class SqliteStore {
  final String testId;
  final String dbDir;
  final Database _db;

  SqliteStore._(this.testId, this.dbDir, this._db);

  static const _schema = '''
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
CREATE INDEX IF NOT EXISTS idx_events_test_wall ON events(test_id, wall_time_ms);
CREATE INDEX IF NOT EXISTS idx_events_device_mono ON events(device_id, monotonic_us);
CREATE INDEX IF NOT EXISTS idx_events_type ON events(event_type);
CREATE TABLE IF NOT EXISTS run_metadata (
  test_id        TEXT PRIMARY KEY,
  scenario_id    TEXT NOT NULL,
  topology       TEXT NOT NULL,
  started_at_ms  INTEGER NOT NULL,
  ended_at_ms    INTEGER,
  aborted        INTEGER NOT NULL DEFAULT 0,
  abort_reason   TEXT
);
''';

  /// Opens (or creates) the per-test database, runs the schema, and
  /// returns a ready-to-use store.
  static SqliteStore openForTest(String testId, {required String dbDir}) {
    Directory(dbDir).createSync(recursive: true);
    final path = '$dbDir/events_$testId.db';
    final db = sqlite3.open(path);
    db.execute(_schema);
    return SqliteStore._(testId, dbDir, db);
  }

  /// Insert one event. The director provides [ingestWallMs] from its
  /// own clock as the canonical receipt timestamp.
  void insert(Event e, {required int ingestWallMs}) {
    _db.execute('''
INSERT INTO events (
  test_id, scenario_step, site, role,
  device_id, device_kind, wall_time_ms, monotonic_us,
  lamport, event_type, payload, ingest_wall_ms
) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
''', [
      e.testId,
      e.scenarioStep,
      e.site,
      e.role,
      e.deviceId,
      e.deviceKind.name,
      e.wallTimeMs,
      e.monotonicUs,
      e.lamport,
      e.eventType.wire,
      jsonEncode(e.payload),
      ingestWallMs,
    ]);
  }

  /// Count of rows in the events table — for tests and metrics.
  int count() {
    final r = _db.select('SELECT COUNT(*) AS c FROM events');
    return r.single['c'] as int;
  }

  /// Write or replace the single run_metadata row for this store's
  /// test_id. Called by RunCoordinator.launch on successful WsBegin
  /// dispatch (the start), and updated again by markRunEnded on
  /// completion or abort.
  void writeRunMetadata(RunMetadata m) {
    if (m.testId != testId) {
      throw ArgumentError(
        'RunMetadata.testId (${m.testId}) does not match store testId ($testId)',
      );
    }
    _db.execute('''
INSERT OR REPLACE INTO run_metadata (
  test_id, scenario_id, topology, started_at_ms,
  ended_at_ms, aborted, abort_reason
) VALUES (?, ?, ?, ?, ?, ?, ?)
''', [
      m.testId,
      m.scenarioId,
      m.topology.name,
      m.startedAtMs,
      m.endedAtMs,
      m.aborted ? 1 : 0,
      m.abortReason,
    ]);
  }

  /// Read the single run_metadata row, or null if no run has been
  /// recorded for this store's test_id (e.g. fresh store, never
  /// written).
  RunMetadata? readRunMetadata() {
    final r = _db.select(
      'SELECT * FROM run_metadata WHERE test_id = ? LIMIT 1',
      [testId],
    );
    if (r.isEmpty) return null;
    final row = r.single;
    return RunMetadata(
      testId: row['test_id'] as String,
      scenarioId: row['scenario_id'] as String,
      topology: RunTopology.fromWire(row['topology'] as String),
      startedAtMs: row['started_at_ms'] as int,
      endedAtMs: row['ended_at_ms'] as int?,
      aborted: ((row['aborted'] as int?) ?? 0) != 0,
      abortReason: row['abort_reason'] as String?,
    );
  }

  /// Convenience updater for the end-of-run path: stamps ended_at_ms,
  /// aborted, abort_reason without re-supplying the immutable fields.
  /// No-ops if no run_metadata row exists yet.
  void markRunEnded({
    required int endedAtMs,
    required bool aborted,
    String? abortReason,
  }) {
    _db.execute('''
UPDATE run_metadata
   SET ended_at_ms = ?, aborted = ?, abort_reason = ?
 WHERE test_id = ?
''', [endedAtMs, aborted ? 1 : 0, abortReason, testId]);
  }

  /// Returns the names of columns on the events table — used by tests
  /// to verify the schema without coupling to a particular SQL dialect
  /// quirk.
  List<String> columnsOfEventsTable() {
    final r = _db.select('PRAGMA table_info(events)');
    return r.map((row) => row['name'] as String).toList();
  }

  /// Used only by tests — returns every row as a JSON-friendly map.
  List<Map<String, Object?>> allRowsForTest() {
    final r = _db.select('SELECT * FROM events ORDER BY id');
    return r.map((row) => Map<String, Object?>.from(row)).toList();
  }

  /// Exposes the underlying SQLite database handle for callers (e.g.
  /// ReportRenderer) that need to run their own queries against the
  /// same open connection. The caller must NOT close [rawDb] directly
  /// — call [close] on the store instead.
  Database get rawDb => _db;

  void close() {
    _db.dispose();
  }
}
