// harness/site_runner/lib/src/ipc/ipc_codec.dart
//
// Newline-framed JSON encoder/decoder for the supervisor↔worker
// stdin/stdout protocol. Two helpers:
//
//   - `encodeIpcMessage(msg)` → "<json>\n" string. Caller writes
//     this verbatim to a sink. NEVER omit the newline; the peer's
//     decoder uses it as the frame boundary.
//
//   - `decodeIpcStream(source)` → Stream<IpcMessage>. Accepts a
//     Stream<String> (already utf8-decoded). Reassembles partial
//     lines across chunks, skips blank lines and malformed/unknown
//     frames so a single corrupt write doesn't kill the connection.

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import 'ipc_messages.dart';

/// Encode a single message as a newline-terminated JSON line.
String encodeIpcMessage(IpcMessage msg) => '${jsonEncode(msg.toJson())}\n';

/// Decode a Stream<String> of arbitrary chunks into a Stream of
/// well-formed [IpcMessage]s. Lines that fail to parse are dropped
/// with a stderr warning rather than aborting the stream — a
/// misbehaving peer should not be able to terminate the IPC.
Stream<IpcMessage> decodeIpcStream(Stream<String> source) async* {
  var buffer = '';
  await for (final chunk in source) {
    buffer += chunk;
    while (true) {
      final nl = buffer.indexOf('\n');
      if (nl < 0) break;
      final line = buffer.substring(0, nl);
      buffer = buffer.substring(nl + 1);
      if (line.isEmpty) continue;
      try {
        final decoded = jsonDecode(line);
        if (decoded is! Map<String, Object?>) {
          stderr.writeln('[ipc] dropping non-object line: $line');
          continue;
        }
        yield IpcMessage.fromJson(decoded);
      } on FormatException catch (e) {
        stderr.writeln('[ipc] malformed line dropped: $e (line=$line)');
      } on ArgumentError catch (e) {
        // Unknown `type` discriminator — keep going.
        stderr.writeln('[ipc] $e (line=$line)');
      }
    }
  }
}
