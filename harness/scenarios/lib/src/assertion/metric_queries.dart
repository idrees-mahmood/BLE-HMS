/// Shared SQL helpers for assertion primitives — assertion queries.
///
/// The Phase 4 + 6 primitives (in `primitives.dart` and
/// `extended_primitives.dart`) repeatedly reach into the per-test
/// `events` SQLite table for the same shapes:
///
///   * "latest `data_update_applied` per (device, row)"
///       — used by `AllRolesAgree`, `RowConverges`, `PerTableConvergence`,
///         `TombstoneFinality`, `NoLamportRegressions`.
///   * "latest `digest_announced` per (device, table)"
///       — used by `ConvergesWithin`, `PerTableConvergence`.
///   * "fetch every event of a given type for a test"
///       — used by ~every primitive as a thin wrapper around a SELECT.
///   * "distinct peer pairs that have ever exchanged digests"
///       — used by `AntiEntropyRoundCount`, `DigestRoundCooldownObserved`.
///   * "max wall_time_ms of `local_write` events"
///       — used by `ConvergesWithin` (last-write deadline) and several
///         evaluation-time-budget assertions.
///
/// This file exposes those queries as reusable, typed helpers so a new
/// primitive can compose them rather than re-deriving the SQL.
///
/// All helpers are pure-function reads; none mutate the database.
library;

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

/// Decode the `payload` column of an events row. Returns an empty map
/// if the value is not a JSON object — callers interpret missing
/// fields as failure rather than treating them as zero.
Map<String, Object?> _decodePayload(Object? raw) {
  if (raw is! String || raw.isEmpty) return const <String, Object?>{};
  final decoded = jsonDecode(raw);
  if (decoded is Map) return Map<String, Object?>.from(decoded);
  return const <String, Object?>{};
}

// ---------------------------------------------------------------------------
// 1. latestAppliedPerRolePerRow
// ---------------------------------------------------------------------------

/// One row in the result of [latestAppliedPerRolePerRow].
///
/// Fields mirror the per-(device, row) terminal state inferred from
/// `data_update_applied` events: the device id, the row id, the table
/// name, the latest lamport observed, the latest `is_deleted` flag, and
/// the wall-time of the latest applied event.
class AppliedRow {
  /// Device that applied the update.
  final String deviceId;

  /// `payload.table` (logical table name).
  final String table;

  /// `payload.row_id` (logical row id within the table).
  final String rowId;

  /// `lamport` column on the latest applied event for this (device, row).
  final int lamport;

  /// `payload.is_deleted` on the latest applied event (defaults `false`).
  final bool isDeleted;

  /// `wall_time_ms` of the latest applied event.
  final int wallTimeMs;

  const AppliedRow({
    required this.deviceId,
    required this.table,
    required this.rowId,
    required this.lamport,
    required this.isDeleted,
    required this.wallTimeMs,
  });

  @override
  String toString() => 'AppliedRow($deviceId, $table/$rowId, lamport=$lamport, '
      'isDeleted=$isDeleted, wall_ms=$wallTimeMs)';
}

/// Return one [AppliedRow] per (device, row) showing the *latest*
/// `data_update_applied` state for that pair, ordered by
/// `wall_time_ms` then `id` (matching the primitives' ordering).
///
/// Rows whose payload omits `table` or `row_id` are skipped — the
/// underlying primitives treat those as malformed and we do the same.
List<AppliedRow> latestAppliedPerRolePerRow(Database db, String testId) {
  final rows = db.select(
    "SELECT device_id, lamport, wall_time_ms, payload FROM events "
    "WHERE test_id = ? AND event_type = 'data_update_applied' "
    "ORDER BY wall_time_ms, id",
    <Object?>[testId],
  );
  // (deviceId|table|rowId) -> AppliedRow (kept overwritten so the last
  // hit wins, matching "latest" semantics).
  final latest = <String, AppliedRow>{};
  for (final r in rows) {
    final p = _decodePayload(r['payload']);
    final table = p['table'] as String?;
    final rowId = p['row_id'] as String?;
    if (table == null || rowId == null) continue;
    final dev = r['device_id'] as String;
    final key = '$dev|$table|$rowId';
    latest[key] = AppliedRow(
      deviceId: dev,
      table: table,
      rowId: rowId,
      lamport: r['lamport'] as int,
      isDeleted: (p['is_deleted'] as bool?) ?? false,
      wallTimeMs: r['wall_time_ms'] as int,
    );
  }
  return latest.values.toList(growable: false);
}

