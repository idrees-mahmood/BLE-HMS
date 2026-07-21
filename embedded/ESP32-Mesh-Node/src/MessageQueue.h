#pragma once

#include <algorithm>
#include <deque>
#include <vector>
#include <Arduino.h>
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "config.h"
#include "EventEmit.h"

// Bug E (hardware retest 2026-05-19): pre-fix, the queue dumped every
// entry on every sync_request — including messages the requesting
// phone had received live moments earlier. Now each entry tracks the
// device ids it has already been delivered to (live OR via a prior
// sync_request flush). `getUndeliveredFor(deviceId)` returns only
// the unseen entries and atomically marks them delivered.
//
// `deliveredTo` is a vector + linear scan rather than std::set because
// at our scale (≤50 queue slots × ≤5 phones) the per-message membership
// set is tiny; std::set's per-node red-black-tree heap allocations are
// pure overhead on ESP32.
struct QueuedMessage {
    String                messageId;
    String                json;
    unsigned long         queuedAtMs;
    std::vector<String>   deliveredTo;

    bool isDeliveredTo(const String& deviceId) const {
        return std::find(deliveredTo.begin(), deliveredTo.end(), deviceId) !=
               deliveredTo.end();
    }
};

class MessageQueue {
public:
    // Create the mutex. Call once from setup() before BLE/scan starts, so the
    // queue is locked before the host task, loop task, and the per-peer TX
    // tasks (the new concurrent writer via markDelivered) can race the deque.
    void begin() { if (!_mutex) _mutex = xSemaphoreCreateMutex(); }

    // Enqueue a message. `liveRecipients` is the list of device ids
    // already given a live copy at fan-out time so a later
    // sync_request from any of them does NOT replay this message.
    void enqueue(const String& messageId,
                 const String& json,
                 const std::vector<String>& liveRecipients = {}) {
        _Lock _l(_mutex);
        _purgeExpired();
        if (_queue.size() >= MSG_QUEUE_MAX_SIZE) {
            Serial.println("[!Queue] full — dropping oldest");
            _queue.pop_front();
        }
        QueuedMessage qm{messageId, json, millis(), liveRecipients};
        _queue.push_back(qm);
        Serial.printf("[Queue] +%s (size=%d, pre-delivered=%d)\n",
                      messageId.c_str(),
                      (int)_queue.size(),
                      (int)liveRecipients.size());
    }

    // Return every queued message NOT yet delivered to `deviceId`. PURE READ
    // (2026-06-01): no longer marks-on-fetch. Delivery is recorded explicitly
    // by the caller — markDelivered() after a phone flush, or the peer ARQ on
    // per-hop ACK. This makes give-up / mid-transfer disconnect safe: an
    // un-ACKed message stays undelivered and is re-attempted on reconnect.
    // Messages are NOT physically removed — they expire after MSG_QUEUE_TTL_MS
    // — so a late-joining phone still gets historical context.
    std::vector<QueuedMessage> getUndeliveredFor(const String& deviceId) {
        _Lock _l(_mutex);
        _purgeExpired();
        std::vector<QueuedMessage> out;
        for (auto& qm : _queue) {
            if (!qm.isDeliveredTo(deviceId)) out.push_back(qm);
        }
        return out;
    }

    // Record that `deviceId` has acknowledged `messageId`. This is the
    // ACK-gated delivery mark used by the peer reliable-transport layer: the
    // peer ARQ calls it only when the per-hop ACK confirms receipt, so a
    // give-up / mid-transfer disconnect leaves the message undelivered and it
    // is re-attempted on reconnect. No-op if already marked or id unknown.
    void markDelivered(const String& messageId, const String& deviceId) {
        _Lock _l(_mutex);
        for (auto& qm : _queue) {
            if (qm.messageId == messageId && !qm.isDeliveredTo(deviceId)) {
                qm.deliveredTo.push_back(deviceId);
                return;
            }
        }
    }

    size_t size() { _Lock _l(_mutex); return _queue.size(); }

private:
    // RAII lock. A FreeRTOS mutex (not a portMUX spinlock) because the guarded
    // sections do heap work (String/deque allocation) — a spinlock would hold
    // interrupts off too long. Null-safe so the queue still works pre-begin().
    struct _Lock {
        SemaphoreHandle_t m;
        explicit _Lock(SemaphoreHandle_t s) : m(s) { if (m) xSemaphoreTake(m, portMAX_DELAY); }
        ~_Lock() { if (m) xSemaphoreGive(m); }
    };

    std::deque<QueuedMessage> _queue;
    SemaphoreHandle_t         _mutex = nullptr;

    // Caller MUST hold _mutex (called only from locked public methods).
    void _purgeExpired() {
        unsigned long now = millis();
        while (!_queue.empty() &&
               (now - _queue.front().queuedAtMs) > MSG_QUEUE_TTL_MS) {
            Serial.printf("[Queue] Expired %s\n", _queue.front().messageId.c_str());
            emitTestEvent("queue_op",
                          String("op=expire message_id=") +
                          _queue.front().messageId);
            _queue.pop_front();
        }
    }
};
