#include "PeerTransport.h"
#include "Debug.h"   // gPeerRxDebug — runtime [PeerRx] tracing toggle

// The peer-frame header length lives in two places: peer::FRAME_HEADER_LEN (the
// codec, used at runtime) and PEER_FRAME_HEADER_LEN (config.h, used only to
// derive PEER_CHUNK_PAYLOAD). Guard against a silent divergence.
static_assert(PEER_FRAME_HEADER_LEN == peer::FRAME_HEADER_LEN,
              "PEER_FRAME_HEADER_LEN (config.h) must match peer::FRAME_HEADER_LEN");

PeerTransport* PeerTransport::_pendingDeleteHead = nullptr;
portMUX_TYPE PeerTransport::_pendingMux = portMUX_INITIALIZER_UNLOCKED;

void PeerTransport::scheduleDelete(PeerTransport* pt) {
    if (!pt) return;
    pt->requestStop();                              // TX task exits within ~1 tick
    portENTER_CRITICAL(&_pendingMux);
    if (!pt->_scheduledForDelete) {                 // idempotent: link at most once
        pt->_scheduledForDelete = true;             // (double-schedule would self-cycle the list)
        pt->_nextPendingDelete = _pendingDeleteHead; // pointer assignment only — no heap
        _pendingDeleteHead = pt;
    }
    portEXIT_CRITICAL(&_pendingMux);
}

void PeerTransport::drainDeletes() {
    portENTER_CRITICAL(&_pendingMux);
    PeerTransport* head = _pendingDeleteHead;       // O(1) detach
    _pendingDeleteHead = nullptr;
    portEXIT_CRITICAL(&_pendingMux);
    while (head) {
        PeerTransport* next = head->_nextPendingDelete;
        delete head;                                // dtor waits on TX task (loop ctx)
        head = next;
    }
}

PeerTransport::PeerTransport(const String& peerDeviceId, uint16_t targetNode,
                             uint16_t selfNode, RawEmit rawEmit,
                             DeliverCb onDelivered, DispatchCb onComplete)
    : _peerId(peerDeviceId), _target(targetNode), _self(selfNode),
      _rawEmit(std::move(rawEmit)), _onDelivered(std::move(onDelivered)),
      _onComplete(std::move(onComplete)),
      _arq(*this, targetNode, selfNode, PEER_ACK_TIMEOUT_MS,
           PEER_MAX_RETRIES, PEER_CHUNK_PAYLOAD),
      _rx(PEER_COMPLETED_SEQ_RING),
      _task(nullptr), _stop(false) {
    if (targetNode == 0 || selfNode == 0) {
        // peerNodeIdToUint16 failed to parse a hex suffix — frames would carry
        // targetNode 0 and be dropped by every peer. Surface it loudly.
        Serial.printf("[!PeerTx] %s bad node id (target=0x%04x self=0x%04x) — "
                      "transport will not deliver\n",
                      peerDeviceId.c_str(), targetNode, selfNode);
    }
    _txQueue  = xQueueCreate(PEER_TX_QUEUE_DEPTH, sizeof(TxItem));
    _ackQueue = xQueueCreate(PEER_TX_QUEUE_DEPTH, sizeof(uint16_t));
    _taskDone = xSemaphoreCreateBinary();
    String taskName = String("peerTx-") + peerDeviceId;
    xTaskCreate(_taskTrampoline, taskName.c_str(), PEER_TX_TASK_STACK,
                this, PEER_TX_TASK_PRIO, &_task);
}

PeerTransport::~PeerTransport() {
    _stop = true;
    // Deterministic teardown: wait until the task has actually exited its loop
    // before freeing the queues it reads, so disconnect can't free state from
    // under it. Bounded wait in case the task never started.
    if (_taskDone) {
        // Wait unconditionally: _stop is already set (scheduleDelete/requestStop)
        // so the TX task exits within one tick and Gives. portMAX_DELAY avoids
        // the timeout-then-free-then-task-Gives use-after-free time-bomb.
        xSemaphoreTake(_taskDone, portMAX_DELAY);
        vSemaphoreDelete(_taskDone);
    }
    if (_txQueue) {
        TxItem it;
        while (xQueueReceive(_txQueue, &it, 0) == pdTRUE) { delete it.id; delete it.json; }
        vQueueDelete(_txQueue);
    }
    if (_ackQueue) vQueueDelete(_ackQueue);
}

bool PeerTransport::enqueue(const String& messageId, const String& json) {
    TxItem it{ new String(messageId), new String(json) };
    if (xQueueSend(_txQueue, &it, 0) != pdTRUE) {   // zero-timeout
        delete it.id; delete it.json;
        return false;                                // caller logs the drop (no log here: may run under registry mutex)
    }
    return true;
}

