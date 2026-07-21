/// Built-in [Assertion] primitives — Phase 6 expansion (9 more, total 18).
///
/// Adds evaluation metrics covering mesh efficiency, anti-entropy
/// oscillation, bandwidth budgeting, per-table convergence, deterministic
/// conflict resolution, tombstone finality, digest-round cooldown, per-sender
/// ordering, and ESP32 buffer-overflow detection.
///
/// Payload conventions added by this file (extending the conventions
/// declared in `primitives.dart`):
///   - `mesh_forward`           : { message_id, fan_out }
///       fan_out = number of receivers a single mesh frame reached.
///   - `digest_compared`        : { table, peer_a_device, peer_b_device,
///                                  hash_match }
///       Logs the outcome of comparing two peers' digests for a table.
///   - `data_update_sent`       : { table, row_id, peer_device_id,
///                                  byte_size }
///       Extends Phase 4's count-only convention with per-message size.
///   - `conflict_detected`      : { row_id, lamport, winner }
///       winner is a stable string id (e.g. device_id of the winning
///       update) used by ConflictResolutionDeterminism.
///   - `data_update_applied`    : { table, row_id, send_seq,
///                                  sender_device_id }
///       send_seq optionally pairs an apply with the originating
///       `data_update_sent` event for ordering checks.
///   - `queue_op`               : { op } where op ∈ {enqueue, expire,
///                                  overflow, dequeue}.
///
/// All primitives below are pure-function reads; none mutate the DB.
library;

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

import 'assertion.dart';

Map<String, Object?> _decodePayload(Object? raw) {
  if (raw is! String || raw.isEmpty) return const <String, Object?>{};
  final decoded = jsonDecode(raw);
  if (decoded is Map) return Map<String, Object?>.from(decoded);
  return const <String, Object?>{};
}

/// `MeshFanOutEfficiency(min)` — average fan-out per unique mesh frame.
///
/// Interpretation: each `mesh_forward` event carries a `message_id` and a
/// `fan_out` (count of receivers). For each unique `message_id` we take
/// the maximum observed `fan_out` (since a single frame may be retried)
/// and divide by 1 — the message arrived once at the originating ESP32.
/// The assertion averages this ratio across all `message_id`s and fails
/// if the average is strictly less than [min]. High values indicate
/// healthy mesh fan-out; low values indicate isolated nodes.
class MeshFanOutEfficiency extends Assertion {
  /// Minimum acceptable average fan-out ratio.
  final double min;

  MeshFanOutEfficiency({required this.min});

  @override
  String get name => 'mesh_fan_out_efficiency(min=$min)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'MeshFanOutEfficiency',
        'params': {'min_ratio': min},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT payload FROM events "
      "WHERE test_id = ? AND event_type = 'mesh_forward'",
      <Object?>[testId],
    );
    if (rows.isEmpty) {
      return const AssertionResult.pass('no mesh_forward events');
    }
    final perMessage = <String, int>{};
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final mid = p['message_id'] as String?;
      final fanOut = (p['fan_out'] as num?)?.toInt();
      if (mid == null || fanOut == null) continue;
      final prev = perMessage[mid] ?? 0;
      if (fanOut > prev) perMessage[mid] = fanOut;
    }
    if (perMessage.isEmpty) {
      return const AssertionResult.fail(
        'mesh_forward events present but malformed (missing message_id/fan_out)',
      );
    }
    final total = perMessage.values.fold<int>(0, (a, b) => a + b);
    final avg = total / perMessage.length;
    if (avg < min) {
      return AssertionResult.fail(
        'avg fan-out ${avg.toStringAsFixed(3)} < min ${min.toStringAsFixed(3)}',
        metrics: <String, Object?>{
          'avg_fan_out': avg,
          'min_required': min,
          'unique_messages': perMessage.length,
        },
      );
    }
    return AssertionResult.pass(
      'avg fan-out ${avg.toStringAsFixed(3)} across ${perMessage.length} message(s)',
    );
  }
}

/// `AntiEntropyRoundCount(below)` — count of digest rounds per peer pair.
///
/// A "round" for peer pair (A,B) is one `digest_announced` followed by a
/// `digest_compared` mentioning both peers. High counts indicate the
/// anti-entropy loop is oscillating without converging. Fails if any
/// peer pair has at least [below] rounds.
class AntiEntropyRoundCount extends Assertion {
  /// Strict upper bound on rounds per peer pair.
  final int below;

