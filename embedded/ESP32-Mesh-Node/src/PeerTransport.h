#pragma once
#include <Arduino.h>
#include <functional>
#include <string>
#include <atomic>
#include <vector>
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "freertos/queue.h"
#include "freertos/semphr.h"
#include "peer/PeerFrame.h"
#include "peer/PeerReassembler.h"
#include "peer/PeerArq.h"
#include "config.h"

// "esp32-node-XXXX" → uint16 0xXXXX (low 2 bytes of the node id). Used as the
// frame targetNode so a broadcast notify can be filtered to its intended peer
// in a >2-node mesh. Shared by the central (NodeDiscovery) and peripheral
// (main.cpp) wiring.
inline uint16_t peerNodeIdToUint16(const String& id) {
    int dash = id.lastIndexOf('-');
    if (dash < 0 || dash + 1 >= (int)id.length()) return 0;
    return (uint16_t) strtol(id.substring(dash + 1).c_str(), nullptr, 16);
}

// One reliable channel to one peer. Direction-agnostic: `rawEmit` performs the
// single non-blocking BLE send (central: peerChar->writeValue(...,false);
// peripheral: pPeerRelayChar->notify(...)). The FreeRTOS TX task is the ONLY
// place that may block/retry — never a BLE callback (R1).
//
// Threading: the TX task owns _arq; the BLE RX callback (host task) owns _rx.
// They never touch each other's state — they communicate only through the two
// FreeRTOS queues (cross-core safe). Both the TX task (emitFrame) and the host
// task (_emitAck) may call rawEmit concurrently; that is safe because both
// writeValue() and notify() submit the ATT PDU under NimBLE's ble_hs_lock (in
// ble_att_tx), so they serialise there with no torn frame — and the GATT
// write/notify callbacks run WITHOUT the host lock held, so _emitAck on the
// host task cannot deadlock on it. The receiver demuxes frames by
// type+targetNode, so an ACK interleaved between data chunks is harmless.
class PeerTransport : public peer::IFrameSink {
public:
    using RawEmit    = std::function<bool(const uint8_t*, size_t)>;  // false = busy
    using DeliverCb  = std::function<void(const String& messageId)>; // ACK-gated mark
    using DispatchCb = std::function<void(const String& json)>;      // complete RX msg

    PeerTransport(const String& peerDeviceId, uint16_t targetNode, uint16_t selfNode,
                  RawEmit rawEmit, DeliverCb onDelivered, DispatchCb onComplete);
    ~PeerTransport();

    // From the router (host task): non-blocking enqueue for send. Returns false
    // if the queue is full — the message then stays undelivered in MessageQueue
    // for reconnect replay (never silently lost).
    bool enqueue(const String& messageId, const String& json);

    // From the BLE RX callback (host task): feed one inbound frame. Emits ACKs
    // (DATA complete/duplicate) and dispatches complete messages.
    void onRxFrame(const uint8_t* data, size_t len);

    // peer::IFrameSink — called by Arq on the TX task: emit one framed chunk
    // with bounded backpressure retry.
    void emitFrame(const uint8_t* data, size_t len) override;

    const String& peerDeviceId() const { return _peerId; }

    // Signal the TX task to exit promptly (used before a deferred delete).
    void requestStop() { _stop = true; }

    // Defer destruction off a BLE callback: deleting a PeerTransport blocks on
    // the TX-task teardown, and doing that on the NimBLE host task stalls every
    // connection. scheduleDelete() (call from onDisconnect) requests stop and
    // queues the pointer; drainDeletes() (call from loop()) performs the delete.
    static void scheduleDelete(PeerTransport* pt);
    static void drainDeletes();

private:
    static void _taskTrampoline(void* arg);
    void _taskLoop();
    void _emitAck(uint16_t seq);

    struct TxItem { String* id; String* json; };  // heap-owned; TX task frees

    String     _peerId;
    uint16_t   _target;
    uint16_t   _self;
    RawEmit    _rawEmit;
    DeliverCb  _onDelivered;
    DispatchCb _onComplete;

    peer::Arq         _arq;
    peer::Reassembler _rx;

    QueueHandle_t     _txQueue;    // of TxItem
    QueueHandle_t     _ackQueue;   // of uint16_t seq
    TaskHandle_t      _task;
    SemaphoreHandle_t _taskDone;   // task gives before exit; dtor waits on it
    std::atomic<bool> _stop;       // cross-core visible stop flag

    // Intrusive deferred-delete list (drained on the loop task by drainDeletes()).
    // Using an intrusive linked list instead of std::vector so the push inside
    // scheduleDelete (which holds a portMUX spinlock) is a pure pointer assignment
    // with zero heap allocation.
    PeerTransport*                     _nextPendingDelete = nullptr;
    bool                               _scheduledForDelete = false;   // one-way latch: scheduleDelete is idempotent
    static PeerTransport*              _pendingDeleteHead;
    static portMUX_TYPE                _pendingMux;
};
