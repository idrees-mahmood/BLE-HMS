/// Phase D evaluation primitive: [MerkleBandwidthRatio].
///
/// Accounts for Merkle reconciliation bytes against an applied-row estimate.
///
/// `actual_bytes = SUM(byte_size)` across the anti-entropy exchange.
/// Current manifest path (2026-06-03+):
///   - `manifest_request_received`
///   - `manifest_page_sent`   (the O(N) `(rowId, leafHash)` metadata)
///   - `batch_row_request_received`
///   - `data_update_sent`     (the divergent row payloads)
/// Legacy Merkle-walk path, retained so archived runs still score:
///   - `merkle_walk_request_sent`
///   - `merkle_walk_response_received`
///   - `row_request_sent`
///
/// `baseline_bytes = (unique (table, row_id) count from
///                   data_update_applied) × perRowEstimateBytes`
///
/// Passes when `actual_bytes < baseline_bytes × ratio`.
///
/// Defaults: `ratio = 0.5`, `perRowEstimateBytes = 300`.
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

/// `MerkleBandwidthRatio` — anti-entropy traffic compared with an applied-row
/// byte estimate.
///
/// Sums `byte_size` across every message in the anti-entropy exchange:
/// the manifest control traffic (`manifest_request_received`,
/// `manifest_page_sent`, `batch_row_request_received`), the divergent-row
/// `data_update_sent`, and the legacy Merkle-walk events. It compares the
/// total against unique `(table, row_id)` pairs observed in
/// `data_update_applied` events times [perRowEstimateBytes]. Locally seeded
/// rows are absent from that count, so this is not an N-row/full-table
/// baseline.
///
/// Passes when `actual / baseline < ratio`. With the defaults
/// (`ratio = 0.5`, `perRowEstimateBytes = 300`), reconciliation must move
/// strictly less than half of the applied-row estimate at 300 B/row.
class MerkleBandwidthRatio extends Assertion {
  /// Strict upper bound on `actual / baseline`. Default 0.5.
  final double ratio;

  /// Estimated wire bytes per applied row. The
  /// evaluation uses ~300 bytes/row as a conservative envelope for a
  /// JSON-encoded row including envelope overhead.
  final int perRowEstimateBytes;

  MerkleBandwidthRatio({
    this.ratio = 0.5,
    this.perRowEstimateBytes = 300,
  });

  @override
  String get name => 'merkle_bandwidth_ratio';

  @override
  Map<String, Object?> describe() => {
        'primitive': 'MerkleBandwidthRatio',
        'params': {'min_ratio': ratio, 'per_row_estimate_bytes': perRowEstimateBytes},
      };

  @override
  AssertionResult evaluate(Database db, String testId) {
    // Sum byte_size across every message the anti-entropy exchange put on
    // the wire. The current manifest path emits the first four; the legacy
    // Merkle-walk path emits the last three. Listing both lets the assertion
    // score archived walk-era runs as well as current ones. Each wire
    // message is logged exactly once (manifest control on the targeted
    // responder, data_update on its sender), so there is no double-counting.
    final rows = db.select(
      "SELECT event_type, payload FROM events "
      "WHERE test_id = ? AND event_type IN ("
      "  'manifest_request_received', "
      "  'manifest_page_sent', "
      "  'batch_row_request_received', "
      "  'data_update_sent', "
      "  'merkle_walk_request_sent', "
      "  'merkle_walk_response_received', "
      "  'row_request_sent'"
      ")",
      <Object?>[testId],
    );
    var actualBytes = 0;
    var counted = 0;
    final perType = <String, int>{};
    for (final r in rows) {
      final p = _decodePayload(r['payload']);
      final size = (p['byte_size'] as num?)?.toInt();
      if (size == null) continue;
      actualBytes += size;
      counted++;
      final t = r['event_type'] as String;
      perType[t] = (perType[t] ?? 0) + size;
    }

    // Derive row count from unique (table, row_id) pairs observed in
    // data_update_applied events — the "rows that exist in this test
    // universe".
    final rowCountRow = db.select(
      "SELECT COUNT(*) AS n FROM ("
      "  SELECT DISTINCT "
      "    json_extract(payload, '\$.table') AS t, "
      "    json_extract(payload, '\$.row_id') AS r "
      "  FROM events "
      "  WHERE test_id = ? AND event_type = 'data_update_applied' "
      "    AND json_extract(payload, '\$.table') IS NOT NULL "
      "    AND json_extract(payload, '\$.row_id') IS NOT NULL"
      ")",
      <Object?>[testId],
    );
    final rowCount = (rowCountRow.first['n'] as num).toInt();
    final baseline = rowCount * perRowEstimateBytes;

    final metrics = <String, Object?>{
      'actual_bytes': actualBytes,
      'baseline_bytes': baseline,
      'row_count': rowCount,
      'per_row_estimate_bytes': perRowEstimateBytes,
      'ratio_threshold': ratio,
      'counted_events': counted,
      'per_type_bytes': perType,
    };

    if (rowCount == 0) {
      // No row universe observed; vacuously pass when there was also no
      // Merkle traffic to evaluate. Otherwise fail loudly — a
      // meaningful baseline cannot be computed.
      if (actualBytes == 0) {
        return AssertionResult.pass(
          'no data_update_applied rows and no Merkle traffic — '
          'vacuous pass',
        );
      }
      return AssertionResult.fail(
        'no data_update_applied events to derive row universe '
        '(actual=${actualBytes}B); cannot compute baseline',
        metrics: metrics,
      );
    }

    final actualOverBaseline = actualBytes / baseline;
    metrics['actual_over_baseline'] = actualOverBaseline;

    if (actualBytes < baseline * ratio) {
      return AssertionResult.pass(
        'actual=${actualBytes}B baseline=${baseline}B '
        '(rows=$rowCount × ${perRowEstimateBytes}B) '
        'actual/baseline=${actualOverBaseline.toStringAsFixed(4)} '
        '< ratio=$ratio',
      );
    }
    return AssertionResult.fail(
      'actual=${actualBytes}B baseline=${baseline}B '
      '(rows=$rowCount × ${perRowEstimateBytes}B) '
      'actual/baseline=${actualOverBaseline.toStringAsFixed(4)} '
      '>= ratio=$ratio',
      metrics: metrics,
    );
  }
}