  AntiEntropyRoundCount({required this.below});

  @override
  String get name => 'anti_entropy_round_count(below=$below)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'AntiEntropyRoundCount',
        'params': {'max_rounds': below},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final compared = db.select(
      "SELECT payload FROM events "
      "WHERE test_id = ? AND event_type = 'digest_compared'",
      <Object?>[testId],
    );
    final perPair = <String, int>{};
    for (final r in compared) {
      final p = _decodePayload(r['payload']);
      final a = p['peer_a_device'] as String?;
      final b = p['peer_b_device'] as String?;
      if (a == null || b == null) continue;
      final key = ([a, b]..sort()).join('|');
      perPair[key] = (perPair[key] ?? 0) + 1;
    }
    if (perPair.isEmpty) {
      return const AssertionResult.pass('no digest_compared events');
    }
    final hot = <String, int>{};
    perPair.forEach((k, v) {
      if (v >= below) hot[k] = v;
    });
    if (hot.isNotEmpty) {
      return AssertionResult.fail(
        '${hot.length} peer pair(s) at or above $below rounds',
        metrics: <String, Object?>{
          'hot_pairs': hot,
          'limit': below,
          'all_pairs': perPair,
        },
      );
    }
    final maxV = perPair.values.reduce((a, b) => a > b ? a : b);
    return AssertionResult.pass(
      '${perPair.length} pair(s); max rounds=$maxV (below $below)',
    );
  }
}

/// `BandwidthBudget(below)` — sum of `byte_size` across `data_update_sent`.
///
/// Fails if total bytes sent across the test exceeds [below]. Useful for
/// asserting that a scenario's chatter stays within an energy/bandwidth
/// budget. Events without a `byte_size` field contribute zero.
class BandwidthBudget extends Assertion {
  /// Inclusive upper bound on total bytes sent.
  final int below;

  BandwidthBudget({required this.below});

  @override
  String get name => 'bandwidth_budget(below=$below)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'BandwidthBudget',
        'params': {'max_bytes': below},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT payload FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_sent'",
      <Object?>[testId],
    );
    var total = 0;
    var counted = 0;
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final size = (p['byte_size'] as num?)?.toInt();
      if (size == null) continue;
      total += size;
      counted++;
    }
    if (total > below) {
      return AssertionResult.fail(
        'total ${total}B exceeds budget ${below}B',
        metrics: <String, Object?>{
          'total_bytes': total,
          'budget_bytes': below,
          'sent_events': counted,
        },
      );
    }
    return AssertionResult.pass(
      'total ${total}B within budget ${below}B (n=$counted)',
    );
  }
}

/// `PerTableConvergence(table)` — finer-grained variant of `AllRolesAgree`.
///
/// Reports the slowest device's last `data_update_applied` wall-time for
/// the given table. Fails if any device that ever applied to the table
/// disagrees on the latest `(row_id, lamport, is_deleted)` tuple.
class PerTableConvergence extends Assertion {
  /// Logical table name (matches `payload.table`).
  final String table;

  PerTableConvergence(this.table);

  @override
  String get name => 'per_table_convergence($table)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'PerTableConvergence',
        'params': {'table': table},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT device_id, lamport, wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    final latest = <String, Map<String, List<Object?>>>{};
    final lastApplyMs = <String, int>{};
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      if (p['table'] != table) continue;
      final rid = p['row_id'] as String?;
      if (rid == null) continue;
      final dev = r['device_id'] as String;
      final lam = r['lamport'] as int;
      final del = (p['is_deleted'] as bool?) ?? false;
      final ts = r['wall_time_ms'] as int;
      latest.putIfAbsent(rid, () => <String, List<Object?>>{})[dev] =
          [lam, del];
      final prev = lastApplyMs[dev] ?? -1;
      if (ts > prev) lastApplyMs[dev] = ts;
    }
    if (latest.isEmpty) {
      return AssertionResult.pass('no applies for table $table');
    }
    final disagreements = <String>[];
    for (final entry in latest.entries) {
      final tuples = entry.value.values
          .map((v) => '${v[0]}|${v[1]}')
          .toSet();
      if (tuples.length > 1) disagreements.add(entry.key);
    }
    var slowestDev = '';
    var slowestMs = -1;
    lastApplyMs.forEach((d, t) {
      if (t > slowestMs) {
        slowestMs = t;
        slowestDev = d;
      }
    });
    if (disagreements.isNotEmpty) {
      return AssertionResult.fail(
        'table $table diverges on ${disagreements.length} row(s)',
        metrics: <String, Object?>{
          'disagreeing_rows': disagreements,
          'slowest_device': slowestDev,
          'slowest_apply_ms': slowestMs,
        },
      );
    }
    return AssertionResult.pass(
      'table $table converged; slowest=$slowestDev @${slowestMs}ms',
    );
  }
}

