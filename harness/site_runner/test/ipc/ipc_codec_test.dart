// harness/site_runner/test/ipc/ipc_codec_test.dart
import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ipc/ipc_codec.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';

void main() {
  group('encodeIpcMessage', () {
    test('produces JSON with trailing newline', () {
      const m = HelloCmd(deviceId: 'sim-A-1', deviceName: 'A1', site: 'A');
      final s = encodeIpcMessage(m);
      expect(s.endsWith('\n'), isTrue);
      final decoded =
          jsonDecode(s.substring(0, s.length - 1)) as Map<String, Object?>;
      expect(decoded['type'], 'hello');
    });
  });

  group('decodeIpcStream', () {
    test('parses single complete line', () async {
      final source = Stream.value('${jsonEncode({"type": "ready"})}\n');
      final out = await decodeIpcStream(source).toList();
      expect(out, hasLength(1));
      expect(out.single, isA<ReadyResp>());
    });

    test('parses multiple lines in one chunk', () async {
      final encoded =
          '${encodeIpcMessage(const ReadyResp())}'
          '${encodeIpcMessage(const ShutdownCmd())}';
      final out = await decodeIpcStream(Stream.value(encoded)).toList();
      expect(out, hasLength(2));
      expect(out[0], isA<ReadyResp>());
      expect(out[1], isA<ShutdownCmd>());
    });

    test('reassembles a split line across chunks', () async {
      final full = encodeIpcMessage(const ReadyResp());
      final mid = full.length ~/ 2;
      final source = Stream.fromIterable([full.substring(0, mid), full.substring(mid)]);
      final out = await decodeIpcStream(source).toList();
      expect(out, hasLength(1));
      expect(out.single, isA<ReadyResp>());
    });

    test('ignores blank lines', () async {
      final source = Stream.value('\n\n${encodeIpcMessage(const ReadyResp())}\n\n');
      final out = await decodeIpcStream(source).toList();
      expect(out, hasLength(1));
    });

    test('skips a malformed line and continues with the next', () async {
      final source = Stream.value(
        'not json\n${encodeIpcMessage(const ReadyResp())}',
      );
      final out = await decodeIpcStream(source).toList();
      expect(out, hasLength(1));
      expect(out.single, isA<ReadyResp>());
    });

    test('skips an unknown-type message and continues', () async {
      final source = Stream.value(
        '${jsonEncode({"type": "no_such"})}\n'
        '${encodeIpcMessage(const ReadyResp())}',
      );
      final out = await decodeIpcStream(source).toList();
      expect(out, hasLength(1));
      expect(out.single, isA<ReadyResp>());
    });
  });
}
