import 'dart:convert';

import 'package:crypto/crypto.dart';

/// One row's contribution to a per-table digest.
///
/// Only the fields that participate in convergence under LWW are
/// captured: row id, lamport timestamp, and the tombstone bit. All
/// other content fields are deliberately excluded — see
/// `docs/sync-design-evolution.md` §3.2 for the full rationale, but
/// the short version is that under LWW two phones are guaranteed to
/// agree on the *content* of a row once they agree on its
/// `(lamport, isDeleted)` tuple, so a content-bearing digest would
/// trigger spurious mismatches during the propagation window of any
/// in-flight write while adding no detection power once converged.
class DigestRow {
  final String id;
  final int lamport;
  final bool isDeleted;

  const DigestRow({
    required this.id,
    required this.lamport,
    required this.isDeleted,
  });
}

/// Compute the deterministic SHA-256 digest of a set of rows.
///
/// The serialised form per row is `<id>:<lamport>:<0|1>\n`. Rows are
/// sorted ascending by id so that two phones holding the same logical
/// state — irrespective of insertion order or query plan — produce
/// the same digest.
///
/// Returns the lowercase hex representation of the hash, or the
/// well-defined SHA-256 of the empty string when [rows] is empty.
/// Two empty datasets therefore produce identical digests, as
/// required.
String computeRowDigest(Iterable<DigestRow> rows) {
  final sorted = rows.toList()..sort((a, b) => a.id.compareTo(b.id));
  final buffer = StringBuffer();
  for (final r in sorted) {
    buffer.write(r.id);
    buffer.write(':');
    buffer.write(r.lamport);
    buffer.write(':');
    buffer.write(r.isDeleted ? '1' : '0');
    buffer.write('\n');
  }
  return sha256.convert(utf8.encode(buffer.toString())).toString();
}

// ---------------------------------------------------------------------------
// Conflict-resilience hash helpers.
//
// These live alongside [computeRowDigest] rather than replacing it: the
// per-table digest above is the cheap "are we converged?" probe that the
// existing sync engine still uses; the helpers below are the per-row
// Merkle primitives the conflict-detection layer needs.
// They never share inputs — the digest only consumes (id, lamport,
// isDeleted), whereas these hash whichever user-data fields the caller
// chooses to include.
// ---------------------------------------------------------------------------

/// Truncate a full hex SHA-256 string (64 chars) to its leading 128
/// bits (32 hex chars). Every hash crossing a wire or stored in a
/// `_hash` column uses this width.
String _trunc128(String fullHex) => fullHex.substring(0, 32);

/// Content hash of a row's user-data fields. The caller passes a map
/// of `column_name -> stringified value`; the function sorts by key,
/// joins `key=value` pairs with `\x1f` (ASCII unit separator), and
/// SHA-256s the result. Truncated to 128 bits, hex-encoded (32 chars).
///
/// Sync-metadata fields (`lamport_timestamp`, `origin_device_id`,
/// `last_modified_*`, `is_deleted`, `parent_*`, `row_leaf_hash`,
/// `conflict_pending`) are excluded by the caller, not by this
/// function — the function operates on whatever map it gets. The DAO
/// layer determines the field set per table.
///
/// A null value is serialised as the empty string; callers that need
/// to distinguish "null" from "empty" must encode it into the value
/// before calling.
String contentHash(Map<String, String?> fields) {
  final keys = fields.keys.toList()..sort();
  final buf = StringBuffer();
  for (var i = 0; i < keys.length; i++) {
    if (i > 0) buf.writeCharCode(0x1f);
    buf.write(keys[i]);
    buf.write('=');
    buf.write(fields[keys[i]] ?? '');
  }
  return _trunc128(sha256.convert(utf8.encode(buf.toString())).toString());
}

/// Merkle leaf hash for a row:
/// `SHA-256(row_id || ':' || lamport || ':' || is_deleted || ':' ||
/// content_hash)`, truncated to 128 bits, hex-encoded.
///
/// `isDeleted` is rendered as `1` or `0` so the wire form is
/// stable across language runtimes.
String leafHash({
  required String rowId,
  required int lamport,
  required bool isDeleted,
  required String contentHash,
}) {
  final s = '$rowId:$lamport:${isDeleted ? 1 : 0}:$contentHash';
  return _trunc128(sha256.convert(utf8.encode(s)).toString());
}

/// Merge-commit sentinel hash. Given the row-hashes (content hashes,
/// not leaf hashes) of the local row plus every branch in
/// the local conflict queue, returns the sentinel that a resolution
/// write must carry as its `parent_row_hash`.
///
/// The input list is sorted lexicographically before concatenation so
/// the function is commutative: two devices that hold the same branch
/// set in any insertion order will compute the same sentinel and
/// therefore agree that a given resolution write descends from the
/// same logical merge point.
String sentinelHash(List<String> branchRowHashes) {
  final sorted = [...branchRowHashes]..sort();
  return _trunc128(sha256.convert(utf8.encode(sorted.join())).toString());
}
