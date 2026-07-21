import 'dart:typed_data';

/// Phone↔ESP length-prefixed framing codec.
///
/// Frame = 8-byte big-endian header + payload:
///   [0..1] MAGIC 0xF15C  [2] VER 0x01  [3] FLAGS 0x00
///   [4..5] LEN uint16     [6..7] CRC16 (CCITT-FALSE over payload)  [8..] payload
///
/// Byte-for-byte twin of `embedded/ESP32-Mesh-Node/src/FrameCodec.h`. The
/// canonical CRC vectors (`{}`→0x6696, `{"t":1}`→0x5594, `123456789`→0x29B1)
/// pin Dart↔C++ parity.
const int kFrameMagic0 = 0xF1;
const int kFrameMagic1 = 0x5C;
const int kFrameVersion = 0x01;
const int kFrameHeaderLen = 8;
const int kFrameMaxPayload = 8192;

/// CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflect, no xorout).
///
/// Masks `& 0xFFFF` after each step and `& 0xFF` on input bytes (Dart `<<`
/// promotes to a 64-bit int), matching the `uint8_t`/16-bit-masked C++ twin.
int crc16Ccitt(List<int> data) {
  var crc = 0xFFFF;
  for (final raw in data) {
    crc ^= (raw & 0xFF) << 8;
    for (var i = 0; i < 8; i++) {
      crc = (crc & 0x8000) != 0
          ? ((crc << 1) ^ 0x1021) & 0xFFFF
          : (crc << 1) & 0xFFFF;
    }
  }
  return crc;
}

/// Wrap [payload] in a frame. Throws [ArgumentError] if it exceeds
/// [kFrameMaxPayload].
///
/// Precondition: [payload] is UTF-8 JSON. The reassembler's phantom-length
/// guard relies on `0xF15C` never occurring in a payload (`0xF1` is a 4-byte
/// UTF-8 lead byte; `0x5C` is not a continuation byte), so a non-UTF-8 binary
/// payload containing `0xF1 0x5C` could be mis-resynced inside an incomplete
/// frame. All callers send JSON.
Uint8List encodeFrame(List<int> payload) {
  final n = payload.length;
  if (n > kFrameMaxPayload) {
    throw ArgumentError('payload $n > kFrameMaxPayload ($kFrameMaxPayload)');
  }
  final crc = crc16Ccitt(payload);
  final out = Uint8List(kFrameHeaderLen + n);
  out[0] = kFrameMagic0;
  out[1] = kFrameMagic1;
  out[2] = kFrameVersion;
  out[3] = 0x00; // FLAGS reserved
  out[4] = (n >> 8) & 0xFF;
  out[5] = n & 0xFF;
  out[6] = (crc >> 8) & 0xFF;
  out[7] = crc & 0xFF;
  out.setRange(kFrameHeaderLen, kFrameHeaderLen + n, payload);
  return out;
}

int _indexOfMagic(List<int> b, int from) {
  for (var i = from; i + 1 < b.length; i++) {
    if (b[i] == kFrameMagic0 && b[i + 1] == kFrameMagic1) return i;
  }
  return -1;
}

/// Stateful, per-connection frame reassembler. [feed] appends a chunk and
/// returns the 0..n complete payloads it now yields.
///
/// Resyncs after a lost/duplicated/corrupt chunk: on a bad magic, version,
/// flags, length, or CRC it scans forward to the next magic. The
/// **phantom-length guard** — scanning from offset 8 while a frame is
/// incomplete — keeps a truncated frame (a dropped chunk left a `len` the
/// following bytes can't satisfy) from head-of-line-blocking the next frame.
/// This relies on the invariant that `0xF15C` cannot occur in valid UTF-8
/// JSON (`0xF1` is a 4-byte lead byte; `0x5C` is not a continuation byte), so
/// a magic inside the expected payload region means a new frame started early.
/// The framing contract is implemented below.
class FrameReassembler {
  final List<int> _buf = [];

  List<Uint8List> feed(List<int> chunk) {
    _buf.addAll(chunk);
    final out = <Uint8List>[];
    while (true) {
      if (_buf.length < kFrameHeaderLen) break;
      if (_buf[0] != kFrameMagic0 || _buf[1] != kFrameMagic1) {
        final i = _indexOfMagic(_buf, 1);
        if (i < 0) {
          final last = _buf.last; // keep a possibly-straddling magic0 byte
          _buf
            ..clear()
            ..add(last);
          break;
        }
        _buf.removeRange(0, i);
        continue;
      }
      // A confirmed magic with a bad header → resync past it. Skipping 2 (not
      // 1) is safe: index 1 is the magic's second byte (0x5C), never magic0
      // (0xF1), so no frame can begin there.
      if (_buf[2] != kFrameVersion) {
        _buf.removeRange(0, 2);
        continue;
      }
      if (_buf[3] != 0x00) {
        _buf.removeRange(0, 2); // reserved FLAGS set → resync
        continue;
      }
      final len = (_buf[4] << 8) | _buf[5];
      final crc = (_buf[6] << 8) | _buf[7];
      if (len > kFrameMaxPayload) {
        _buf.removeRange(0, 2); // bogus length → resync
        continue;
      }
      if (_buf.length < kFrameHeaderLen + len) {
        final j = _indexOfMagic(_buf, kFrameHeaderLen); // phantom-length guard
        if (j >= 0) {
          _buf.removeRange(0, j); // truncated frame → resync to next frame
          continue;
        }
        break; // genuinely still arriving
      }
      final payload = Uint8List.fromList(
          _buf.sublist(kFrameHeaderLen, kFrameHeaderLen + len));
      if (crc16Ccitt(payload) != crc) {
        _buf.removeRange(0, 2); // corrupt → resync
        continue;
      }
      out.add(payload);
      _buf.removeRange(0, kFrameHeaderLen + len);
    }
    return out;
  }

  void reset() => _buf.clear();
}
