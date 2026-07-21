// Native unit tests for the portable stop-and-wait ARQ state machine
// (src/peer/PeerArq.h). Driven by a mock IFrameSink + injected clock — no
// FreeRTOS, no BLE. Exposes runPeerArqTests(); entry in test_test_mode.cpp.

#include <unity.h>
#include <string>
#include <vector>
#include "../../src/peer/PeerArq.h"
#include "../../src/peer/PeerFrame.h"
#include "../../src/config.h"

namespace {

// Records each emitted frame's decoded header + payload length.
struct RecordingSink : peer::IFrameSink {
    struct Emit { peer::FrameHeader h; size_t payloadLen; };
    std::vector<Emit> emits;
    void emitFrame(const uint8_t* data, size_t len) override {
        peer::FrameHeader h{};
        peer::decodeHeader(data, len, h);
        emits.push_back({h, len - peer::FRAME_HEADER_LEN});
    }
    void clear() { emits.clear(); }
};

// chunkPayload=2 so "ABCD" → 2 chunks; timeout 1000ms, 2 retries.
peer::Arq makeArq(RecordingSink& s) {
    return peer::Arq(s, /*target*/0x2b8a, /*self*/0xdfea,
                     /*ackTimeoutMs*/1000, /*maxRetries*/2, /*chunkPayload*/2);
}

} // namespace

void test_arq_enqueue_then_tick_emits_chunks_and_awaits_ack() {
    RecordingSink s; peer::Arq a = makeArq(s);
    a.enqueue("m1", "ABCD");
    a.onTick(0);
    TEST_ASSERT_EQUAL_UINT(2, s.emits.size());
    TEST_ASSERT_EQUAL_UINT8(0, s.emits[0].h.chunkIdx);
    TEST_ASSERT_EQUAL_UINT8(2, s.emits[0].h.chunkCount);
    TEST_ASSERT_TRUE(a.busy());
}

void test_arq_ack_completes_and_reports_delivered() {
    RecordingSink s; peer::Arq a = makeArq(s);
    a.enqueue("m1", "ABCD");
    a.onTick(0);
    peer::ArqEvent e = a.onAck(a.currentSeq());
    TEST_ASSERT_EQUAL(peer::ArqEvent::Delivered, e.kind);
    TEST_ASSERT_EQUAL_STRING("m1", e.messageId.c_str());
    TEST_ASSERT_FALSE(a.busy());
}

void test_arq_timeout_retransmits_same_seq() {
    RecordingSink s; peer::Arq a = makeArq(s);
    a.enqueue("m1", "ABCD");
    a.onTick(0);
    uint16_t seq = a.currentSeq();
    s.clear();
    a.onTick(1000);                          // deadline reached → retransmit
    TEST_ASSERT_EQUAL_UINT(2, s.emits.size());
    TEST_ASSERT_EQUAL_UINT16(seq, s.emits[0].h.seq);
    TEST_ASSERT_TRUE(a.busy());
}

void test_arq_giveup_after_max_retries() {
    RecordingSink s; peer::Arq a = makeArq(s);
    a.enqueue("m1", "ABCD");
    a.onTick(0);
    a.onTick(1000);                          // retry 1
    a.onTick(2000);                          // retry 2
    peer::ArqEvent e = a.onTick(3000);       // exhausted → GaveUp
    TEST_ASSERT_EQUAL(peer::ArqEvent::GaveUp, e.kind);
    TEST_ASSERT_EQUAL_STRING("m1", e.messageId.c_str());
    TEST_ASSERT_FALSE(a.busy());
}

void test_arq_stale_ack_for_wrong_seq_ignored() {
    RecordingSink s; peer::Arq a = makeArq(s);
    a.enqueue("m1", "ABCD");
    a.onTick(0);
    peer::ArqEvent e = a.onAck(a.currentSeq() + 99);
    TEST_ASSERT_EQUAL(peer::ArqEvent::None, e.kind);
    TEST_ASSERT_TRUE(a.busy());
}

void test_arq_sets_payload_len_per_chunk() {
    // Each frame must carry its chunk's payload length so the receiver can
    // detect a truncated notify (the 2-ESP IncompleteInput fix).
    RecordingSink s; peer::Arq a = makeArq(s);   // chunkPayload=2
    a.enqueue("m1", "ABCDE");                      // 5 bytes → chunks 2,2,1
    a.onTick(0);
    TEST_ASSERT_EQUAL_UINT(3, s.emits.size());
    TEST_ASSERT_EQUAL_UINT16(2, s.emits[0].h.payloadLen);
    TEST_ASSERT_EQUAL_UINT16(2, s.emits[1].h.payloadLen);
    TEST_ASSERT_EQUAL_UINT16(1, s.emits[2].h.payloadLen);  // short last chunk
}

void test_arq_drops_message_exceeding_chunkcount() {
    // chunkCount is uint8 — a message needing >255 chunks must be dropped, not
    // sent with a wrapped count (which would corrupt reassembly).
    RecordingSink s; peer::Arq a = makeArq(s);          // chunkPayload=2
    a.enqueue("big", std::string(512, 'x'));            // 256 chunks > 255
    a.onTick(0);
    TEST_ASSERT_EQUAL_UINT(0, s.emits.size());
}

void runPeerArqTests() {
    RUN_TEST(test_arq_enqueue_then_tick_emits_chunks_and_awaits_ack);
    RUN_TEST(test_arq_ack_completes_and_reports_delivered);
    RUN_TEST(test_arq_timeout_retransmits_same_seq);
    RUN_TEST(test_arq_giveup_after_max_retries);
    RUN_TEST(test_arq_stale_ack_for_wrong_seq_ignored);
    RUN_TEST(test_arq_sets_payload_len_per_chunk);
    RUN_TEST(test_arq_drops_message_exceeding_chunkcount);
}