// ---------------------------------------------------------------------------
// 2. digestsByDeviceTable
// ---------------------------------------------------------------------------

/// One row in the result of [digestsByDeviceTable]: the latest
/// `digest_announced` event for a (device, table) pair.
class DigestRow {
  /// Device that announced the digest.
  final String deviceId;

  /// `payload.table` (logical table name).
  final String table;

  /// `payload.hash` — the digest hash compared by `ConvergesWithin`.
  final String hash;

  /// `wall_time_ms` of the latest announcement.
  final int wallTimeMs;

  const DigestRow({
    required this.deviceId,
    required this.table,
    required this.hash,
    required this.wallTimeMs,
  });

  @override
  String toString() =>
      'DigestRow($deviceId, $table, hash=$hash, wall_ms=$wallTimeMs)';
}

/// Return the latest [DigestRow] per (device, table) for the given
/// [testId]. Rows missing `payload.table` or `payload.hash` are skipped.
List<DigestRow> digestsByDeviceTable(Database db, String testId) {
  final rows = db.select(
    "SELECT device_id, wall_time_ms, payload FROM events "
    "WHERE test_id = ? AND event_type = 'digest_announced' "
    "ORDER BY wall_time_ms, id",
    <Object?>[testId],
  );
  final latest = <String, DigestRow>{};
  for (final r in rows) {
    final p = _decodePayload(r['payload']);
    final table = p['table'] as String?;
    final hash = p['hash'] as String?;
    if (table == null || hash == null) continue;
    final dev = r['device_id'] as String;
    final key = '$dev|$table';
    latest[key] = DigestRow(
      deviceId: dev,
      table: table,
      hash: hash,
      wallTimeMs: r['wall_time_ms'] as int,
    );
  }
  return latest.values.toList(growable: false);
}

// ---------------------------------------------------------------------------
// 3. eventsByType
// ---------------------------------------------------------------------------

/// One row in the result of [eventsByType] — a thin typed view over
/// the events row a primitive typically reads.
class TypedEventRow {
  /// `id` column on the events row (useful for stable sorting).
  final int id;

  /// Device that emitted the event.
  final String deviceId;

  /// `wall_time_ms` of the event.
  final int wallTimeMs;

  /// `monotonic_us` of the event.
  final int monotonicUs;

  /// `lamport` of the event.
  final int lamport;

  /// Decoded `payload` JSON object (empty map if malformed).
  final Map<String, Object?> payload;

  const TypedEventRow({
    required this.id,
    required this.deviceId,
    required this.wallTimeMs,
    required this.monotonicUs,
    required this.lamport,
    required this.payload,
  });

  @override
  String toString() => 'TypedEventRow(id=$id, $deviceId, wall_ms=$wallTimeMs, '
      'mono_us=$monotonicUs, lamport=$lamport, payload=$payload)';
}

/// Fetch every event of [eventType] for [testId], ordered by
/// `wall_time_ms` then `id`. Most primitives that today repeat
/// `SELECT ... WHERE test_id = ? AND event_type = '...'` can drop in
/// this helper.
List<TypedEventRow> eventsByType(
  Database db,
  String testId,
  String eventType,
) {
  final rows = db.select(
    "SELECT id, device_id, wall_time_ms, monotonic_us, lamport, payload "
    "FROM events WHERE test_id = ? AND event_type = ? "
    "ORDER BY wall_time_ms, id",
    <Object?>[testId, eventType],
  );
  return [
    for (final r in rows)
      TypedEventRow(
        id: r['id'] as int,
        deviceId: r['device_id'] as String,
        wallTimeMs: r['wall_time_ms'] as int,
        monotonicUs: r['monotonic_us'] as int,
        lamport: r['lamport'] as int,
        payload: _decodePayload(r['payload']),
      ),
  ];
}

// ---------------------------------------------------------------------------
// 4. peerPairsForDigests
// ---------------------------------------------------------------------------

/// Distinct peer pair observed in `digest_compared` events.
///
/// The pair is normalised by sorting the two device ids — `(a, b)` and
/// `(b, a)` map to the same [PeerPair].
class PeerPair {
  /// Lexicographically-smaller device id.
  final String a;

  /// Lexicographically-larger device id.
  final String b;

  PeerPair._(this.a, this.b);

  /// Build a normalised pair from two raw device ids.
  factory PeerPair(String x, String y) {
    final list = [x, y]..sort();
    return PeerPair._(list[0], list[1]);
  }

