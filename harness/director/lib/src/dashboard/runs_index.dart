import 'dart:convert';
import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:harness_shared/shared.dart' show RunTopology;

import 'history_entry.dart';

/// Walks `dbDir` for `events_<testId>.db` files, opens each
/// read-only, and returns a `HistoryEntry` per file with the
/// `run_metadata` row plus assertion-counts derived from the
/// events table. Sorted by `startedAtMs` descending so the
/// dashboard's History list shows newest first.
///
/// Files with no `run_metadata` row are skipped silently (e.g. a
/// store that was opened but the run never began).
class RunsIndex {
  final String dbDir;

  const RunsIndex({required this.dbDir});

  List<HistoryEntry> scan() {
    final dir = Directory(dbDir);
    if (!dir.existsSync()) return const [];
    final files = dir
        .listSync(recursive: false)
        .whereType<File>()
        .where((f) {
          final base = f.uri.pathSegments.last;
          return base.startsWith('events_') && base.endsWith('.db');
        })
        .toList();
    final entries = <HistoryEntry>[];
    for (final file in files) {
      final entry = _readOne(file.path);
      if (entry != null) entries.add(entry);
    }
    entries.sort((a, b) => b.startedAtMs.compareTo(a.startedAtMs));
    return entries;
  }

  HistoryEntry? _readOne(String path) {
    Database? db;
    try {
      db = sqlite3.open(path);
      // Best-effort: a fresh store without our schema would throw on
      // the next SELECT. Guard by checking the run_metadata table
      // exists before reading.
      final tables = db.select(
        "SELECT name FROM sqlite_master WHERE type='table' AND name='run_metadata'",
      );
      if (tables.isEmpty) return null;
      final metaRows = db.select('SELECT * FROM run_metadata LIMIT 1');
      if (metaRows.isEmpty) return null;
      final m = metaRows.single;
      final testId = m['test_id'] as String;
      final assertions = db.select('''
SELECT payload FROM events
 WHERE test_id = ? AND event_type = 'assertion'
''', [testId]);
      var passed = 0;
      var failed = 0;
      for (final row in assertions) {
        final raw = row['payload'] as String;
        try {
          final p = jsonDecode(raw) as Map<String, Object?>;
          if (p['pass'] == true) {
            passed++;
          } else {
            failed++;
          }
        } catch (_) {
          failed++;
        }
      }
      return HistoryEntry(
        testId: testId,
        scenarioId: m['scenario_id'] as String,
        topology: RunTopology.fromWire(m['topology'] as String),
        startedAtMs: m['started_at_ms'] as int,
        endedAtMs: m['ended_at_ms'] as int?,
        aborted: ((m['aborted'] as int?) ?? 0) != 0,
        abortReason: m['abort_reason'] as String?,
        assertionsPassed: passed,
        assertionsFailed: failed,
      );
    } catch (_) {
      // Any read error: skip this file silently. The dashboard
      // tolerates incomplete history; a corrupted file shouldn't
      // crash the whole list.
      return null;
    } finally {
      db?.dispose();
    }
  }
}
