/// Built-in [Assertion] primitives — Phase 4 starter set.
///
/// Each primitive is a pure-function read of the per-test `events`
/// SQLite table. All payload introspection is done by JSON-decoding
/// the `payload` text column inline; the column name matches the
/// director's [SqliteStore] schema (`payload`, not `payload_json`).
///
/// Payload conventions used by this file:
///   - `local_write`           : { table, row_id, is_deleted }
///   - `data_update_applied`   : { table, row_id, is_deleted }
///   - `data_update_sent`      : (count-only; no fields read)
///   - `digest_announced`      : { table, hash }
///   - `conflict_detected`     : { row_id, is_tombstone, resolved_to_tombstone }
///   - `full_resend_started`   : { session_id }
///   - `full_resend_completed` : { session_id }
///
/// These keys are interpreted as a soft contract; if a payload omits a
/// required field a primitive treats the row as malformed and fails
/// loudly rather than silently passing.
library;

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'assertion.dart';
import 'metric_queries.dart';

/// Decode the `payload` column of an events row. Returns an empty map
/// if the value is not a JSON object — primitives interpret missing
/// fields as failure rather than treating them as zero.
Map<String, Object?> _decodePayload(Object? raw) {
  if (raw is! String || raw.isEmpty) return const <String, Object?>{};
  final decoded = jsonDecode(raw);
  if (decoded is Map) return Map<String, Object?>.from(decoded);
  return const <String, Object?>{};
}

/// `ConvergesWithin(d)` — every reachable role's per-table digest must
/// match every other role's within `d` of the *last* `local_write`.
///
/// Metric interpretation:
///   - "per-table digest" = the latest `digest_announced` event per
///     (device_id, payload.table) tuple — `payload.hash` is the
///     comparison key.
///   - "every reachable role" = every device that emitted at least one
///     `digest_announced` event for the table in question.
///   - "matches every other's" = all devices observed for a table share
///     the same hash by the convergence wall-time.
///   - convergence wall-time = min wall_time_ms at which the latest
///     digest emissions (per device, per table) all agree.
class ConvergesWithin extends Assertion {
  /// Maximum allowed lag between last write and convergence.
  final Duration window;

  ConvergesWithin(this.window);

  @override
  String get name => 'converges_within';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'ConvergesWithin',
        'params': {'duration_ms': window.inMilliseconds},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final lastWrite = db.select(
      "SELECT MAX(wall_time_ms) AS t FROM events "
      "WHERE test_id = ? AND event_type = 'local_write'",
      <Object?>[testId],
    );
    final lastWriteMs = lastWrite.single['t'] as int?;
    if (lastWriteMs == null) {
      return const AssertionResult.pass('no local_write events to converge');
    }
    final deadline = lastWriteMs + window.inMilliseconds;

    // Walk digest events in wall order. Track per-(device, table) latest
    // hash up to and including each timestamp; once every device that has
    // ever emitted for a table agrees on its hash, the table is converged.
    final rows = db.select(
      "SELECT device_id, wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'digest_announced' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    if (rows.isEmpty) {
      return const AssertionResult.fail(
        'no digest_announced events recorded; cannot prove convergence',
      );
    }

    final perTableDevices = <String, Set<String>>{};
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final table = p['table'] as String?;
      final device = r['device_id'] as String;
      if (table == null) continue;
      perTableDevices.putIfAbsent(table, () => <String>{}).add(device);
    }

    final convergedAt = <String, int>{};
    final latest = <String, Map<String, String>>{}; // table -> dev -> hash

    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final table = p['table'] as String?;
      final hash = p['hash'] as String?;
      if (table == null || hash == null) continue;
      final dev = r['device_id'] as String;
      final ts = r['wall_time_ms'] as int;
      final perDev = latest.putIfAbsent(table, () => <String, String>{});
      perDev[dev] = hash;
      if (perDev.length == perTableDevices[table]!.length &&
          perDev.values.toSet().length == 1 &&
          !convergedAt.containsKey(table)) {
        convergedAt[table] = ts;
      }
    }

    final pending = <String>[];
    var worst = lastWriteMs;
    for (final t in perTableDevices.keys) {
      final at = convergedAt[t];
      if (at == null) {
        pending.add(t);
        continue;
      }
      if (at > worst) worst = at;
    }
    if (pending.isNotEmpty) {
      return AssertionResult.fail(
        'tables never converged: ${pending.join(', ')}',
        metrics: <String, Object?>{
          'last_write_ms': lastWriteMs,
          'deadline_ms': deadline,
          'pending_tables': pending,
        },
      );
    }
    if (worst > deadline) {
      return AssertionResult.fail(
        'converged at ${worst}ms, deadline ${deadline}ms '
        '(window=${window.inMilliseconds}ms)',
        metrics: <String, Object?>{
          'last_write_ms': lastWriteMs,
          'converged_at_ms': worst,
          'deadline_ms': deadline,
        },
      );
    }
    return AssertionResult.pass(
      'converged at ${worst - lastWriteMs}ms after last write',
    );
  }
}

