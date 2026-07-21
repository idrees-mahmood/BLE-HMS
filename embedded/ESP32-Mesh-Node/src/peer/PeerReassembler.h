#pragma once
#include <cstdint>
#include <cstddef>
#include <string>
#include <deque>
#include "PeerFrame.h"

namespace peer {

enum class RxResult { Ignored, Incomplete, Complete, Duplicate };

// Reassembles DATA frames for ONE peer (one directed pair). Stop-and-wait
// upstream guarantees only one seq is in flight, so a single buffer plus a
// small completed-seq ring is sufficient and retransmit-safe.
class Reassembler {
public:
    explicit Reassembler(size_t completedRing = 16)
        : _completedCap(completedRing), _haveSeq(false),
          _curSeq(0), _curCount(0), _nextIdx(0) {}

    RxResult accept(const FrameHeader& h, const uint8_t* payload, size_t len,
                    std::string& outMsg) {
        if (h.type != FRAME_TYPE_DATA) return RxResult::Ignored;
        if (h.chunkCount == 0)         return RxResult::Ignored;  // malformed
        if (_isCompleted(h.seq))       return RxResult::Duplicate;

        if (h.chunkIdx == 0) {           // (re)start — chunkIdx 0 always resets
            _haveSeq = true; _curSeq = h.seq; _curCount = h.chunkCount;
            _nextIdx = 0; _buf.clear();
        }
        // Out-of-order or wrong-seq ⇒ a chunk was lost (BLE preserves
        // intra-connection order). Drop and wait for the retransmit.
        if (!_haveSeq || h.seq != _curSeq || h.chunkIdx != _nextIdx) {
            return RxResult::Incomplete;
        }
        // Truncation guard: a low-MTU race can clip a notify so fewer payload
        // bytes arrive than the sender framed. Reject the short chunk → the ARQ
        // retransmits the whole message (by which time the MTU is established)
        // rather than dispatching a partial JSON. (2026-06-04 — the 2-ESP
        // IncompleteInput bug: a single-chunk frame truncated to ~13 B was
        // dispatched complete.) On a mid-sequence truncation _buf keeps the
        // earlier chunks until the retransmit's chunkIdx==0 reset clears it.
        if (len != h.payloadLen) {
            return RxResult::Incomplete;
        }
        if (payload && len) _buf.append(reinterpret_cast<const char*>(payload), len);
        _nextIdx++;
        if (_nextIdx >= _curCount) {
            outMsg = _buf;
            _markCompleted(_curSeq);
            _haveSeq = false; _buf.clear();
            return RxResult::Complete;
        }
        return RxResult::Incomplete;
    }

    bool isCompleted(uint16_t seq) const { return _isCompleted(seq); }

private:
    bool _isCompleted(uint16_t seq) const {
        for (uint16_t s : _completed) if (s == seq) return true;
        return false;
    }
    void _markCompleted(uint16_t seq) {
        if (_completed.size() >= _completedCap) _completed.pop_front();
        _completed.push_back(seq);
    }
    size_t               _completedCap;
    std::deque<uint16_t> _completed;
    bool                 _haveSeq;
    uint16_t             _curSeq;
    uint8_t              _curCount;
    uint8_t              _nextIdx;
    std::string          _buf;
};

} // namespace peer
