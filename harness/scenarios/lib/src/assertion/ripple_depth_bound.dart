/// Phase D evaluation primitive: [RippleDepthBound].
///
/// Bounds the maximum "ripple depth" — the
/// largest stack of unresolved `conflict_raised` events on any single
/// row at any point in the test's chronological event timeline.
///
/// Algorithm (per `(table, row_id)`):
///   walk events in `wall_time_ms` order (then `monotonic_us` as
///   tiebreaker), maintaining a running depth counter:
///     - `conflict_raised`           → depth += 1
///     - `conflict_resolved_local`   → depth -= 1  (floored at 0)
///   max_depth = max depth observed across the walk.
///
/// The assertion fails when any row's `max_depth > bound`. Default
/// `bound = 3`.
///
/// Payload conventions:
///   - `conflict_raised`          : { table, row_id, ... }
///   - `conflict_resolved_local`  : { table, row_id, ... }
library;

import 'dart:convert';
import 'dart:math' as math;

import 'package:sqlite3/sqlite3.dart';

import 'assertion.dart';

Map<String, Object?> _decodePayload(Object? raw) {
  if (raw is! String || raw.isEmpty) return const <String, Object?>{};
  final decoded = jsonDecode(raw);
  if (decoded is Map) return Map<String, Object?>.from(decoded);
  return const <String, Object?>{};
}

/// `RippleDepthBound` — per-row conflict re-emergence stays bounded.
///
/// For each `(table, row_id)` that participates in any `conflict_raised`
/// or `conflict_resolved_local` event, walk the chronological event
/// timeline and track a depth counter that increments on raises and
/// decrements (floored at zero) on local resolutions. Asserts that the
/// maximum depth observed on any row is at most [bound].
class RippleDepthBound extends Assertion {
  /// Inclusive upper bound on per-row max ripple depth. Default 3.
  final int bound;

  RippleDepthBound({this.bound = 3});

  @override
  String get name => 'ripple_depth_bound';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'RippleDepthBound',
        'params': {'max_depth': bound},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    final rows = db.select(
      "SELECT event_type, payload, wall_time_ms, monotonic_us "
      "FROM events "
      "WHERE test_id = ? AND event_type IN ("
      "  'conflict_raised', 'conflict_resolved_local'"
      ") "
      "ORDER BY wall_time_ms ASC, monotonic_us ASC, id ASC",
      <Object?>[testId],
    );
    if (rows.isEmpty) {
      return const AssertionResult.pass(
        'no conflict events observed (depth=0)',
      );
    }

    // Per-row running and max depth.
    final running = <String, int>{};
    final maxDepth = <String, int>{};
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final table = p['table'] as String?;
      final rowId = p['row_id'] as String?;
      if (table == null || rowId == null) continue;
      final key = '$table/$rowId';
      final type = r['event_type'] as String;
      var d = running[key] ?? 0;
      if (type == 'conflict_raised') {
        d += 1;
      } else if (type == 'conflict_resolved_local') {
        d = math.max(0, d - 1);
      }
      running[key] = d;
      maxDepth[key] = math.max(maxDepth[key] ?? 0, d);
    }

    String? worstKey;
    var worst = 0;
    maxDepth.forEach((key, d) {
      if (d > worst) {
        worst = d;
        worstKey = key;
      }
    });

    final metrics = <String, Object?>{
      'max_depth': worst,
      'bound': bound,
      'worst_row': worstKey,
      'per_row_max_depth': Map<String, int>.from(maxDepth),
      'rows_observed': maxDepth.length,
    };

    if (worst <= bound) {
      return AssertionResult.pass(
        'max ripple depth $worst <= bound $bound '
        '(${maxDepth.length} row(s) observed)',
      );
    }
    return AssertionResult.fail(
      'ripple depth $worst on $worstKey > bound $bound',
      metrics: metrics,
    );
  }
}
