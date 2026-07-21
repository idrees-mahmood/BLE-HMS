// Native unit tests for the portable per-peer reassembler
// (src/peer/PeerReassembler.h). Real production header (Arduino-free).
// Exposes runPeerReassemblerTests(); entry point in test_test_mode.cpp.

#include <unity.h>
#include <string>
#include "../../src/peer/PeerReassembler.h"

using peer::FrameHeader;
using peer::RxResult;
using peer::Reassembler;

// payloadLen must match the bytes actually handed to accept() for a valid
// chunk — the reassembler now rejects a mismatch (truncation guard).
static FrameHeader rdata(uint16_t seq, uint8_t idx, uint8_t cnt, uint16_t plen) {
    return FrameHeader{peer::FRAME_TYPE_DATA, 0x1111, seq, idx, cnt, plen};
}

void test_reasm_two_chunks_assemble_in_order() {
    Reassembler r; std::string out;
    TEST_ASSERT_EQUAL(RxResult::Incomplete,
        r.accept(rdata(7, 0, 2, 2), (const uint8_t*)"AB", 2, out));
    TEST_ASSERT_EQUAL(RxResult::Complete,
        r.accept(rdata(7, 1, 2, 2), (const uint8_t*)"CD", 2, out));
    TEST_ASSERT_EQUAL_STRING("ABCD", out.c_str());
}

void test_reasm_missing_middle_chunk_stays_incomplete() {
    Reassembler r; std::string out;
    r.accept(rdata(9, 0, 3, 2), (const uint8_t*)"AA", 2, out);
    // idx 1 lost; idx 2 arrives out of order -> dropped, still incomplete
    TEST_ASSERT_EQUAL(RxResult::Incomplete,
        r.accept(rdata(9, 2, 3, 2), (const uint8_t*)"CC", 2, out));
}

void test_reasm_retransmit_resets_and_completes() {
    Reassembler r; std::string out;
    r.accept(rdata(9, 0, 3, 2), (const uint8_t*)"AA", 2, out);   // partial, idx1 lost
    // retransmit from idx 0, same seq -> reset, then full
    r.accept(rdata(9, 0, 3, 2), (const uint8_t*)"AA", 2, out);
    r.accept(rdata(9, 1, 3, 2), (const uint8_t*)"BB", 2, out);
    TEST_ASSERT_EQUAL(RxResult::Complete,
        r.accept(rdata(9, 2, 3, 2), (const uint8_t*)"CC", 2, out));
    TEST_ASSERT_EQUAL_STRING("AABBCC", out.c_str());
}

void test_reasm_duplicate_completed_seq_is_duplicate() {
    Reassembler r; std::string out;
    r.accept(rdata(5, 0, 1, 1), (const uint8_t*)"X", 1, out);    // completes seq 5
    TEST_ASSERT_EQUAL(RxResult::Duplicate,
        r.accept(rdata(5, 0, 1, 1), (const uint8_t*)"X", 1, out));
}

void test_reasm_ack_frame_is_ignored() {
    Reassembler r; std::string out;
    FrameHeader ack{peer::FRAME_TYPE_ACK, 0x1111, 5, 0, 0, 0};
    TEST_ASSERT_EQUAL(RxResult::Ignored, r.accept(ack, nullptr, 0, out));
}

void test_reasm_zero_chunkcount_is_ignored_not_dispatched() {
    // A DATA frame with chunkCount=0 (corrupt/malformed) must NOT be treated
    // as a complete 1-chunk message.
    Reassembler r; std::string out;
    FrameHeader bad{peer::FRAME_TYPE_DATA, 0x1111, 3, 0, 0, 0};
    TEST_ASSERT_EQUAL(RxResult::Ignored, r.accept(bad, (const uint8_t*)"X", 1, out));
}

void test_reasm_truncated_chunk_rejected() {
    // The 2-ESP IncompleteInput bug: a chunk framed for N payload bytes but
    // delivered short (a low-MTU notify clip) must be REJECTED, not dispatched
    // as complete. A clean retransmit then completes it.
    Reassembler r; std::string out;
    TEST_ASSERT_EQUAL(RxResult::Incomplete,
        r.accept(rdata(11, 0, 1, /*payloadLen*/8), (const uint8_t*)"abc", 3, out));
    TEST_ASSERT_EQUAL(RxResult::Complete,
        r.accept(rdata(11, 0, 1, 8), (const uint8_t*)"abcdefgh", 8, out));
    TEST_ASSERT_EQUAL_STRING("abcdefgh", out.c_str());
}

void runPeerReassemblerTests() {
    RUN_TEST(test_reasm_two_chunks_assemble_in_order);
    RUN_TEST(test_reasm_missing_middle_chunk_stays_incomplete);
    RUN_TEST(test_reasm_retransmit_resets_and_completes);
    RUN_TEST(test_reasm_duplicate_completed_seq_is_duplicate);
    RUN_TEST(test_reasm_ack_frame_is_ignored);
    RUN_TEST(test_reasm_zero_chunkcount_is_ignored_not_dispatched);
    RUN_TEST(test_reasm_truncated_chunk_rejected);
}
