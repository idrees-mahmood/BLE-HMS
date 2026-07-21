#pragma once
#include <cstdint>
#include <cstddef>

// Portable (Arduino-free) peer-channel frame codec. Header-only so the native
// unit tests include it directly — no mirror class. Big-endian on the wire via
// explicit byte writes ⇒ identical encoding on the ESP32 and the host test
// runner regardless of platform endianness.
namespace peer {

static constexpr uint8_t FRAME_TYPE_DATA  = 0x01;
static constexpr uint8_t FRAME_TYPE_ACK   = 0x02;
static constexpr size_t  FRAME_HEADER_LEN = 9;  // +2 bytes payloadLen vs the
                                                // original 7 (truncation guard)

struct FrameHeader {
    uint8_t  type;        // FRAME_TYPE_DATA | FRAME_TYPE_ACK
    uint16_t targetNode;  // low 2 bytes of recipient node id (e.g. 0x2b8a)
    uint16_t seq;         // per directed-pair transport sequence
    uint8_t  chunkIdx;    // 0-based
    uint8_t  chunkCount;  // total chunks (>=1 for DATA, 0 for ACK)
    uint16_t payloadLen;  // this chunk's payload byte count. Lets the receiver
                          // REJECT a truncated notify (e.g. a low-MTU race that
                          // clips a frame to 20 B) instead of dispatching a
                          // partial JSON, so the ARQ retransmits once the MTU is
                          // established (2026-06-04). 0 for ACK frames.
};

inline size_t encodeHeader(uint8_t* out, const FrameHeader& h) {
    out[0] = h.type;
    out[1] = static_cast<uint8_t>(h.targetNode >> 8);
    out[2] = static_cast<uint8_t>(h.targetNode & 0xFF);
    out[3] = static_cast<uint8_t>(h.seq >> 8);
    out[4] = static_cast<uint8_t>(h.seq & 0xFF);
    out[5] = h.chunkIdx;
    out[6] = h.chunkCount;
    out[7] = static_cast<uint8_t>(h.payloadLen >> 8);
    out[8] = static_cast<uint8_t>(h.payloadLen & 0xFF);
    return FRAME_HEADER_LEN;
}

inline bool decodeHeader(const uint8_t* in, size_t len, FrameHeader& out) {
    if (len < FRAME_HEADER_LEN) return false;
    out.type       = in[0];
    out.targetNode = static_cast<uint16_t>((in[1] << 8) | in[2]);
    out.seq        = static_cast<uint16_t>((in[3] << 8) | in[4]);
    out.chunkIdx   = in[5];
    out.chunkCount = in[6];
    out.payloadLen = static_cast<uint16_t>((in[7] << 8) | in[8]);
    return true;
}

} // namespace peer