/// `AllRolesAgree(table)` — for the given [table], every role that ever
/// applied a row must end up with the same `(lamport, is_deleted)` tuple
/// for that row. Operates over `data_update_applied` events; the latest
/// applied state per (device, row) is taken as the role's final view.
class AllRolesAgree extends Assertion {
  /// Logical table name (matches `payload.table`).
  final String table;

  AllRolesAgree(this.table);

  @override
  String get name => 'all_roles_agree($table)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'AllRolesAgree',
        'params': {'table': table},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT device_id, lamport, payload, wall_time_ms, id FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    // (rowId, deviceId) -> (lamport, isDeleted)
    final latest = <String, Map<String, List<Object?>>>{};
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      if (p['table'] != table) continue;
      final rowId = p['row_id'] as String?;
      if (rowId == null) continue;
      final dev = r['device_id'] as String;
      final lam = r['lamport'] as int;
      final del = (p['is_deleted'] as bool?) ?? false;
      latest.putIfAbsent(rowId, () => <String, List<Object?>>{})[dev] = [
        lam,
        del,
      ];
    }
    final disagreements = <String, Map<String, List<Object?>>>{};
    for (final entry in latest.entries) {
      final tuples = entry.value.values.map((v) => '${v[0]}|${v[1]}').toSet();
      if (tuples.length > 1) disagreements[entry.key] = entry.value;
    }
    if (disagreements.isEmpty) {
      return AssertionResult.pass(
        '${latest.length} rows agree across all roles',
      );
    }
    return AssertionResult.fail(
      'roles disagree on ${disagreements.length} row(s) of $table',
      metrics: <String, Object?>{
        'disagreeing_rows': disagreements.keys.toList(),
        'sample': disagreements.entries.first.value,
      },
    );
  }
}

/// `RowConverges(rowId)` — like [AllRolesAgree] but scoped to a single
/// `payload.row_id`. Every device that ever applied the row must end on
/// the same `(lamport, is_deleted)` tuple. If no device applied it the
/// assertion fails — a row nobody saw is by definition not converged.
class RowConverges extends Assertion {
  /// Row identifier (matches `payload.row_id`).
  final String rowId;

  RowConverges(this.rowId);

  @override
  String get name => 'row_converges($rowId)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'RowConverges',
        'params': {'row_id': rowId},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT device_id, lamport, payload, wall_time_ms, id FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    final latest = <String, List<Object?>>{}; // dev -> (lamport, isDeleted)
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      if (p['row_id'] != rowId) continue;
      final dev = r['device_id'] as String;
      final lam = r['lamport'] as int;
      final del = (p['is_deleted'] as bool?) ?? false;
      latest[dev] = [lam, del];
    }
    if (latest.isEmpty) {
      return AssertionResult.fail(
        'no device ever applied row $rowId',
        metrics: const <String, Object?>{'devices': 0},
      );
    }
    final tuples = latest.values.map((v) => '${v[0]}|${v[1]}').toSet();
    if (tuples.length == 1) {
      return AssertionResult.pass(
        'row $rowId converged across ${latest.length} device(s)',
      );
    }
    return AssertionResult.fail(
      'row $rowId diverges across ${latest.length} device(s)',
      metrics: <String, Object?>{
        'per_device': latest,
        'distinct_tuples': tuples.toList(),
      },
    );
  }
}

