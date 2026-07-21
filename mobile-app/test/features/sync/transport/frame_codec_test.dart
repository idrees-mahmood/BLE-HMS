import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/transport/frame_codec.dart';

List<int> frame(String s) => encodeFrame(s.codeUnits);
List<String> decodeAll(FrameReassembler r, List<int> bytes) =>
    r.feed(bytes).map((p) => String.fromCharCodes(p)).toList();

void main() {
  group('crc16Ccitt (CCITT-FALSE)', () {
    test('canonical check value for "123456789"', () {
      expect(crc16Ccitt('123456789'.codeUnits), 0x29B1);
    });
    test('vectors', () {
      expect(crc16Ccitt('{}'.codeUnits), 0x6696);
      expect(crc16Ccitt('{"t":1}'.codeUnits), 0x5594);
    });
    test('empty input', () {
      expect(crc16Ccitt(const []), 0xFFFF);
    });
  });

  group('encodeFrame', () {
    test('header bytes are exact for {}', () {
      final f = encodeFrame('{}'.codeUnits);
      expect(f.sublist(0, 8), [0xF1, 0x5C, 0x01, 0x00, 0x00, 0x02, 0x66, 0x96]);
      expect(String.fromCharCodes(f.sublist(8)), '{}');
    });
    test('header bytes are exact for {"t":1}', () {
      final f = encodeFrame('{"t":1}'.codeUnits);
      expect(f.sublist(0, 8), [0xF1, 0x5C, 0x01, 0x00, 0x00, 0x07, 0x55, 0x94]);
    });
    test('rejects oversized payload', () {
      expect(() => encodeFrame(List.filled(kFrameMaxPayload + 1, 0x20)),
          throwsArgumentError);
    });
    test('accepts a maximal payload', () {
      final f = encodeFrame(List.filled(kFrameMaxPayload, 0x20));
      expect(f.length, kFrameHeaderLen + kFrameMaxPayload);
    });
  });

  group('FrameReassembler', () {
    test('one frame roundtrips', () {
      expect(decodeAll(FrameReassembler(), frame('{"a":1}')), ['{"a":1}']);
    });

    test('frame split across chunks', () {
      final r = FrameReassembler();
      final f = frame('{"hello":"world"}');
      expect(decodeAll(r, f.sublist(0, 5)), isEmpty);
      expect(decodeAll(r, f.sublist(5, 9)), isEmpty);
      expect(decodeAll(r, f.sublist(9)), ['{"hello":"world"}']);
    });

    test('two frames in one feed emit both in order', () {
      expect(
          decodeAll(FrameReassembler(), [...frame('{"a":1}'), ...frame('{"b":2}')]),
          ['{"a":1}', '{"b":2}']);
    });

    test('garbage prefix is skipped', () {
      expect(
          decodeAll(FrameReassembler(), [0x01, 0x02, 0x7B, ...frame('{"a":1}')]),
          ['{"a":1}']);
    });

    test('corrupt CRC is rejected; following frame still emits', () {
      final bad = [...frame('{"a":1}')]..[7] ^= 0xFF; // flip a CRC byte
      expect(decodeAll(FrameReassembler(), [...bad, ...frame('{"b":2}')]),
          ['{"b":2}']);
    });

    test('HEAD-OF-LINE: a truncated frame does NOT block the next frame', () {
      // Frame A declares a large len but loses its tail; small frame B follows.
      final a = frame('{"big":"${'x' * 400}"}'); // ~418-byte frame
      final truncatedA = a.sublist(0, a.length - 100); // drop the last 100 bytes
      final r = FrameReassembler();
      expect(decodeAll(r, truncatedA), isEmpty); // A incomplete
      expect(decodeAll(r, frame('{"b":2}')), ['{"b":2}'],
          reason: 'phantom length must not head-of-line block B');
    });

    test('nonzero FLAGS is rejected/resynced', () {
      final f = [...frame('{"a":1}')]..[3] = 0x01; // set a reserved flag bit
      expect(decodeAll(FrameReassembler(), [...f, ...frame('{"b":2}')]),
          ['{"b":2}']);
    });

    test('maximal payload accepted', () {
      final big = '"${'y' * (kFrameMaxPayload - 2)}"'; // exactly kFrameMaxPayload bytes
      expect(decodeAll(FrameReassembler(), frame(big)), [big]);
    });

    test('reset clears the partial buffer', () {
      final r = FrameReassembler();
      r.feed(frame('{"a":1}').sublist(0, 4));
      r.reset();
      expect(decodeAll(r, frame('{"b":2}')), ['{"b":2}']);
    });

    // ── Reassembler hardening ──

    test('zero-length payload round-trips', () {
      expect(decodeAll(FrameReassembler(), frame('')), ['']);
    });

    test('oversize len in header is rejected; following frame emits', () {
      // Forged 8-byte header: len = 0xFFFF (> kFrameMaxPayload), no payload.
      final forged = [
        kFrameMagic0, kFrameMagic1, kFrameVersion, 0x00, //
        0xFF, 0xFF, 0x00, 0x00,
      ];
      expect(decodeAll(FrameReassembler(), [...forged, ...frame('{"b":2}')]),
          ['{"b":2}']);
    });

    test('magic straddling a chunk boundary (keep-last-byte path)', () {
      final r = FrameReassembler();
      // 8 garbage bytes ending in magic0, then magic1 + the rest of a frame.
      expect(decodeAll(r, [0, 0, 0, 0, 0, 0, 0, kFrameMagic0]), isEmpty);
      expect(decodeAll(r, [kFrameMagic1, ...frame('{"a":1}').sublist(2)]),
          ['{"a":1}']);
    });

    test('single-byte feed with a truncated frame mid-stream', () {
      // Stress the resync loop: truncated A, then two valid frames, one byte
      // at a time — no infinite loop, both valid frames emit.
      final a = frame('{"x":"${'9' * 50}"}');
      final truncatedA = a.sublist(0, a.length - 20);
      final stream = [...truncatedA, ...frame('{"a":1}'), ...frame('{"b":2}')];
      final r = FrameReassembler();
      final out = <String>[];
      for (final byte in stream) {
        out.addAll(r.feed([byte]).map((p) => String.fromCharCodes(p)));
      }
      expect(out, ['{"a":1}', '{"b":2}']);
    });
  });
}