void PeerTransport::onRxFrame(const uint8_t* data, size_t len) {
    peer::FrameHeader h{};
    if (!peer::decodeHeader(data, len, h)) return;
    if (h.targetNode != _self) return;              // not addressed to us

    if (h.type == peer::FRAME_TYPE_ACK) {
        xQueueSend(_ackQueue, &h.seq, 0);           // hand to the TX task
        return;
    }
    // DATA. The reassembler validates each chunk's payloadLen (truncation guard)
    // before dispatching, so a clipped frame is retransmitted, not parsed. Each
    // frame is kept under one NimBLE MSYS RX block (PEER_CHUNK_PAYLOAD, config.h)
    // so the ESP-central receives it whole. The str!=msg canary below catches the
    // historical embedded-NUL truncation (the 2-ESP IncompleteInput bug) if it
    // ever recurs — unconditional + quiet on the happy path. Verbose per-frame
    // tracing rides gPeerRxDebug ("pdbg1"/"pdbg0" on serial). (2026-06-04.)
    const size_t payload = len - peer::FRAME_HEADER_LEN;
    std::string msg;
    peer::RxResult r = _rx.accept(h, data + peer::FRAME_HEADER_LEN, payload, msg);
    if (gPeerRxDebug) {
        Serial.printf("[PeerRx] DATA from %s totalLen=%u seq=%u idx=%u/%u "
                      "declPayload=%u got=%u accept=%d\n",
                      _peerId.c_str(), (unsigned)len, h.seq, h.chunkIdx,
                      h.chunkCount, (unsigned)h.payloadLen, (unsigned)payload, (int)r);
    }
    if (r == peer::RxResult::Complete) {
        String j(msg.c_str());
        if (gPeerRxDebug) {
            Serial.printf("[PeerRx]   COMPLETE msg=%u str=%u lastByte=0x%02x head='%.40s'\n",
                          (unsigned)msg.size(), (unsigned)j.length(),
                          msg.empty() ? 0 : (uint8_t)msg.back(), msg.c_str());
        }
        if (j.length() != msg.size()) {
            Serial.printf("[!PeerRx] %s msg %u clipped to %u (embedded NUL?)\n",
                          _peerId.c_str(), (unsigned)msg.size(), (unsigned)j.length());
        }
        _emitAck(h.seq);
        _onComplete(j);
    } else if (r == peer::RxResult::Duplicate) {
        _emitAck(h.seq);
    }
    // Incomplete / Ignored: nothing — sender retransmits on timeout.
}

void PeerTransport::emitFrame(const uint8_t* data, size_t len) {
    for (int i = 0; i <= PEER_MAX_RETRIES; i++) {   // bounded backpressure retry
        if (_stop) return;                           // abort fast on teardown so a
                                                     // dead-link retry can't stall
                                                     // the deferred delete
        if (_rawEmit(data, len)) return;
        vTaskDelay(pdMS_TO_TICKS(PEER_TX_TICK_MS));  // TX task only — never a callback
    }
    Serial.printf("[PeerTx] %s emit busy after retries — chunk dropped (ARQ retransmits)\n",
                  _peerId.c_str());
}

void PeerTransport::_emitAck(uint16_t seq) {
    uint8_t f[peer::FRAME_HEADER_LEN];
    peer::FrameHeader h{peer::FRAME_TYPE_ACK, _target, seq, 0, 0, 0};  // payloadLen 0 (ACK)
    peer::encodeHeader(f, h);
    _rawEmit(f, peer::FRAME_HEADER_LEN);            // single non-blocking emit
}

void PeerTransport::_taskTrampoline(void* arg) {
    static_cast<PeerTransport*>(arg)->_taskLoop();
    PeerTransport* self = static_cast<PeerTransport*>(arg);
    xSemaphoreGive(self->_taskDone);                // signal dtor it is safe to free
    vTaskDelete(nullptr);
}

void PeerTransport::_taskLoop() {
    while (!_stop) {
        // 1) drain ACKs → advance the ARQ
        uint16_t seq;
        while (xQueueReceive(_ackQueue, &seq, 0) == pdTRUE) {
            peer::ArqEvent e = _arq.onAck(seq);
            if (e.kind == peer::ArqEvent::Delivered)
                _onDelivered(String(e.messageId.c_str()));
        }
        // 2) feed one new message only when idle (bounds ARQ memory; txQueue is the backlog)
        if (!_arq.busy()) {
            TxItem it;
            if (xQueueReceive(_txQueue, &it, 0) == pdTRUE) {
                _arq.enqueue(std::string(it.id->c_str()), std::string(it.json->c_str()));
                delete it.id; delete it.json;
            }
        }
        // 3) advance the state machine (onTick only ever yields GaveUp;
        //    Delivered comes exclusively from onAck, handled above).
        peer::ArqEvent e = _arq.onTick(millis());
        if (e.kind == peer::ArqEvent::GaveUp) {
            Serial.printf("[PeerTx] %s gave up on %s after %d retries — left for replay\n",
                          _peerId.c_str(), e.messageId.c_str(), PEER_MAX_RETRIES);
        }
        vTaskDelay(pdMS_TO_TICKS(PEER_TX_TICK_MS));
    }
}
