/// Renders a per-test Markdown report from the events SQLite database.
///
/// The director writes one events DB per `test_id`; once the run is
/// done, the evaluation needs a human-readable artefact summarising
/// what happened. [ReportRenderer] runs a fixed set of summary queries
/// against that DB and renders them as Markdown — every query is
/// documented inline so downstream tools can reuse it directly.
///
/// Sections:
///   1. Run header — test_id, scenario, anchor wall time, duration.
///   2. Assertions roster — one line per assertion (pass/fail + diagnostic).
///   3. Key metrics — convergence, total events, end-to-end latency
///      P50/P99, mesh fan-out efficiency, full-resend trigger count.
///   4. Timeline — test_step transitions in wall-time order.
///
/// Metrics that have no source rows (e.g. mesh_forward never fired)
/// degrade gracefully to "n/a" or "0" — the renderer never throws on
/// missing-but-optional data.
library;

import 'dart:convert';

import 'package:sqlite3/sqlite3.dart';

class ReportRenderer {
  /// Render the full Markdown report for [testId]. The caller owns
  /// [db] (open / close); the renderer only reads.
  Future<String> render(Database db, String testId) async {
    final buf = StringBuffer();
    buf.writeln(_header(db, testId));
    buf.writeln();
    buf.writeln(_assertions(db, testId));
    buf.writeln();
    buf.writeln(_keyMetrics(db, testId));
    buf.writeln();
    buf.writeln(_timeline(db, testId));
    return buf.toString();
  }

