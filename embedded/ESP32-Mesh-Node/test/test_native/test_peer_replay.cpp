// Native unit tests for the per-peer delivery-tracking invariants that
// underpin the 2-ESP32 multi-hop reconnect-replay patch.
//
// Patch B (sync-design-evolution.md §10) extends the Bug-E
// per-peer delivery tracking from "phones only" to "phones AND peer
// ESP32 nodes". The production semantics live in MessageQueue.h, but
// that header drags Arduino's String and millis() — we test the
// behaviour via a mirror class in std::string + a fake clock so it
// compiles in the native env. If the mirror falls out of sync with
// the real MessageQueue, the merkle-dispatch test pattern (same
// approach) will catch it the same way.

#include <unity.h>
#include <string>
#include <vector>
#include <deque>
#include <algorithm>

namespace {

// Mirror of QueuedMessage from src/MessageQueue.h with std::string +
// uint32_t clock instead of Arduino String + millis(). The deliveredTo
// vector is intentionally id-agnostic — phone device IDs and peer
// ESP32 device IDs share the same set. That is the invariant Patch B
// relies on: a peer device id in deliveredTo blocks replay just like
// a phone device id does.
struct QueuedMessageMirror {
    std::string              messageId;
    std::string              json;
    uint32_t                 queuedAtMs;
    std::vector<std::string> deliveredTo;

    bool isDeliveredTo(const std::string& deviceId) const {
        return std::find(deliveredTo.begin(), deliveredTo.end(), deviceId) !=
               deliveredTo.end();
    }
};

class MessageQueueMirror {
public:
    void enqueue(const std::string& messageId,
                 const std::string& json,
                 const std::vector<std::string>& liveRecipients,
                 uint32_t nowMs) {
        _queue.push_back({messageId, json, nowMs, liveRecipients});
    }

    // PURE READ (2026-06-01) — no longer marks on fetch; mirrors the real
    // MessageQueue. Delivery is recorded by markDelivered (below).
    std::vector<QueuedMessageMirror> getUndeliveredFor(const std::string& deviceId) {
        std::vector<QueuedMessageMirror> out;
        for (auto& qm : _queue) {
            if (!qm.isDeliveredTo(deviceId)) out.push_back(qm);
        }
        return out;
    }

    // ACK-gated mark (2026-06-01): records delivery explicitly, independent
    // of getUndeliveredFor. Mirrors MessageQueue::markDelivered — the peer
    // reliable transport calls this only when a per-hop ACK confirms receipt.
    void markDelivered(const std::string& messageId, const std::string& deviceId) {
        for (auto& qm : _queue) {
            if (qm.messageId == messageId && !qm.isDeliveredTo(deviceId)) {
                qm.deliveredTo.push_back(deviceId);
                return;
            }
        }
    }

    size_t size() const { return _queue.size(); }

private:
    std::deque<QueuedMessageMirror> _queue;
};

}  // namespace

// ── Phone-id semantics (regression guards inherited from Bug E) ───────────────

void test_undelivered_returns_all_for_unknown_peer() {
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {/* no live recipients */}, 1000);
    q.enqueue("M2", "{}", {}, 1010);

    auto got = q.getUndeliveredFor("phone-A");
    TEST_ASSERT_EQUAL_INT(2, got.size());
    TEST_ASSERT_EQUAL_STRING("M1", got[0].messageId.c_str());
    TEST_ASSERT_EQUAL_STRING("M2", got[1].messageId.c_str());
}

void test_second_call_for_same_id_returns_nothing() {
    // Pure-read model: the query is idempotent; it is markDelivered (the
    // phone flush marks after sending) that stops the next replay.
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {}, 1000);

    auto first  = q.getUndeliveredFor("phone-A");
    q.markDelivered("M1", "phone-A");
    auto second = q.getUndeliveredFor("phone-A");
    TEST_ASSERT_EQUAL_INT(1, first.size());
    TEST_ASSERT_EQUAL_INT(0, second.size());
}

void test_pre_marked_recipient_does_not_replay() {
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {"phone-A"}, 1000);

    auto got = q.getUndeliveredFor("phone-A");
    TEST_ASSERT_EQUAL_INT(0, got.size());
}

// ── Patch B: peer-id semantics (the new behaviour) ────────────────────────────

void test_peer_id_in_deliveredTo_blocks_replay() {
    // If hop-forward marked a peer ESP32 as a live recipient at enqueue
    // time, that peer's later addPeerSendFn / reconnect MUST NOT cause
    // a re-replay — the message already went out via the original hop.
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {"esp32-node-ab"}, 1000);

    auto got = q.getUndeliveredFor("esp32-node-ab");
    TEST_ASSERT_EQUAL_INT(0, got.size());
}

