#pragma once
#include <cstdint>
#include <cstddef>
#include <string>
#include <vector>
#include <deque>
#include <utility>
#include "PeerFrame.h"

namespace peer {

// The ARQ emits already-framed bytes through this sink. Production impl
// writes/notifies over BLE; the test impl records them.
struct IFrameSink {
    virtual ~IFrameSink() = default;
    virtual void emitFrame(const uint8_t* data, size_t len) = 0;
};

struct ArqEvent {
    enum Kind { None, Delivered, GaveUp };
    Kind        kind;
    std::string messageId;
    // Explicit constructors (not an aggregate) so brace-init works under the
    // firmware's older C++ standard as well as the native test's -std=c++17.
    ArqEvent() : kind(None) {}
    ArqEvent(Kind k, std::string m) : kind(k), messageId(std::move(m)) {}
};

// Stop-and-wait ARQ for ONE peer (one directed pair). Pure logic — no
// FreeRTOS, no BLE, no Arduino. Driven by enqueue()/onAck()/onTick(now).
class Arq {
public:
    Arq(IFrameSink& sink, uint16_t targetNode, uint16_t selfNode,
        uint32_t ackTimeoutMs, uint8_t maxRetries, size_t chunkPayload)
        : _sink(sink), _target(targetNode), _self(selfNode),
          _timeout(ackTimeoutMs), _maxRetries(maxRetries),
          _chunk(chunkPayload), _state(IDLE), _seq(0), _retries(0),
          _deadline(0) {}

    void enqueue(const std::string& messageId, const std::string& bytes) {
        _q.push_back({messageId, bytes});
    }
    bool busy() const { return _state != IDLE; }
    uint16_t currentSeq() const { return _seq; }

    ArqEvent onTick(uint32_t nowMs) {
        if (_state == IDLE) {
            if (_q.empty()) return {};
            _cur = _q.front(); _q.pop_front();
            _seq++;
            _send();
            _retries = 0; _state = AWAIT_ACK; _deadline = nowMs + _timeout;
            return {};
        }
        if (nowMs >= _deadline) {            // AWAIT_ACK timed out
            if (_retries < _maxRetries) {
                _retries++; _send(); _deadline = nowMs + _timeout;
                return {};
            }
            _state = IDLE;                  // give up → reconnect-replay covers it
            return {ArqEvent::GaveUp, _cur.id};
        }
        return {};
    }

    ArqEvent onAck(uint16_t seq) {
        if (_state == AWAIT_ACK && seq == _seq) {
            _state = IDLE;
            return {ArqEvent::Delivered, _cur.id};
        }
        return {};
    }

private:
    struct Item { std::string id; std::string bytes; };

    void _send() {
        const size_t total = _cur.bytes.size();
        size_t nchunks = (total + _chunk - 1) / _chunk;
        if (nchunks == 0) nchunks = 1;      // empty message → 1 empty chunk
        // chunkCount is uint8 — a message needing >255 chunks cannot be framed
        // without silently wrapping the count and corrupting reassembly. With
        // the MTU-sized chunk (~491 B) the max framable message is ~125 KB, far
        // above any peer message, so this only guards a future regression (e.g.
        // a chunk-size cut). Drop it; the ARQ times out → reconnect-replay.
        if (nchunks > 255) return;
        std::vector<uint8_t> frame(FRAME_HEADER_LEN + _chunk);
        for (size_t i = 0; i < nchunks; i++) {
            const size_t off  = i * _chunk;
            const size_t clen = (off + _chunk <= total) ? _chunk : (total - off);
            FrameHeader h{FRAME_TYPE_DATA, _target, _seq,
                          static_cast<uint8_t>(i),
                          static_cast<uint8_t>(nchunks)};
            h.payloadLen = static_cast<uint16_t>(clen);  // truncation guard
            encodeHeader(frame.data(), h);
            for (size_t b = 0; b < clen; b++)
                frame[FRAME_HEADER_LEN + b] =
                    static_cast<uint8_t>(_cur.bytes[off + b]);
            _sink.emitFrame(frame.data(), FRAME_HEADER_LEN + clen);
        }
    }

    enum State { IDLE, AWAIT_ACK };
    IFrameSink&      _sink;
    uint16_t         _target, _self;
    uint32_t         _timeout;
    uint8_t          _maxRetries;
    size_t           _chunk;
    State            _state;
    uint16_t         _seq;
    uint8_t          _retries;
    uint32_t         _deadline;
    Item             _cur;
    std::deque<Item> _q;
};

} // namespace peer
