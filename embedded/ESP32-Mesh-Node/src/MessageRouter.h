#pragma once

#include <functional>
#include <Arduino.h>
#include "MessageParser.h"
#include "DeduplicationCache.h"
#include "RoutingTable.h"
#include "MessageQueue.h"
#include "PeerRegistry.h"
#include "FreeRtosLock.h"

// Injected by main.cpp — sends json to a phone identified by connHandle.
// connHandle is unused for ESP32 peer sends (client writes); pass 0.
using SendFn = std::function<void(uint16_t connHandle, const String& json)>;

// Per-peer reliable transport (src/PeerTransport.h). Forward-declared — the
// router only holds non-owning pointers and calls enqueue(); the owners
// (NodeDiscovery central / main.cpp peripheral) manage lifecycle.
class PeerTransport;

class MessageRouter {
public:
    MessageRouter(const String& localDeviceId,
                  RoutingTable& routing,
                  MessageQueue& queue,
                  DeduplicationCache& dedup,
                  SendFn sendFn);

    // Called when a sync_request arrives from connHandle.
    void handleSyncRequest(uint16_t connHandle, const BleMessage& msg);

    // Called when a data_update arrives from connHandle. `senderPeerDeviceId`
    // is the peer this message arrived from ("" when it came from a phone),
    // used for split-horizon (never forward back to the source peer) and to
    // suppress the JSON ack on the peer path (the ARQ frame-ACKs that hop).
    void handleDataUpdate(uint16_t connHandle, const BleMessage& msg,
                          const String& senderPeerDeviceId = "");

    // Called when a digest_announce or digest_request arrives from
    // connHandle. Relays via the same fan-out + queue + ack path as
    // data_update, but does NOT touch _highestLamportSeen — these
    // messages do not carry row payloads, only convergence-summary
    // metadata. See docs/sync-design-evolution.md §3.3 for protocol
    // semantics.
    void handleDigestRelay(uint16_t connHandle, const BleMessage& msg,
                           const String& senderPeerDeviceId = "");

#ifdef MULTI_HOP_ENABLED
    // Register/unregister a peer's reliable transport. Publish (registry add) and
    // replay are SPLIT so the central can publish atomically under its _linksMux
    // (closing the fast-reconnect window) and run the unbounded queue replay
    // outside any lock. On replay, every queued message the peer has not yet ACKed
    // is re-enqueued (ACK-gated — marking happens via markPeerDelivered when the
    // per-hop ACK arrives).
    void publishPeerTransport(const String& peerDeviceId, PeerTransport* pt);  // registry add only
    void replayQueueTo(const String& peerDeviceId, PeerTransport* pt);          // queue replay
    void removePeerTransport(const String& peerDeviceId, PeerTransport* pt);

    // Called by a PeerTransport when its per-hop ACK confirms delivery.
    void markPeerDelivered(const String& messageId, const String& peerDeviceId);

    // Dispatch a complete inbound message reassembled by a PeerTransport.
    // Parses + routes it (data_update / digest) tagged with the source peer.
    void handlePeerInbound(const String& senderPeerDeviceId, const String& json);
#endif

private:
    String              _localDeviceId;
    RoutingTable&       _routing;
    MessageQueue&       _queue;
    DeduplicationCache& _dedup;
    SendFn              _send;

    // Highest Lamport clock observed across all received data_updates.
    // Included in outbound ACKs so the sending phone can advance its
    // per-peer lastAckedLamport watermark monotonically. Global rather
    // than per-sender for simplicity — phones still get a non-regressing
    // upper bound, and the relay never needs to track per-sender state.
    uint32_t _highestLamportSeen = 0;

#ifdef MULTI_HOP_ENABLED
    PeerRegistry<String, PeerTransport, FreeRtosLock> _peerTransports;  // non-owning, thread-safe
#endif

    void _sendChunked(uint16_t connHandle, const String& json);
    String _generateId();
};
