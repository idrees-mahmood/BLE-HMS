// mobile-app/test/features/sync/proxy_ipc_codec_test.dart
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/proxy_ipc_codec.dart';
import 'package:hms_offline/features/sync/proxy_ipc_messages.dart';

void main() {
  group('encodeProxyIpc', () {
    test('appends newline', () {
      const m = HelloC2P(phoneUid: 'p1');
      final s = encodeProxyIpc(m);
      expect(s.endsWith('\n'), isTrue);
      final decoded = jsonDecode(s.substring(0, s.length - 1))
          as Map<String, Object?>;
      expect(decoded['type'], 'hello');
    });
  });

  group('decodeProxyIpcStream', () {
    test('parses single line', () async {
      final src = Stream.value('${jsonEncode({"type": "hello_ack"})}\n');
      final out = await decodeProxyIpcStream(src).toList();
      expect(out, hasLength(1));
      expect(out.single, isA<HelloAckP2C>());
    });

    test('multiple lines in one chunk', () async {
      final s =
          '${encodeProxyIpc(const HelloC2P(phoneUid: 'p1'))}${encodeProxyIpc(const ShutdownC2P())}';
      final out = await decodeProxyIpcStream(Stream.value(s)).toList();
      expect(out, hasLength(2));
      expect(out[0], isA<HelloC2P>());
      expect(out[1], isA<ShutdownC2P>());
    });

    test('split across chunks', () async {
      final full = encodeProxyIpc(const HelloAckP2C());
      final mid = full.length ~/ 2;
      final src = Stream.fromIterable(
          [full.substring(0, mid), full.substring(mid)]);
      final out = await decodeProxyIpcStream(src).toList();
      expect(out, hasLength(1));
    });

    test('skips blank lines', () async {
      final src = Stream.value(
          '\n\n${encodeProxyIpc(const ShutdownC2P())}\n\n');
      final out = await decodeProxyIpcStream(src).toList();
      expect(out, hasLength(1));
    });

    test('drops malformed line and continues', () async {
      final src = Stream.value(
          'not json\n${encodeProxyIpc(const ShutdownC2P())}\n');
      final out = await decodeProxyIpcStream(src).toList();
      expect(out, hasLength(1));
    });

    test('drops unknown-type and continues', () async {
      final src = Stream.value(
          '${jsonEncode({"type": "no_such"})}\n${encodeProxyIpc(const ShutdownC2P())}\n');
      final out = await decodeProxyIpcStream(src).toList();
      expect(out, hasLength(1));
    });

    test('drops wrong-type JSON field and continues', () async {
      // phone_uid as int instead of string → as-cast throws TypeError.
      final bad = '{"type":"hello","phone_uid":42}\n';
      final good = encodeProxyIpc(const ShutdownC2P());
      final src = Stream.value('$bad$good');
      final out = await decodeProxyIpcStream(src).toList();
      expect(out, hasLength(1));
      expect(out.single, isA<ShutdownC2P>());
    });
  });
}
