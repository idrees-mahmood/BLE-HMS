import 'dart:convert';

import '../event.dart';

/// Encode [event] as a single newline-terminated JSON line.
///
/// Suitable for streaming over a JSONL transport (one event per line).
String encodeJsonLine(Event event) {
  return '${jsonEncode(event.toJson())}\n';
}

/// Parse a single JSONL line into an [Event].
///
/// Tolerates a trailing newline. Throws [FormatException] if the line is
/// not valid JSON or does not contain the required fields.
Event decodeJsonLine(String line) {
  final trimmed = line.trimRight();
  Object? decoded;
  try {
    decoded = jsonDecode(trimmed);
  } on FormatException catch (e) {
    throw FormatException('JSONL line is not valid JSON: ${e.message}');
  }
  if (decoded is! Map<String, Object?>) {
    throw const FormatException('JSONL line did not decode to a JSON object');
  }
  try {
    return Event.fromJson(decoded);
  } catch (e) {
    throw FormatException('JSONL line missing required fields: $e');
  }
}
