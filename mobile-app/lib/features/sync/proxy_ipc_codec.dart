// mobile-app/lib/features/sync/proxy_ipc_codec.dart
//
// Newline-framed JSON over TCP loopback for the BLE-proxy IPC.
// Identical pattern to harness/site_runner/lib/src/ipc/ipc_codec.dart;
// kept separate so the mobile-app package has no harness dependency.

library;

import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart' show debugPrint;

import 'proxy_ipc_messages.dart';

String encodeProxyIpc(ProxyIpcMessage msg) =>
    '${jsonEncode(msg.toJson())}\n';

Stream<ProxyIpcMessage> decodeProxyIpcStream(Stream<String> source) async* {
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
          debugPrint('[proxy-ipc] non-object dropped: $line');
          continue;
        }
        yield ProxyIpcMessage.fromJson(decoded);
      } on FormatException catch (e) {
        debugPrint('[proxy-ipc] malformed: $e (line=$line)');
      } on ArgumentError catch (e) {
        debugPrint('[proxy-ipc] $e (line=$line)');
      } on TypeError catch (e) {
        // Wrong-typed JSON field (e.g. phone_uid is int not string).
        // TypeError is an Error not Exception so the prior arms miss it;
        // catch explicitly so a single bad frame doesn't abort the stream.
        debugPrint('[proxy-ipc] type-cast failed: $e (line=$line)');
      }
    }
  }
}