void test_peer_id_replay_then_no_replay() {
    // A peer that was offline at enqueue → reconnects → gets the
    // message once → reconnects again later → does NOT get it again.
    // This is the loop-prevention invariant for the peer-replay path.
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {}, 1000);  // peer wasn't around at enqueue

    auto first  = q.getUndeliveredFor("esp32-node-ab");
    q.markDelivered("M1", "esp32-node-ab");   // per-hop ACK confirms receipt
    auto second = q.getUndeliveredFor("esp32-node-ab");
    TEST_ASSERT_EQUAL_INT(1, first.size());
    TEST_ASSERT_EQUAL_INT(0, second.size());
}

void test_mixed_phone_and_peer_ids_are_independent() {
    // Phones and peer ESP32s share the same deliveredTo set but are
    // independent identities — marking one doesn't affect the other.
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {"phone-A"}, 1000);

    auto peerGot = q.getUndeliveredFor("esp32-node-ab");
    TEST_ASSERT_EQUAL_INT(1, peerGot.size());

    auto phoneGot = q.getUndeliveredFor("phone-A");
    TEST_ASSERT_EQUAL_INT(0, phoneGot.size());

    // After the peer ACKs (markDelivered), the peer too is now marked.
    q.markDelivered("M1", "esp32-node-ab");
    auto peerAgain = q.getUndeliveredFor("esp32-node-ab");
    TEST_ASSERT_EQUAL_INT(0, peerAgain.size());
}

void test_peer_loop_is_bounded_by_deliveredTo() {
    // The R1→R2→R1 loop scenario:
    //   1. R1 receives M from a phone.
    //   2. R1 hop-forwards to R2, marking R2 in liveRecipients at enqueue.
    //   3. R2 receives M, queues with its own liveRecipients including
    //      the sender R1 marked as delivered.
    //   4. R2 hop-forwards back to R1 (loop attempt).
    //   5. R1 must not re-enqueue or re-forward M.
    //
    // The DeduplicationCache handles (5) at the messageId layer, but
    // the queue-side guard is that R1's queue entry for M has R2 in
    // deliveredTo, so even if dedup were bypassed, R1 wouldn't replay
    // to R2 again.
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {"phone-A", "esp32-node-r2"}, 1000);

    auto r2Got = q.getUndeliveredFor("esp32-node-r2");
    TEST_ASSERT_EQUAL_INT(0, r2Got.size());  // R2 already marked
}

// ── ACK-gated markDelivered (2026-06-01 reliable peer transport) ──────────────

void test_mark_delivered_blocks_future_query() {
    // The ACK-gated path: a message is queued, the peer ARQ confirms it via
    // markDelivered, and it no longer appears as undelivered to that peer.
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {}, 1000);
    q.markDelivered("M1", "esp32-node-ab");
    TEST_ASSERT_EQUAL_INT(0, q.getUndeliveredFor("esp32-node-ab").size());
}

void test_mark_delivered_is_per_peer() {
    // Marking delivery to one peer must not block replay to another — each
    // hop is acknowledged independently.
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {}, 1000);
    q.markDelivered("M1", "esp32-node-ab");
    TEST_ASSERT_EQUAL_INT(1, q.getUndeliveredFor("esp32-node-cd").size());
}

void test_mark_delivered_unknown_id_is_noop() {
    MessageQueueMirror q;
    q.enqueue("M1", "{}", {}, 1000);
    q.markDelivered("does-not-exist", "esp32-node-ab");
    TEST_ASSERT_EQUAL_INT(1, q.getUndeliveredFor("esp32-node-ab").size());
}

void runPeerReplayTests() {
    RUN_TEST(test_undelivered_returns_all_for_unknown_peer);
    RUN_TEST(test_second_call_for_same_id_returns_nothing);
    RUN_TEST(test_pre_marked_recipient_does_not_replay);
    RUN_TEST(test_peer_id_in_deliveredTo_blocks_replay);
    RUN_TEST(test_peer_id_replay_then_no_replay);
    RUN_TEST(test_mixed_phone_and_peer_ids_are_independent);
    RUN_TEST(test_peer_loop_is_bounded_by_deliveredTo);
    RUN_TEST(test_mark_delivered_blocks_future_query);
    RUN_TEST(test_mark_delivered_is_per_peer);
    RUN_TEST(test_mark_delivered_unknown_id_is_noop);
}
