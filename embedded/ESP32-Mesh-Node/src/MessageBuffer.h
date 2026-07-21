#pragma once

#include <map>
#include <functional>
#include <Arduino.h>
#include "FrameCodec.h"

// Per-connection framed reassembler for DATA_TRANSFER_CHAR. A thin Arduino
// wrapper over the dependency-free, natively-tested framecodec::Reassembler:
// it converts each complete payload to an Arduino String for the message
// handler. One write may complete 0..n messages, so delivery is by callback.
//
// Replaces the old try-parse-until-valid-JSON reassembly, which silently
// desynced after a single lost chunk. Payloads are
// exact-length, so the old embedded-NUL workaround is no longer needed.
class MessageBuffer {
public:
    void append(uint16_t connHandle, const uint8_t* data, size_t len,
                const std::function<void(const String&)>& onMessage) {
        _buffers[connHandle].feed(
            data, len, [&](const uint8_t* payload, size_t plen) {
                // Single-allocation copy (payload is exact-length). concat with
                // an explicit length handles any embedded byte.
                String json;
                json.concat(reinterpret_cast<const char*>(payload), plen);
                onMessage(json);
            });
    }

    void clear(uint16_t connHandle) { _buffers.erase(connHandle); }

private:
    std::map<uint16_t, framecodec::Reassembler> _buffers;
};