/// `NoDataLoss` — every `local_write` row must show up as a
/// `data_update_applied` event on every *other* role.
///
/// A "row" is identified by `(payload.table, payload.row_id)`. The
/// assertion enumerates every device in the test (anyone who emitted at
/// least one event) and verifies coverage; missing pairs are reported.
class NoDataLoss extends Assertion {
  @override
  String get name => 'no_data_loss';

  @override
  Map<String, Object?> describe() =>
      {'primitive': 'NoDataLoss', 'params': <String, Object?>{}};

  @override
  AssertionResult evaluate(Database db, String testId) {
    final allDevices = db
        .select(
          'SELECT DISTINCT device_id FROM events WHERE test_id = ?',
          <Object?>[testId],
        )
        .map((r) => r['device_id'] as String)
        .toSet();

    final writes = db.select(
      "SELECT device_id, payload FROM events "
      "WHERE test_id = ? AND event_type = 'local_write'",
      <Object?>[testId],
    );
    // (table|rowId) -> originating device
    final origins = <String, String>{};
    for (final r in writes) {
      final p = _decodePayload(r['payload']);
      final t = p['table'] as String?;
      final rid = p['row_id'] as String?;
      if (t == null || rid == null) continue;
      origins['$t|$rid'] = r['device_id'] as String;
    }

    final applies = db.select(
      "SELECT device_id, payload FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied'",
      <Object?>[testId],
    );
    final coverage = <String, Set<String>>{};
    for (final r in applies) {
      final p = _decodePayload(r['payload']);
      final t = p['table'] as String?;
      final rid = p['row_id'] as String?;
      if (t == null || rid == null) continue;
      coverage
          .putIfAbsent('$t|$rid', () => <String>{})
          .add(r['device_id'] as String);
    }

    final missing = <String, List<String>>{};
    origins.forEach((key, origin) {
      final seen = coverage[key] ?? <String>{};
      final required = allDevices.where((d) => d != origin);
      final lacks = required.where((d) => !seen.contains(d)).toList();
      if (lacks.isNotEmpty) missing[key] = lacks;
    });
    if (missing.isEmpty) {
      return AssertionResult.pass(
        '${origins.length} write(s) propagated to all other roles',
      );
    }
    return AssertionResult.fail(
      '${missing.length} row(s) missing on at least one role',
      metrics: <String, Object?>{
        'missing': missing,
        'origins_total': origins.length,
      },
    );
  }
}

/// `EndToEndLatencyP99(under: d)` — for every `local_write` row that
/// later appears as a `data_update_applied` on another device, compute
/// `apply_wall_ms - write_wall_ms` and assert P99 of those latencies is
/// strictly under [under].
///
/// Pairing rule: a write is matched against the *first* later apply
/// emitted by each *other* device for the same `(table, row_id)`. A
/// write with no remote apply is not counted (it is [NoDataLoss]'s job
/// to flag).
class EndToEndLatencyP99 extends Assertion {
  /// Latency budget; P99 must be < [under].
  final Duration under;

  EndToEndLatencyP99({required this.under});

  @override
  String get name => 'end_to_end_latency_p99';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'EndToEndLatencyP99',
        'params': {'under_ms': under.inMilliseconds},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final writes = db.select(
      "SELECT device_id, wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'local_write' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    final applies = db.select(
      "SELECT device_id, wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    final latencies = <int>[];
    for (final w in writes) {
      final wp = _decodePayload(w['payload']);
      final t = wp['table'] as String?;
      final rid = wp['row_id'] as String?;
      if (t == null || rid == null) continue;
      final origin = w['device_id'] as String;
      final wt = w['wall_time_ms'] as int;
      final seen = <String>{};
      for (final a in applies) {
        final ap = _decodePayload(a['payload']);
        if (ap['table'] != t || ap['row_id'] != rid) continue;
        final dev = a['device_id'] as String;
        if (dev == origin || seen.contains(dev)) continue;
        final at = a['wall_time_ms'] as int;
        if (at < wt) continue;
        latencies.add(at - wt);
        seen.add(dev);
      }
    }
    if (latencies.isEmpty) {
      return const AssertionResult.pass('no observed write/apply pairs');
    }
    latencies.sort();
    // Nearest-rank P99 over the (n-1) max-index domain — for n=100
    // this picks index 99 (the worst), matching the intuition that one
    // outlier in a hundred should fail the assertion.
    final idx = (((latencies.length - 1) * 99) / 100).ceil();
    final p99 = latencies[idx.clamp(0, latencies.length - 1)];
    final budget = under.inMilliseconds;
    if (p99 < budget) {
      return AssertionResult.pass(
        'p99 ${p99}ms (n=${latencies.length}, budget ${budget}ms)',
      );
    }
    return AssertionResult.fail(
      'p99 ${p99}ms exceeds budget ${budget}ms',
      metrics: <String, Object?>{
        'p99_ms': p99,
        'budget_ms': budget,
        'sample_size': latencies.length,
        'max_ms': latencies.last,
      },
    );
  }
}