  /// Stable string key for use as a map key (`'a|b'`).
  String get key => '$a|$b';

  @override
  bool operator ==(Object other) =>
      other is PeerPair && other.a == a && other.b == b;

  @override
  int get hashCode => Object.hash(a, b);

  @override
  String toString() => 'PeerPair($a, $b)';
}

/// Return every distinct (peer_a, peer_b) pair that appears in any
/// `digest_compared` event for [testId]. Pairs are normalised so
/// `(d1,d2)` and `(d2,d1)` collapse to a single result.
List<PeerPair> peerPairsForDigests(Database db, String testId) {
  final rows = db.select(
    "SELECT payload FROM events "
    "WHERE test_id = ? AND event_type = 'digest_compared'",
    <Object?>[testId],
  );
  final seen = <String, PeerPair>{};
  for (final r in rows) {
    final p = _decodePayload(r['payload']);
    final a = p['peer_a_device'] as String?;
    final b = p['peer_b_device'] as String?;
    if (a == null || b == null) continue;
    final pair = PeerPair(a, b);
    seen[pair.key] = pair;
  }
  return seen.values.toList(growable: false);
}

// ---------------------------------------------------------------------------
// 5. rowCountPerDevice
// ---------------------------------------------------------------------------

/// For each device, count distinct row_ids in [table] whose
/// **latest-Lamport event** (across `local_write` + `data_update_applied`)
/// is NOT a delete. Returns `Map<deviceId, count>` — devices that ever
/// touched the table appear as keys (count may be 0 if every row's
/// latest event is a delete).
///
/// Counting semantics:
///   * Conflict branches stay OUT of the count: one logical row_id maps
///     to one count regardless of how many branches exist on the device.
///   * `is_deleted` defaults to `0` (alive) when absent — the V1
///     SyncEngine payloads do not currently carry a tombstone flag, so
///     coalescing to "alive" matches the 12-record-late-join semantics.
///   * Same-device `local_write` + `data_update_applied` events for the
///     same row collapse into one count entry (group by device + row).
///   * Other tables are ignored entirely.
Map<String, int> rowCountPerDevice(
  Database db,
  String testId,
  String table,
) {
  // LEFT JOIN against the set of every device that emitted ANY event
  // for this test. Without this, a device that received zero writes
  // for `table` (or whose latest events are all tombstones) drops out
  // of the result entirely — RowCountParity would then silently pass
  // because the mismatch would be invisible.
  final rows = db.select(
    '''
    WITH all_devices AS (
      SELECT DISTINCT device_id
      FROM events
      WHERE test_id = ?
    ),
    latest_per_row AS (
      SELECT
        device_id,
        json_extract(payload, '\$.row_id') AS row_id,
        COALESCE(json_extract(payload, '\$.is_deleted'), 0) AS is_deleted,
        ROW_NUMBER() OVER (
          PARTITION BY device_id, json_extract(payload, '\$.row_id')
          ORDER BY lamport DESC, wall_time_ms DESC, id DESC
        ) AS rn
      FROM events
      WHERE test_id = ?
        AND event_type IN ('local_write', 'data_update_applied')
        AND json_extract(payload, '\$.table') = ?
        AND json_extract(payload, '\$.row_id') IS NOT NULL
    ),
    counts AS (
      SELECT device_id, COUNT(*) AS n
      FROM latest_per_row
      WHERE rn = 1 AND is_deleted = 0
      GROUP BY device_id
    )
    SELECT d.device_id AS device_id,
           COALESCE(c.n, 0) AS n
    FROM all_devices d
    LEFT JOIN counts c USING (device_id)
    ''',
    <Object?>[testId, testId, table],
  );
  return <String, int>{
    for (final r in rows) r['device_id'] as String: r['n'] as int,
  };
}

// ---------------------------------------------------------------------------
// 6. lastWriteWallTime
// ---------------------------------------------------------------------------

/// The latest `wall_time_ms` of any `local_write` event for [testId],
/// or `null` if no `local_write` events exist. Used by latency-budget
/// primitives (e.g. `ConvergesWithin`) to anchor their deadlines.
int? lastWriteWallTime(Database db, String testId) {
  final r = db.select(
    "SELECT MAX(wall_time_ms) AS t FROM events "
    "WHERE test_id = ? AND event_type = 'local_write'",
    <Object?>[testId],
  );
  if (r.isEmpty) return null;
  return r.single['t'] as int?;
}
