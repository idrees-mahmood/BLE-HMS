import 'dart:convert';

/// Default byte ceiling for one outbound `data_update`'s payload accounting.
///
/// The ESP32 relay reassembles each phone→phone JSON message into a
/// per-connection buffer before forwarding it, and that buffer is capped at
/// `MSG_BUFFER_MAX_BYTES` (4096 B) — anything larger is silently discarded
/// (verified on hardware 2026-06-03: a ~4.5 KB 9-record `data_update` was
/// dropped mid-relay, so the records never reached the peer even though
/// `batch_row_done` reported them sent). 3000 leaves comfortable headroom
/// under 4096 once the real envelope is added, and keeps each message to a
/// handful of 500 B BLE chunks so a weak link has fewer chunks to lose.
const int kDefaultRowBatchMaxBytes = 3000;

/// Bytes reserved for the `data_update` envelope (messageId, type, device id,
/// lamport, timestamp, dataType, operation, staff name, JSON punctuation)
/// before the `records` array is counted. Deliberately generous (~2× the real
/// envelope) so the encoded message lands safely below [kDefaultRowBatchMaxBytes].
const int kDataUpdateEnvelopeBytes = 600;

/// Split [rows] into batches whose encoded size stays under [maxBytes], so a
/// `data_update` carrying any one batch never overruns the relay's reassembly
/// buffer.
///
/// Row-count batching (`syncBatchSize`) is byte-blind: a handful of large rows
/// can exceed the relay cap and be dropped. This bounds by size instead.
/// Rows are kept in order and none is dropped. A single row that alone exceeds
/// the budget still ships in a batch of its own — a row cannot be split — and
/// it forces any in-progress batch to flush first so it is never merged onto a
/// partial batch.
List<List<Map<String, dynamic>>> byteBoundedBatches(
  List<Map<String, dynamic>> rows, {
  int maxBytes = kDefaultRowBatchMaxBytes,
  int overheadBytes = kDataUpdateEnvelopeBytes,
}) {
  final batches = <List<Map<String, dynamic>>>[];
  var current = <Map<String, dynamic>>[];
  var size = overheadBytes;

  for (final row in rows) {
    final rowBytes = jsonEncode(row).length + 1; // +1 for the inter-row comma
    if (current.isNotEmpty && size + rowBytes > maxBytes) {
      batches.add(current);
      current = <Map<String, dynamic>>[];
      size = overheadBytes;
    }
    current.add(row);
    size += rowBytes;
  }
  if (current.isNotEmpty) batches.add(current);
  return batches;
}
