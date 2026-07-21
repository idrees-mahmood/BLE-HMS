#pragma once

// Portable phone<->ESP frame codec. Arduino-free by design so the native
// test suite exercises the real production code (like PeerFrame.h).
//
// Frame = 8-byte big-endian header + payload:
//   [0..1] MAGIC 0xF15C  [2] VER 0x01  [3] FLAGS 0x00
//   [4..5] LEN uint16     [6..7] CRC16 (CCITT-FALSE over payload)  [8..] payload
//
// Byte-for-byte twin of mobile-app's frame_codec.dart. Canonical CRC vectors
// ({}->0x6696, {"t":1}->0x5594, "123456789"->0x29B1) pin Dart<->C++ parity.

#include <cstdint>
#include <cstddef>
#include <vector>
#include <functional>

namespace framecodec {

constexpr uint8_t  MAGIC0 = 0xF1;
constexpr uint8_t  MAGIC1 = 0x5C;
constexpr uint8_t  VERSION = 0x01;
constexpr size_t   HEADER_LEN = 8;
constexpr uint16_t MAX_PAYLOAD = 8192;

// CRC-16/CCITT-FALSE (poly 0x1021, init 0xFFFF, no reflect, no xorout).
// Operates on unsigned bytes with 16-bit masking — the twin of the Dart impl.
inline uint16_t crc16Ccitt(const uint8_t* data, size_t len) {
  uint16_t crc = 0xFFFF;
  for (size_t k = 0; k < len; ++k) {
    crc ^= (uint16_t)data[k] << 8;
    for (int i = 0; i < 8; ++i) {
      crc = (crc & 0x8000) ? (uint16_t)((crc << 1) ^ 0x1021)
                           : (uint16_t)(crc << 1);
    }
  }
  return crc;
}

// Writes HEADER_LEN + len bytes into out (caller guarantees capacity).
// Returns the total framed length.
//
// PRECONDITION: payload is UTF-8 JSON. The reassembler's phantom-length guard
// relies on 0xF15C never occurring in a payload (0xF1 is a 4-byte UTF-8 lead
// byte; the next byte must be a 0x80-0xBF continuation, and 0x5C is not). A
// non-UTF-8 binary payload containing 0xF1 0x5C could be mis-resynced inside an
// incomplete frame — all current callers send JSON.
inline size_t encode(const uint8_t* payload, uint16_t len, uint8_t* out) {
  uint16_t crc = crc16Ccitt(payload, len);
  out[0] = MAGIC0;
  out[1] = MAGIC1;
  out[2] = VERSION;
  out[3] = 0x00;  // FLAGS reserved
  out[4] = (uint8_t)(len >> 8);
  out[5] = (uint8_t)(len & 0xFF);
  out[6] = (uint8_t)(crc >> 8);
  out[7] = (uint8_t)(crc & 0xFF);
  for (uint16_t i = 0; i < len; ++i) out[HEADER_LEN + i] = payload[i];
  return HEADER_LEN + len;
}

// Per-connection receive-buffer cap — distinct from the payload cap. A maximal
// 8192-byte payload is 8200 bytes framed; the extra headroom lets a completing
// frame coexist with the start of the next before the safety-net drop.
constexpr size_t RX_BUFFER_MAX = MAX_PAYLOAD + 2 * HEADER_LEN;  // 8208

// Stateful frame reassembler — dependency-free twin of mobile-app's
// FrameReassembler. feed() invokes onMessage(payload, len) for each complete
// frame. Resyncs on bad magic/version/flags/length/CRC; the phantom-length
// guard (scan from offset 8 while incomplete) prevents a truncated frame from
// head-of-line-blocking the next.
class Reassembler {
 public:
  void feed(const uint8_t* data, size_t len,
            const std::function<void(const uint8_t*, size_t)>& onMessage) {
    _buf.insert(_buf.end(), data, data + len);

    size_t i = 0;  // parse cursor; consumed prefix erased once at the end
    while (true) {
      if (_buf.size() - i < HEADER_LEN) break;
      if (_buf[i] != MAGIC0 || _buf[i + 1] != MAGIC1) {
        size_t m = indexOfMagic(_buf, i + 1);
        if (m == NPOS) { i = _buf.size() - 1; break; }  // keep straddling magic0
        i = m;
        continue;
      }
      // A confirmed magic with a bad header → resync past it. Skipping 2 (not
      // 1) is safe: index 1 is the magic's 0x5C, never magic0 (0xF1).
      if (_buf[i + 2] != VERSION) { i += 2; continue; }
      if (_buf[i + 3] != 0x00) { i += 2; continue; }  // reserved FLAGS → resync
      uint16_t plen = ((uint16_t)_buf[i + 4] << 8) | _buf[i + 5];
      uint16_t crc = ((uint16_t)_buf[i + 6] << 8) | _buf[i + 7];
      if (plen > MAX_PAYLOAD) { i += 2; continue; }
      if (_buf.size() - i < HEADER_LEN + plen) {
        size_t j = indexOfMagic(_buf, i + HEADER_LEN);  // phantom-length guard
        if (j != NPOS) { i = j; continue; }
        break;  // genuinely still arriving
      }
      const uint8_t* payload = _buf.data() + i + HEADER_LEN;
      if (crc16Ccitt(payload, plen) != crc) { i += 2; continue; }
      onMessage(payload, plen);
      i += HEADER_LEN + plen;
    }
    if (i > 0) _buf.erase(_buf.begin(), _buf.begin() + i);

    // Safety net: a wedged partial that never completes and never resyncs is
    // dropped once it exceeds the cap. Legit frames (<=8200 B) are drained
    // above first, so this never discards a valid frame.
    if (_buf.size() > RX_BUFFER_MAX) _buf.clear();
  }

  void reset() { _buf.clear(); }
  size_t buffered() const { return _buf.size(); }

 private:
  static const size_t NPOS = (size_t)-1;
  std::vector<uint8_t> _buf;
  static size_t indexOfMagic(const std::vector<uint8_t>& b, size_t from) {
    for (size_t k = from; k + 1 < b.size(); ++k) {
      if (b[k] == MAGIC0 && b[k + 1] == MAGIC1) return k;
    }
    return NPOS;
  }
};

}  // namespace framecodec