/// `ConflictResolutionDeterminism` — deterministic conflict winners.
///
/// For every (row_id, lamport) tuple that appears in any
/// `conflict_detected` event, every device that observed the conflict
/// must record the same `winner` string. Different winners across roles
/// indicates non-determinism in the resolver.
class ConflictResolutionDeterminism extends Assertion {
  @override
  String get name => 'conflict_resolution_determinism';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'ConflictResolutionDeterminism',
        'params': <String, Object?>{},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT device_id, payload FROM events "
      "WHERE test_id = ? AND event_type = 'conflict_detected'",
      <Object?>[testId],
    );
    final winners = <String, Set<String>>{};
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final rid = p['row_id'] as String?;
      final lam = (p['lamport'] as num?)?.toInt();
      final winner = p['winner'] as String?;
      if (rid == null || lam == null || winner == null) continue;
      final key = '$rid|$lam';
      winners.putIfAbsent(key, () => <String>{}).add(winner);
    }
    if (winners.isEmpty) {
      return const AssertionResult.pass('no conflict_detected events');
    }
    final divergent = <String, Set<String>>{};
    winners.forEach((k, v) {
      if (v.length > 1) divergent[k] = v;
    });
    if (divergent.isNotEmpty) {
      return AssertionResult.fail(
        '${divergent.length} (row,lamport) tuple(s) have disagreeing winners',
        metrics: <String, Object?>{
          'divergent': divergent.map((k, v) => MapEntry(k, v.toList())),
        },
      );
    }
    return AssertionResult.pass(
      '${winners.length} conflict tuple(s); all winners agreed',
    );
  }
}

/// `TombstoneFinality` — once a row is tombstoned on a device, no later
/// non-tombstone `data_update_applied` may appear on that same device
/// for that row. Walks events in `(device_id, monotonic_us)` order.
class TombstoneFinality extends Assertion {
  @override
  String get name => 'tombstone_finality';

  @override
  Map<String, Object?> describe() =>
      {'primitive': 'TombstoneFinality', 'params': <String, Object?>{}};

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT device_id, monotonic_us, payload, id FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied' "
      "ORDER BY device_id, monotonic_us, id",
      <Object?>[testId],
    );
    // (device|rowId) -> tombstoned?
    final tombstoned = <String, bool>{};
    final violations = <Map<String, Object?>>[];
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final rid = p['row_id'] as String?;
      if (rid == null) continue;
      final dev = r['device_id'] as String;
      final del = (p['is_deleted'] as bool?) ?? false;
      final key = '$dev|$rid';
      if (tombstoned[key] == true && !del) {
        violations.add(<String, Object?>{
          'device': dev,
          'row_id': rid,
          'event_id': r['id'],
        });
      }
      if (del) tombstoned[key] = true;
    }
    if (violations.isEmpty) {
      return AssertionResult.pass(
        '${tombstoned.length} (device,row) tombstone(s) all final',
      );
    }
    return AssertionResult.fail(
      '${violations.length} post-tombstone non-tombstone apply(ies)',
      metrics: <String, Object?>{'violations': violations},
    );
  }
}

/// `DigestRoundCooldownObserved(cooldown)` — between any two consecutive
/// `digest_compared` events for the same peer pair where `hash_match`
/// is false (mismatch), the wall-time gap must be at least [cooldown].
class DigestRoundCooldownObserved extends Assertion {
  /// Minimum spacing between consecutive mismatches per peer pair.
  final Duration cooldown;

  DigestRoundCooldownObserved(this.cooldown);