  // ---------------------------------------------------------------------------
  // Section 1 — Run header.
  // ---------------------------------------------------------------------------
  //
  // Anchor wall time and duration come from the test_started /
  // test_ended bracket. Scenario name is read from the test_started
  // payload's `scenario` key when present.
  //
  // SQL:
  //   SELECT event_type, wall_time_ms, payload
  //     FROM events
  //    WHERE test_id = ? AND event_type IN ('test_started', 'test_ended')
  //    ORDER BY wall_time_ms ASC;
  String _header(Database db, String testId) {
    final rows = db.select(
      "SELECT event_type, wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type IN ('test_started', 'test_ended') "
      "ORDER BY wall_time_ms ASC",
      [testId],
    );
    int? anchor;
    int? ended;
    String scenario = 'unknown';
    for (final r in rows) {
      final type = r['event_type'] as String;
      final wall = r['wall_time_ms'] as int;
      if (type == 'test_started') {
        anchor = wall;
        final raw = r['payload'] as String;
        try {
          final p = jsonDecode(raw) as Map<String, Object?>;
          if (p['scenario'] is String) scenario = p['scenario'] as String;
        } catch (_) {
          // Ignore — leave scenario as 'unknown'.
        }
      } else if (type == 'test_ended') {
        ended = wall;
      }
    }
    final durationMs =
        (anchor != null && ended != null) ? (ended - anchor) : null;

    final out = StringBuffer();
    out.writeln('# Test Report — $testId');
    out.writeln();
    out.writeln('| Field | Value |');
    out.writeln('|-------|-------|');
    out.writeln('| test_id | $testId |');
    out.writeln('| Scenario | $scenario |');
    out.writeln('| Anchor wall time (ms) | ${anchor ?? 'n/a'} |');
    out.writeln('| Duration (ms) | ${durationMs ?? 'n/a'} |');
    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // Section 2 — Assertion roster.
  // ---------------------------------------------------------------------------
  //
  // Phase 4's `AssertionRunner` writes each result back as an
  // `event_type='assertion'` row whose payload JSON has `{name, pass,
  // diagnostic, metrics}`.
  //
  // SQL:
  //   SELECT wall_time_ms, payload
  //     FROM events
  //    WHERE test_id = ? AND event_type = 'assertion'
  //    ORDER BY wall_time_ms ASC, id ASC;
  String _assertions(Database db, String testId) {
    final rows = db.select(
      "SELECT wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'assertion' "
      "ORDER BY wall_time_ms ASC, id ASC",
      [testId],
    );
    final out = StringBuffer();
    out.writeln('## Assertions');
    out.writeln();
    if (rows.isEmpty) {
      out.writeln('_No assertions recorded._');
      return out.toString();
    }
    out.writeln('| Result | Name | Diagnostic |');
    out.writeln('|--------|------|------------|');
    for (final r in rows) {
      Map<String, Object?> p;
      try {
        p = jsonDecode(r['payload'] as String) as Map<String, Object?>;
      } catch (_) {
        continue;
      }
      final name = p['name'] ?? 'unknown';
      final pass = p['pass'] == true;
      final diag = p['diagnostic'] ?? '';
      out.writeln('| ${pass ? 'PASS' : 'FAIL'} | $name | $diag |');
    }
    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // Section 3 — Key metrics.
  // ---------------------------------------------------------------------------
  String _keyMetrics(Database db, String testId) {
    final out = StringBuffer();
    out.writeln('## Key Metrics');
    out.writeln();
    out.writeln('| Metric | Value |');
    out.writeln('|--------|-------|');

    // Total events (all types except `assertion`, which is synthetic).
    //
    // SQL:
    //   SELECT COUNT(*) FROM events
    //     WHERE test_id = ? AND event_type != 'assertion';
    final totalRow = db.select(
      "SELECT COUNT(*) AS c FROM events "
      "WHERE test_id = ? AND event_type != 'assertion'",
      [testId],
    );
    final total = totalRow.single['c'] as int;
    out.writeln('| Total events | $total |');

    // Convergence time — the wall-time delta between the first
    // `local_write` and the last `data_update_applied`. A rough
    // proxy: when has every site stopped seeing new updates? The
    // downstream analysis can refine this; we surface the raw spread.
    //
    // SQL:
    //   SELECT MIN(wall_time_ms) AS first_write
    //     FROM events
    //    WHERE test_id = ? AND event_type = 'local_write';
    //   SELECT MAX(wall_time_ms) AS last_apply
    //     FROM events
    //    WHERE test_id = ? AND event_type = 'data_update_applied';
    final firstWrite = db.select(
      "SELECT MIN(wall_time_ms) AS w FROM events "
      "WHERE test_id = ? AND event_type = 'local_write'",
      [testId],
    ).single['w'];
    final lastApply = db.select(
      "SELECT MAX(wall_time_ms) AS w FROM events "
      "WHERE test_id = ? AND event_type = 'data_update_applied'",
      [testId],
    ).single['w'];
    final convergence = (firstWrite is int && lastApply is int)
        ? (lastApply - firstWrite).toString()
        : 'n/a';
    out.writeln('| Convergence time (ms) | $convergence |');

    // End-to-end latency P50 / P99: for every `data_update_sent` whose
    // payload.update_id matches a later `data_update_received`, the
    // delta is one observation. P50 / P99 use nearest-rank.
    //
    // SQL:
    //   SELECT s.wall_time_ms AS sent_ms,
    //          r.wall_time_ms AS recv_ms
    //     FROM events s
    //     JOIN events r
    //       ON r.test_id = s.test_id
    //      AND r.event_type = 'data_update_received'
    //      AND json_extract(r.payload, '$.update_id') =
    //          json_extract(s.payload, '$.update_id')
    //      AND r.wall_time_ms >= s.wall_time_ms
    //    WHERE s.test_id = ?
    //      AND s.event_type = 'data_update_sent';
    //
    // We use `json_extract` (sqlite3 has built-in JSON1) for clarity.
    final latencyRows = db.select(
      "SELECT (r.wall_time_ms - s.wall_time_ms) AS delta "
      "FROM events s JOIN events r "
      "  ON r.test_id = s.test_id "
      " AND r.event_type = 'data_update_received' "
      " AND json_extract(r.payload, '\$.update_id') = "
      "     json_extract(s.payload, '\$.update_id') "
      " AND r.wall_time_ms >= s.wall_time_ms "
      "WHERE s.test_id = ? AND s.event_type = 'data_update_sent'",
      [testId],
    );
    final latencies = latencyRows
        .map((r) => r['delta'] as int)
        .toList(growable: false)
      ..sort();
    final p50 = _percentile(latencies, 0.50);
    final p99 = _percentile(latencies, 0.99);
    out.writeln('| End-to-end latency P50 (ms) | ${p50 ?? 'n/a'} |');
    out.writeln('| End-to-end latency P99 (ms) | ${p99 ?? 'n/a'} |');

    // Mesh fan-out efficiency — ratio of mesh_forward events to
    // distinct updates. A perfectly tuned mesh forwards each update
    // ~once per peer-hop. We surface the raw average for now.
    //
    // SQL:
    //   SELECT COUNT(*) AS forwards FROM events
    //     WHERE test_id = ? AND event_type = 'mesh_forward';
    //   SELECT COUNT(DISTINCT json_extract(payload, '$.update_id')) AS uniq
    //     FROM events
    //    WHERE test_id = ? AND event_type IN
    //      ('data_update_sent', 'data_update_applied');
    final fwd = db.select(
      "SELECT COUNT(*) AS c FROM events "
      "WHERE test_id = ? AND event_type = 'mesh_forward'",
      [testId],
    ).single['c'] as int;
    final uniq = db.select(
      "SELECT COUNT(DISTINCT json_extract(payload, '\$.update_id')) AS c "
      "FROM events "
      "WHERE test_id = ? AND event_type IN "
      "('data_update_sent', 'data_update_applied')",
      [testId],
    ).single['c'] as int;
    final fanout =
        (fwd == 0 || uniq == 0) ? 'n/a' : (fwd / uniq).toStringAsFixed(2);
    out.writeln('| Mesh fan-out efficiency | $fanout |');

    // Full-resend trigger count — number of `full_resend_started`
    // events. Full resend is a back-stop convergence mechanism, so the
    // ideal count is zero.
    //
    // SQL:
    //   SELECT COUNT(*) FROM events
    //     WHERE test_id = ? AND event_type = 'full_resend_started';
    final resendRow = db.select(
      "SELECT COUNT(*) AS c FROM events "
      "WHERE test_id = ? AND event_type = 'full_resend_started'",
      [testId],
    );
    out.writeln('| Full-resend triggers | ${resendRow.single['c']} |');

    return out.toString();
  }

  // ---------------------------------------------------------------------------
  // Section 4 — Timeline of `test_step` transitions.
  // ---------------------------------------------------------------------------
  //
  // SQL:
  //   SELECT wall_time_ms, payload FROM events
  //     WHERE test_id = ? AND event_type = 'test_step'
  //    ORDER BY wall_time_ms ASC, id ASC;
  String _timeline(Database db, String testId) {
    final rows = db.select(
      "SELECT wall_time_ms, payload FROM events "
      "WHERE test_id = ? AND event_type = 'test_step' "
      "ORDER BY wall_time_ms ASC, id ASC",
      [testId],
    );
    final out = StringBuffer();
    out.writeln('## Timeline');
    out.writeln();
    if (rows.isEmpty) {
      out.writeln('_No test_step transitions recorded._');
      return out.toString();
    }
    out.writeln('| Wall time (ms) | Step |');
    out.writeln('|----------------|------|');
    for (final r in rows) {
      String step = '?';
      try {
        final p = jsonDecode(r['payload'] as String) as Map<String, Object?>;
        if (p['step'] is String) step = p['step'] as String;
      } catch (_) {
        // ignore malformed payload
      }
      out.writeln('| ${r['wall_time_ms']} | $step |');
    }
    return out.toString();
  }

  /// Nearest-rank percentile on a pre-sorted ascending [values] list.
  /// Returns null if [values] is empty so the caller can render "n/a".
  static int? _percentile(List<int> values, double p) {
    if (values.isEmpty) return null;
    final rank = (p * values.length).ceil().clamp(1, values.length);
    return values[rank - 1];
  }
}
