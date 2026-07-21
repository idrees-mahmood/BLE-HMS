// Native unit tests for the portable peer-channel frame codec
// (src/peer/PeerFrame.h). Unlike the mirror-class tests in this suite,
// these include the REAL production header — PeerFrame.h is Arduino-free
// by design, so it compiles natively and we test the actual code path.
//
// Aggregation: this file exposes runPeerFrameTests(); the single UNITY
// entry point lives in test_test_mode.cpp's main().

#include <unity.h>
#include <cstdint>
#include "../../src/peer/PeerFrame.h"

void test_peerframe_encode_decode_roundtrip() {
    peer::FrameHeader in{peer::FRAME_TYPE_DATA, 0x2b8a, 0x1234, 3, 4, 491};
    uint8_t buf[peer::FRAME_HEADER_LEN];
    TEST_ASSERT_EQUAL_UINT(peer::FRAME_HEADER_LEN, peer::encodeHeader(buf, in));
    peer::FrameHeader out{};
    TEST_ASSERT_TRUE(peer::decodeHeader(buf, sizeof(buf), out));
    TEST_ASSERT_EQUAL_UINT8(in.type, out.type);
    TEST_ASSERT_EQUAL_UINT16(in.targetNode, out.targetNode);
    TEST_ASSERT_EQUAL_UINT16(in.seq, out.seq);
    TEST_ASSERT_EQUAL_UINT8(in.chunkIdx, out.chunkIdx);
    TEST_ASSERT_EQUAL_UINT8(in.chunkCount, out.chunkCount);
    TEST_ASSERT_EQUAL_UINT16(in.payloadLen, out.payloadLen);
}

void test_peerframe_decode_rejects_short_buffer() {
    peer::FrameHeader out{};
    uint8_t buf[3] = {1, 2, 3};
    TEST_ASSERT_FALSE(peer::decodeHeader(buf, sizeof(buf), out));
}

void test_peerframe_wire_byte_order_is_big_endian() {
    peer::FrameHeader in{peer::FRAME_TYPE_DATA, 0x2b8a, 0x00ff, 0, 1, 0x0140};
    uint8_t buf[peer::FRAME_HEADER_LEN];
    peer::encodeHeader(buf, in);
    TEST_ASSERT_EQUAL_UINT8(0x01, buf[0]);  // type (DATA)
    TEST_ASSERT_EQUAL_UINT8(0x2b, buf[1]);  // targetNode hi
    TEST_ASSERT_EQUAL_UINT8(0x8a, buf[2]);  // targetNode lo
    TEST_ASSERT_EQUAL_UINT8(0x00, buf[3]);  // seq hi
    TEST_ASSERT_EQUAL_UINT8(0xff, buf[4]);  // seq lo
    TEST_ASSERT_EQUAL_UINT8(0x01, buf[7]);  // payloadLen hi (0x0140 = 320)
    TEST_ASSERT_EQUAL_UINT8(0x40, buf[8]);  // payloadLen lo
}

void runPeerFrameTests() {
    RUN_TEST(test_peerframe_encode_decode_roundtrip);
    RUN_TEST(test_peerframe_decode_rejects_short_buffer);
    RUN_TEST(test_peerframe_wire_byte_order_is_big_endian);
}
