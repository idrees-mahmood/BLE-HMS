/// Shared test helpers for assertion-primitive tests.
///
/// Each primitive's test file opens an in-memory SQLite, calls
/// [createEventsSchema] to install the same `events` table the
/// director's [SqliteStore] uses, then seeds rows with [seedEvent].
///
/// Schema mirrors `harness/director/lib/src/sqlite_store.dart`. Keep
/// the two in sync; if the director schema changes, update this helper.
library;

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

const String _schema = '''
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
''';

/// Install the canonical `events` schema on [db].
void createEventsSchema(Database db) {
  db.execute(_schema);
}

/// Insert a single event row. Sensible defaults keep tests terse.
void seedEvent(
  Database db, {
  required String testId,
  required String eventType,
  required String deviceId,
  required int wallTimeMs,
  String site = 'A',
  int? role,
  String deviceKind = 'sim',
  int monotonicUs = 0,
  int lamport = 0,
  String? scenarioStep,
  Map<String, Object?> payload = const <String, Object?>{},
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
      role,
      deviceId,
      deviceKind,
      wallTimeMs,
      monotonicUs,
      lamport,
      eventType,
      jsonEncode(payload),
      ingestWallMs ?? wallTimeMs,
    ],
  );
}