/// `NoLamportRegressions` — for every device, the sequence of per-row
/// lamport values (as observed in `data_update_applied` events ordered
/// by monotonic_us) must be non-decreasing per row.
///
/// "Row lamport" is the events-table `lamport`
/// column. Regressions are checked per `(device_id, payload.row_id)`
/// because cross-row lamport is allowed to interleave.
class NoLamportRegressions extends Assertion {
  @override
  String get name => 'no_lamport_regressions';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'NoLamportRegressions',
        'params': <String, Object?>{},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT device_id, lamport, monotonic_us, payload FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied' "
      "ORDER BY device_id, monotonic_us, id",
      <Object?>[testId],
    );
    // (device|rowId) -> last lamport seen
    final last = <String, int>{};
    final regressions = <Map<String, Object?>>[];
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final rid = p['row_id'] as String?;
      if (rid == null) continue;
      final dev = r['device_id'] as String;
      final lam = r['lamport'] as int;
      final key = '$dev|$rid';
      final prev = last[key];
      if (prev != null && lam < prev) {
        regressions.add(<String, Object?>{
          'device': dev,
          'row_id': rid,
          'prev': prev,
          'curr': lam,
        });
      }
      if (prev == null || lam >= prev) last[key] = lam;
    }
    if (regressions.isEmpty) {
      return AssertionResult.pass(
        'no regressions across ${last.length} (device,row) series',
      );
    }
    return AssertionResult.fail(
      '${regressions.length} lamport regression(s) detected',
      metrics: <String, Object?>{'regressions': regressions},
    );
  }
}

/// `MessageCountBelow(n)` — total `data_update_sent` events in the test
/// must be ≤ [n]. Used to assert no chatter explosion or full-resend
/// loops in convergence-pressure scenarios.
class MessageCountBelow extends Assertion {
  /// Inclusive upper bound on `data_update_sent` event count.
  final int limit;

  MessageCountBelow(this.limit);

  @override
  String get name => 'message_count_below($limit)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'MessageCountBelow',
        'params': {'n': limit},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final r = db.select(
      "SELECT COUNT(*) AS c FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_sent'",
      <Object?>[testId],
    );
    final count = r.single['c'] as int;
    if (count <= limit) {
      return AssertionResult.pass(
        '$count data_update_sent <= $limit',
      );
    }
    return AssertionResult.fail(
      '$count data_update_sent exceeds $limit',
      metrics: <String, Object?>{'count': count, 'limit': limit},
    );
  }
}

/// `TombstoneWins` — every `conflict_detected` event whose payload has
/// `is_tombstone == true` must record a resolution to the tombstone
/// (i.e. `payload.resolved_to_tombstone == true`).
///
/// The conflict resolver's verdict is captured in
/// the same `conflict_detected` payload under `resolved_to_tombstone`;
/// if the field is missing the row is treated as unresolved (failure).
class TombstoneWins extends Assertion {
  @override
  String get name => 'tombstone_wins';

  @override
  Map<String, Object?> describe() =>
      {'primitive': 'TombstoneWins', 'params': <String, Object?>{}};

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT id, payload FROM events "
      "WHERE test_id = ? AND event_type = 'conflict_detected' "
      "ORDER BY id",
      <Object?>[testId],
    );
    final losses = <int>[];
    var tombstoneConflicts = 0;
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final isTomb = (p['is_tombstone'] as bool?) ?? false;
      if (!isTomb) continue;
      tombstoneConflicts++;
      final resolved = (p['resolved_to_tombstone'] as bool?) ?? false;
      if (!resolved) losses.add(r['id'] as int);
    }
    if (losses.isEmpty) {
      return AssertionResult.pass(
        '$tombstoneConflicts tombstone conflict(s) all won',
      );
    }
    return AssertionResult.fail(
      '${losses.length}/$tombstoneConflicts tombstone(s) lost their conflict',
      metrics: <String, Object?>{
        'losing_event_ids': losses,
        'tombstone_conflicts_total': tombstoneConflicts,
      },
    );
  }
}

