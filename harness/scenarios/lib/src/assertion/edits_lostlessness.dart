/// Phase D evaluation primitive: [EditsLostlessness].
///
/// Core correctness claim: zero edits silently lost.
///
/// For every `local_write` event on device A, at least one of the
/// following must be true on some *other* device B (B != A):
///   (a) B emitted a `data_update_applied` for the same `(table, row_id)`.
///       If both events carry a `content_hash`, those hashes must match —
///       otherwise the apply is treated as belonging to a different
///       edit and does not satisfy the local_write.
///   (b) B emitted a `conflict_raised` for the same `(table, row_id)`
///       naming A as the `remote_device_id` — i.e. A's edit became a
///       conflict branch on B and is queued for human resolution.
///
/// A `local_write` with neither is a silent loss: the regression that
/// last-writer-wins (LWW) produced in the predecessor design.
///
/// Payload conventions:
///   - `local_write`         : { table, row_id, content_hash? }
///   - `data_update_applied` : { table, row_id, content_hash? }
///   - `conflict_raised`     : { table, row_id, remote_device_id }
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

/// `EditsLostlessness` — every `local_write` lands somewhere.
///
/// Reports up to the first five
/// losing `(writer, table, row_id)` triples in its diagnostic and the
/// full list in [AssertionResult.metrics].
class EditsLostlessness extends Assertion {
  @override
  String get name => 'edits_lostlessness';

  @override
  Map<String, Object?> describe() =>
      {'primitive': 'EditsLostlessness', 'params': <String, Object?>{}};

  @override
  AssertionResult evaluate(Database db, String testId) {
    final writes = db.select(
      "SELECT device_id, payload FROM events "
      "WHERE test_id = ? AND event_type = 'local_write'",
      <Object?>[testId],
    );
    if (writes.isEmpty) {
      return const AssertionResult.pass('no local_write events');
    }
    final losses = <Map<String, Object?>>[];
    for (final w in writes) {
      final p = _decodePayload(w['payload']);
      final table = p['table'] as String?;
      final rowId = p['row_id'] as String?;
      if (table == null || rowId == null) {
        losses.add(<String, Object?>{
          'writer': w['device_id'],
          'table': table,
          'row_id': rowId,
          'reason': 'malformed local_write payload',
        });
        continue;
      }
      final contentHash = p['content_hash'] as String?;
      final writer = w['device_id'] as String;

      // (a) Look for a matching data_update_applied on another device.
      // We pull all candidates and filter on content_hash in Dart so that
      // applies without a content_hash still match (soft contract).
      final applies = db.select(
        "SELECT payload FROM events "
        "WHERE test_id = ? AND event_type = 'data_update_applied' "
        "AND device_id != ? "
        "AND json_extract(payload, '\$.table') = ? "
        "AND json_extract(payload, '\$.row_id') = ?",
        <Object?>[testId, writer, table, rowId],
      );
      var hasApply = false;
      for (final a in applies) {
        final ap = _decodePayload(a['payload']);
        final ah = ap['content_hash'] as String?;
        if (contentHash == null || ah == null || ah == contentHash) {
          hasApply = true;
          break;
        }
      }
      if (hasApply) continue;

      // (b) Look for a conflict_raised on another device naming writer
      // as the remote_device_id.
      final raised = db.select(
        "SELECT 1 FROM events "
        "WHERE test_id = ? AND event_type = 'conflict_raised' "
        "AND device_id != ? "
        "AND json_extract(payload, '\$.table') = ? "
        "AND json_extract(payload, '\$.row_id') = ? "
        "AND json_extract(payload, '\$.remote_device_id') = ? "
        "LIMIT 1",
        <Object?>[testId, writer, table, rowId, writer],
      );
      if (raised.isNotEmpty) continue;

      losses.add(<String, Object?>{
        'writer': writer,
        'table': table,
        'row_id': rowId,
        if (contentHash != null) 'content_hash': contentHash,
      });
    }
    if (losses.isEmpty) {
      return AssertionResult.pass(
        'all ${writes.length} local_write(s) accounted for',
      );
    }
    final preview = losses
        .take(5)
        .map((m) => '${m['table']}/${m['row_id']} from ${m['writer']}')
        .join(', ');
    return AssertionResult.fail(
      'silent edit loss on ${losses.length} write(s): $preview',
      metrics: <String, Object?>{
        'lost_writes': losses,
        'total_writes': writes.length,
      },
    );
  }
}