  @override
  String get name =>
      'digest_round_cooldown_observed(${cooldown.inMilliseconds}ms)';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'DigestRoundCooldownObserved',
        'params': {'cooldown_ms': cooldown.inMilliseconds},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT wall_time_ms, payload, id FROM events "
      "WHERE test_id = ? AND event_type = 'digest_compared' "
      "ORDER BY wall_time_ms, id",
      <Object?>[testId],
    );
    final lastMismatchMs = <String, int>{};
    final violations = <Map<String, Object?>>[];
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final a = p['peer_a_device'] as String?;
      final b = p['peer_b_device'] as String?;
      final match = (p['hash_match'] as bool?) ?? false;
      if (a == null || b == null) continue;
      if (match) continue;
      final key = ([a, b]..sort()).join('|');
      final ts = r['wall_time_ms'] as int;
      final prev = lastMismatchMs[key];
      if (prev != null && (ts - prev) < cooldown.inMilliseconds) {
        violations.add(<String, Object?>{
          'pair': key,
          'prev_ms': prev,
          'curr_ms': ts,
          'gap_ms': ts - prev,
        });
      }
      lastMismatchMs[key] = ts;
    }
    if (violations.isEmpty) {
      return AssertionResult.pass(
        '${lastMismatchMs.length} pair(s) respect ${cooldown.inMilliseconds}ms cooldown',
      );
    }
    return AssertionResult.fail(
      '${violations.length} cooldown violation(s)',
      metrics: <String, Object?>{
        'violations': violations,
        'cooldown_ms': cooldown.inMilliseconds,
      },
    );
  }
}

/// `DataUpdateOrderingPerSender` — for each (sender, receiver) pair, the
/// receiver's `data_update_applied` events (filtered to those sent by
/// `sender`) must appear in non-decreasing `send_seq` order. Retries
/// (duplicate send_seq) are tolerated; only strict regressions fail.
///
/// Apply events are paired to senders via `payload.sender_device_id`,
/// matched against the receiver's own `device_id` column.
class DataUpdateOrderingPerSender extends Assertion {
  @override
  String get name => 'data_update_ordering_per_sender';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'DataUpdateOrderingPerSender',
        'params': <String, Object?>{},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final applies = db.select(
      "SELECT device_id, monotonic_us, payload, id FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied' "
      "ORDER BY device_id, monotonic_us, id",
      <Object?>[testId],
    );
    // (sender, receiver) -> last seen send_seq
    final lastSeq = <String, int>{};
    final violations = <Map<String, Object?>>[];
    for (final r in applies) {
      final p = _decodePayload(r['payload']);
      final seq = (p['send_seq'] as num?)?.toInt();
      final sender = p['sender_device_id'] as String?;
      if (seq == null || sender == null) continue;
      final receiver = r['device_id'] as String;
      final key = '$sender|$receiver';
      final prev = lastSeq[key];
      if (prev != null && seq < prev) {
        violations.add(<String, Object?>{
          'sender': sender,
          'receiver': receiver,
          'prev_seq': prev,
          'curr_seq': seq,
        });
      }
      if (prev == null || seq >= prev) lastSeq[key] = seq;
    }
    if (violations.isEmpty) {
      return AssertionResult.pass(
        'ordering preserved across ${lastSeq.length} (sender,receiver) pair(s)',
      );
    }
    return AssertionResult.fail(
      '${violations.length} ordering violation(s)',
      metrics: <String, Object?>{'violations': violations},
    );
  }
}

/// `NoBufferOverflow` — no `queue_op` event with `op=overflow` should be
/// emitted by any device. ESP32 firmware emits this when an inbound
/// frame is dropped due to a full buffer.
class NoBufferOverflow extends Assertion {
  @override
  String get name => 'no_buffer_overflow';

  @override
  Map<String, Object?> describe() =>
      {'primitive': 'NoBufferOverflow', 'params': <String, Object?>{}};

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT device_id, wall_time_ms, payload, id FROM events "
      "WHERE test_id = ? AND event_type = 'queue_op'",
      <Object?>[testId],
    );
    final overflows = <Map<String, Object?>>[];
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final op = p['op'] as String?;
      if (op != 'overflow') continue;
      overflows.add(<String, Object?>{
        'device': r['device_id'],
        'wall_time_ms': r['wall_time_ms'],
        'event_id': r['id'],
      });
    }
    if (overflows.isEmpty) {
      return AssertionResult.pass(
        'no overflow among ${rows.length} queue_op event(s)',
      );
    }
    return AssertionResult.fail(
      '${overflows.length} overflow event(s) emitted',
      metrics: <String, Object?>{'overflows': overflows},
    );
  }
}
