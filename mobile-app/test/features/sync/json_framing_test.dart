import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/json_framing.dart';

void main() {
  group('findFirstJsonObject', () {
    test('returns null for empty input', () {
      expect(findFirstJsonObject(<int>[]), isNull);
    });

    test('returns null when no closing brace yet', () {
      final bytes = utf8.encode('{"a":1');
      expect(findFirstJsonObject(bytes), isNull);
    });

    test('returns null when only opening junk and no brace', () {
      final bytes = utf8.encode('garbage with no brace');
      expect(findFirstJsonObject(bytes), isNull);
    });

    test('finds a basic balanced object at offset 0', () {
      final bytes = utf8.encode('{"a":1}');
      final r = findFirstJsonObject(bytes)!;
      expect(r.start, 0);
      expect(r.end, bytes.length);
      expect(utf8.decode(bytes.sublist(r.start, r.end)), '{"a":1}');
    });

    test('handles nested objects', () {
      final bytes = utf8.encode('{"x":{"y":2}}');
      final r = findFirstJsonObject(bytes)!;
      expect(r.start, 0);
      expect(r.end, bytes.length);
    });

    test('ignores braces inside string literals', () {
      final bytes = utf8.encode('{"note":"contains { and }"}');
      final r = findFirstJsonObject(bytes)!;
      expect(r.start, 0);
      expect(r.end, bytes.length);
    });

    test('honours backslash escapes inside strings', () {
      final bytes = utf8.encode(r'{"q":"a\"b","c":1}');
      final r = findFirstJsonObject(bytes)!;
      expect(r.start, 0);
      expect(r.end, bytes.length);
    });

    test('returns only the first object when more follow', () {
      final bytes = utf8.encode('{"a":1}{"b":2}');
      final r = findFirstJsonObject(bytes)!;
      expect(r.start, 0);
      expect(utf8.decode(bytes.sublist(r.start, r.end)), '{"a":1}');
      // Bytes after `r.end` are the start of the next object — caller
      // is expected to remove [0, r.end) and recurse.
      expect(utf8.decode(bytes.sublist(r.end)), '{"b":2}');
    });

    /// Regression: misaligned buffer recovery.
    ///
    /// When the 16 KB overflow safety-net trimmed an in-flight message,
    /// the next BLE notification arrived with the *tail* of that
    /// message at the front of the now-empty buffer. The previous
    /// brace-counting parser saw the stray `}`, decremented depth to
    /// -1, and never returned a result thereafter — every valid
    /// `{...}` that followed ended with depth at -1, not 0. The buffer
    /// then grew until the next overflow, at which point the same
    /// condition reasserted. Net effect: messageReceived events stopped
    /// firing entirely, watermarks froze, and inbound data_updates were
    /// never applied. This test pins that recovery behaviour.
    test('skips stray }} prefix and recovers on next valid object', () {
      final bytes = utf8.encode('}}garbage{"a":1}');
      final r = findFirstJsonObject(bytes)!;
      expect(r.start, '}}garbage'.length);
      expect(utf8.decode(bytes.sublist(r.start, r.end)), '{"a":1}');
    });

    test('skips stray quote in pre-brace garbage', () {
      final bytes = utf8.encode('"orphan{"a":1}');
      final r = findFirstJsonObject(bytes)!;
      // The `"orphan` is treated as garbage, so the first real `{` is
      // at offset 7. Note: this is not valid JSON in toto — we are
      // explicitly *finding the next plausible top-level object* in a
      // possibly-garbled stream, and leaving validity to the JSON
      // decoder downstream.
      expect(bytes[r.start], 0x7B);
      expect(utf8.decode(bytes.sublist(r.start, r.end)), '{"a":1}');
    });

    test('chunked-arrival scenario: first call partial, second call complete',
        () {
      final part1 = utf8.encode('{"firstName":"Idr');
      final part2 = utf8.encode('ees","x":1}');
      expect(findFirstJsonObject(part1), isNull);
      final whole = [...part1, ...part2];
      final r = findFirstJsonObject(whole)!;
      expect(r.start, 0);
      expect(r.end, whole.length);
    });
  });
}