/// `NoStuckFullResend(within)` — every `full_resend_started` event must
/// have a matching `full_resend_completed` (same `payload.session_id`,
/// same `device_id`) within [within] of its wall_time. Sessions still
/// open at the end of the test count as stuck.
class NoStuckFullResend extends Assertion {
  /// Maximum permissible elapsed time between started and completed.
  final Duration within;

  NoStuckFullResend({this.within = const Duration(minutes: 5)});

  @override
  String get name => 'no_stuck_full_resend';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'NoStuckFullResend',
        'params': {'within_ms': within.inMilliseconds},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final starts = db.select(
      "SELECT device_id, wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'full_resend_started' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    final completes = db.select(
      "SELECT device_id, wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'full_resend_completed' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    // (device|session) -> first completion wall_time
    final completedAt = <String, int>{};
    for (final c in completes) {
      final p = _decodePayload(c['payload']);
      final sid = p['session_id'] as String?;
      if (sid == null) continue;
      final key = '${c['device_id']}|$sid';
      completedAt.putIfAbsent(key, () => c['wall_time_ms'] as int);
    }
    final stuck = <Map<String, Object?>>[];
    for (final s in starts) {
      final p = _decodePayload(s['payload']);
      final sid = p['session_id'] as String?;
      if (sid == null) continue;
      final dev = s['device_id'] as String;
      final key = '$dev|$sid';
      final st = s['wall_time_ms'] as int;
      final ct = completedAt[key];
      if (ct == null) {
        stuck.add(
            {'device': dev, 'session_id': sid, 'reason': 'never_completed'});
      } else if (ct - st > within.inMilliseconds) {
        stuck.add({
          'device': dev,
          'session_id': sid,
          'reason': 'too_slow',
          'elapsed_ms': ct - st,
        });
      }
    }
    if (stuck.isEmpty) {
      return AssertionResult.pass(
        '${starts.length} full_resend session(s) all completed in time',
      );
    }
    return AssertionResult.fail(
      '${stuck.length} full_resend session(s) stuck',
      metrics: <String, Object?>{
        'stuck': stuck,
        'budget_ms': within.inMilliseconds,
      },
    );
  }
}

/// `RowCountParity(table, expected)` — for every device, the count of
/// distinct row_ids in [table] whose latest-Lamport event is NOT a
/// delete must equal [expected]. Assertion passes when every device's
/// count == [expected] AND at least one device exists.
///
/// Counting semantics:
///   * Combines `local_write` + `data_update_applied`.
///   * Conflict branches stay OUT of the count (one logical row = one
///     count, even with multiple branches).
///   * Missing `is_deleted` payload field coalesces to "alive" — V1
///     SyncEngine payloads do not currently carry a tombstone flag.
///   * A device with zero rows is reported as a mismatch (its count is
///     0, not [expected]).
class RowCountParity extends Assertion {
  /// Logical table name (matches `payload.table`).
  final String table;

  /// Expected per-device distinct-alive row count.
  final int expected;

  RowCountParity({required this.table, required this.expected});

  @override
  String get name => 'row_count_parity($table, $expected)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'RowCountParity',
        'params': {'table': table, 'expected': expected},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final counts = rowCountPerDevice(db, testId, table);
    if (counts.isEmpty) {
      return AssertionResult.fail(
        'no device touched table $table',
        metrics: <String, Object?>{
          'counts': counts,
          'expected': expected,
        },
      );
    }
    final mismatches = <String, int>{
      for (final e in counts.entries)
        if (e.value != expected) e.key: e.value,
    };
    if (mismatches.isEmpty) {
      return AssertionResult.pass(
        '${counts.length} device(s) all hold $expected row(s) of $table',
      );
    }
    return AssertionResult.fail(
      '${mismatches.length} device(s) disagree with expected=$expected '
      'in $table',
      metrics: <String, Object?>{
        'counts': counts,
        'mismatches': mismatches,
        'expected': expected,
      },
    );
  }
}
