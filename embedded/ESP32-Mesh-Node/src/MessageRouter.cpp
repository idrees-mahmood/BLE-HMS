#include "MessageRouter.h"
#include "config.h"
#include "EventEmit.h"
#include <algorithm>
#include <esp_random.h>
#ifdef MULTI_HOP_ENABLED
#include "PeerTransport.h"
#endif

MessageRouter::MessageRouter(const String& localDeviceId,
                             RoutingTable& routing,
                             MessageQueue& queue,
                             DeduplicationCache& dedup,
                             SendFn sendFn)
    : _localDeviceId(localDeviceId),
      _routing(routing),
      _queue(queue),
      _dedup(dedup),
      _send(sendFn) {}

void MessageRouter::handleSyncRequest(uint16_t connHandle, const BleMessage& msg) {
    // 1. Register the phone.
    _routing.upsert(msg.senderDeviceId, connHandle, false);

    // 2. Flush only the queued messages NOT yet delivered to this
    //    phone. Bug E (hardware retest 2026-05-19): pre-fix this was a
    //    full-queue dump and replayed every message the phone had
    //    already received live, driving spurious merkle-walk
    //    divergence and stacking conflict branches.
    auto queued = _queue.getUndeliveredFor(msg.senderDeviceId);
    // Only log when there's something to flush — periodic heartbeat
    // sync_requests from idle phones would otherwise spam the console
    // every 3 seconds with "flushing 0 undelivered".
    if (!queued.empty()) {
        Serial.printf("[Router] sync_request from %s — flushing %d "
                      "undelivered, ack highestLamportSeen=%u\n",
                      msg.senderDeviceId.c_str(),
                      (int)queued.size(),
                      (unsigned)_highestLamportSeen);
    }
    for (const auto& qMsg : queued) {
        _sendChunked(connHandle, qMsg.json);
        // getUndeliveredFor is now a pure read — mark the phone delivered
        // explicitly after flushing (same effect as the old fetch-mark, so a
        // later sync_request from this phone does not re-flush: Bug-E guard).
        _queue.markDelivered(qMsg.messageId, msg.senderDeviceId);
        delay(50);
    }

    // 3. ACK — sync_request carries no row Lamports so we just echo our
    // current watermark unchanged.
    String ack = MessageParser::buildAck(_localDeviceId, msg.messageId,
                                         _generateId(), _highestLamportSeen);
    _sendChunked(connHandle, ack);
}

void MessageRouter::handleDataUpdate(uint16_t connHandle, const BleMessage& msg,
                                     const String& senderPeerDeviceId) {
    // 1. Dedup.
    if (_dedup.isDuplicate(msg.messageId)) {
        Serial.printf("[Router] dedup drop %s\n", msg.messageId.c_str());
        emitTestEvent("dedup_drop",
                      String("message_id=") + msg.messageId);
        return;
    }
    // Register before TTL check: prevents re-processing if a zero-TTL copy
    // of the same message arrives again with the same messageId.
    _dedup.add(msg.messageId);

    // 2. TTL.
    if (msg.ttl <= 0) {
        Serial.printf("[Router] ttl=0 drop %s\n", msg.messageId.c_str());
        return;
    }

    // Track highest Lamport observed so subsequent ACKs include it. Must
    // happen even if we end up forwarding the message to other phones
    // because the watermark is what tells the *original* sender that
    // we have stored their data.
    uint32_t prevHighest = _highestLamportSeen;
    // Guard the signed→unsigned comparison: a negative senderLamportClock from a
    // buggy/crafted phone would promote to ~4e9 and pin the watermark, telling
    // every phone we have all rows and silencing further updates. Ignore <=0.
    if (msg.senderLamportClock > 0 &&
        static_cast<uint32_t>(msg.senderLamportClock) > _highestLamportSeen) {
        _highestLamportSeen = static_cast<uint32_t>(msg.senderLamportClock);
    }
    Serial.printf("[Router] data_update from %s senderLamport=%u "
                  "highestLamportSeen %u → %u\n",
                  msg.senderDeviceId.c_str(),
                  (unsigned)msg.senderLamportClock,
                  (unsigned)prevHighest,
                  (unsigned)_highestLamportSeen);

    // 3. Forward to all other connected phones. Track who got the
    //    live copy so a later sync_request from them does NOT replay
    //    this message (Bug E).
    auto handles = _routing.getPhoneHandles(msg.senderDeviceId);
    Serial.printf("[Router] Forwarding %s to %d phones\n",
                  msg.messageId.c_str(), (int)handles.size());
    emitTestEvent("mesh_forward",
                  String("message_id=") + msg.messageId +
                  " fan_out=" + (int)handles.size());
    // liveRecipients is a small vector (≤phoneCount+1 entries) — set
    // is overkill at our scale and adds heap node overhead on ESP32.
    std::vector<String> liveRecipients;
    auto _markLive = [&liveRecipients](const String& id) {
        if (std::find(liveRecipients.begin(), liveRecipients.end(), id) ==
            liveRecipients.end()) {
            liveRecipients.push_back(id);
        }
    };
    // Sender already has the message — they sent it. Pre-mark them so
    // their own future sync_request never echoes it back.
    _markLive(msg.senderDeviceId);
    for (uint16_t h : handles) {
        _sendChunked(h, msg.rawJson);
        String receiverId = _routing.getDeviceId(h);
        if (receiverId.length() > 0) _markLive(receiverId);
    }

#ifdef MULTI_HOP_ENABLED
    // The source peer already has this message (it sent it) — mark it so a
    // later reconnect-replay does not send it back (loop guard). Other peers
    // are marked ACK-gated (markPeerDelivered), NOT pre-marked, so a give-up
    // or mid-transfer disconnect leaves the message queued for retry.
    if (senderPeerDeviceId.length() > 0) _markLive(senderPeerDeviceId);
#endif

    // 4. Queue for offline phones AND offline peer ESP32 nodes —
    //    pre-marked with the live recipients (Bug E + Patch B).
    //    Late-joining phones still receive it on their first
    //    sync_request; late-joining peer ESP32s receive it via the
    //    peer-reconnect replay path in addPeerSendFn.
    _queue.enqueue(msg.messageId, msg.rawJson, liveRecipients);
    emitTestEvent("queue_op",
                  String("op=enqueue message_id=") + msg.messageId +
                  " size=" + (int)_queue.size());

#ifdef MULTI_HOP_ENABLED
    // 5. Forward to peer ESP32 nodes with decremented TTL, reliably (per-hop
    //    ARQ via PeerTransport). Split-horizon: never forward back to the peer
    //    it arrived from. Delivery is marked when each hop's ACK returns.
    // Split-horizon: never back to the source peer. fn runs under the registry
    // lock (non-blocking xQueueSend, no logging); failures are logged AFTER the
    // lock releases via the returned status.
    String hopJson = MessageParser::buildHopForward(msg.rawJson);
    if (!hopJson.isEmpty()) {
        auto results = _peerTransports.forEachExcept(
            senderPeerDeviceId,
            [&](PeerTransport* pt) { return pt->enqueue(msg.messageId, hopJson); });
        for (auto& r : results) {
            if (!r.second) {
                Serial.printf("[Router] peer %s TX full — %s left for replay/anti-entropy\n",
                              r.first.c_str(), msg.messageId.c_str());
            }
        }
    }
#endif

    // 6. ACK to the sending PHONE only — includes the freshly updated watermark
    //    so the phone can advance its lastAckedLamport[us]. Peer hops are
    //    acknowledged by the ARQ frame-ACK, not a JSON ack.
    if (senderPeerDeviceId.length() == 0) {
        String ack = MessageParser::buildAck(_localDeviceId, msg.messageId,
                                             _generateId(), _highestLamportSeen);
        _sendChunked(connHandle, ack);
    }
}

void MessageRouter::handleDigestRelay(uint16_t connHandle, const BleMessage& msg,
                                      const String& senderPeerDeviceId) {
    // 1. Dedup. Same policy as data_update — a phone's digest_announce
    //    that loops back via multi-hop must not be re-broadcast.
    if (_dedup.isDuplicate(msg.messageId)) {
        Serial.printf("[Router] dedup drop %s (%s)\n",
                      msg.messageId.c_str(), msg.messageType.c_str());
        return;
    }
    _dedup.add(msg.messageId);

    // 2. TTL.
    if (msg.ttl <= 0) {
        Serial.printf("[Router] ttl=0 drop %s (%s)\n",
                      msg.messageId.c_str(), msg.messageType.c_str());
        return;
    }

    Serial.printf("[Router] %s relay from %s (id=%s)\n",
                  msg.messageType.c_str(),
                  msg.senderDeviceId.c_str(),
                  msg.messageId.c_str());

    // 3. Forward to all currently connected phones EXCEPT the sender.
    //    Pre-mark all live recipients (Bug E) — same rationale as
    //    handleDataUpdate.
    auto handles = _routing.getPhoneHandles(msg.senderDeviceId);
    Serial.printf("[Router] Forwarding %s to %d phones\n",
                  msg.messageId.c_str(), (int)handles.size());
    emitTestEvent("mesh_forward",
                  String("message_id=") + msg.messageId +
                  " fan_out=" + (int)handles.size());
    std::vector<String> liveRecipients;
    auto _markLive = [&liveRecipients](const String& id) {
        if (std::find(liveRecipients.begin(), liveRecipients.end(), id) ==
            liveRecipients.end()) {
            liveRecipients.push_back(id);
        }
    };
    _markLive(msg.senderDeviceId);
    for (uint16_t h : handles) {
        _sendChunked(h, msg.rawJson);
        String receiverId = _routing.getDeviceId(h);
        if (receiverId.length() > 0) _markLive(receiverId);
    }

#ifdef MULTI_HOP_ENABLED
    // Source peer already has it — mark to prevent replay-back. Other peers
    // are marked ACK-gated (same rationale as handleDataUpdate).
    if (senderPeerDeviceId.length() > 0) _markLive(senderPeerDeviceId);
#endif

    // 4. Queue for offline phones AND offline peer ESP32 nodes with
    //    the live-recipients list so a later sync_request (phone) or
    //    addPeerSendFn replay (peer) does NOT replay.
    _queue.enqueue(msg.messageId, msg.rawJson, liveRecipients);
    emitTestEvent("queue_op",
                  String("op=enqueue message_id=") + msg.messageId +
                  " size=" + (int)_queue.size());

#ifdef MULTI_HOP_ENABLED
    // 5. Forward to peer ESP32 nodes with decremented TTL, reliably (per-hop
    //    ARQ). Split-horizon: never forward back to the source peer.
    // fn runs under the registry lock (non-blocking xQueueSend, no logging);
    // failures are logged AFTER the lock releases via the returned status.
    String hopJson = MessageParser::buildHopForward(msg.rawJson);
    if (!hopJson.isEmpty()) {
        auto results = _peerTransports.forEachExcept(
            senderPeerDeviceId,
            [&](PeerTransport* pt) { return pt->enqueue(msg.messageId, hopJson); });
        for (auto& r : results) {
            if (!r.second) {
                Serial.printf("[Router] peer %s TX full — %s left for replay/anti-entropy\n",
                              r.first.c_str(), msg.messageId.c_str());
            }
        }
    }
#endif

    // 6. Ack to the sending PHONE only (peers are frame-ACKed by the ARQ). We
    //    still echo _highestLamportSeen unchanged — see sync-design-evolution
    //    §3.3 for why this asymmetry is intentional.
    if (senderPeerDeviceId.length() == 0) {
        String ack = MessageParser::buildAck(_localDeviceId, msg.messageId,
                                             _generateId(), _highestLamportSeen);
        _sendChunked(connHandle, ack);
    }
}

#ifdef MULTI_HOP_ENABLED
void MessageRouter::publishPeerTransport(const String& peerDeviceId, PeerTransport* pt) {
    PeerTransport* displaced = _peerTransports.add(peerDeviceId, pt);
    if (displaced && displaced != pt) {
        // Do NOT scheduleDelete the displaced transport: it is owned by its OWN
        // lifecycle map (NodeDiscovery _links / gPeerHandleTransports) and is torn
        // down by its own onDisconnect/teardownPeer, which unsubscribes its notify.
        // Freeing it here would free it while its [pt] notify callback is still live.
        Serial.printf("[Router] displaced stale transport for %s (owned by its link)\n",
                      peerDeviceId.c_str());
    }
    Serial.printf("[Router] Registered peer transport for %s\n", peerDeviceId.c_str());
}

void MessageRouter::replayQueueTo(const String& peerDeviceId, PeerTransport* pt) {
    auto queued = _queue.getUndeliveredFor(peerDeviceId);
    Serial.printf("[Router] Replaying %d queued message(s) to peer %s\n",
                  (int)queued.size(), peerDeviceId.c_str());
    emitTestEvent("peer_replay", String("peer=") + peerDeviceId + " count=" + (int)queued.size());
    for (const auto& qMsg : queued) {
        String hopJson = MessageParser::buildHopForward(qMsg.json);
        if (!hopJson.isEmpty()) pt->enqueue(qMsg.messageId, hopJson);
    }
}

void MessageRouter::removePeerTransport(const String& peerDeviceId, PeerTransport* pt) {
    bool erased = _peerTransports.remove(peerDeviceId, pt);
    Serial.printf("[Router] %s peer transport for %s\n",
                  erased ? "Removed" : "Stale-skip", peerDeviceId.c_str());
}

void MessageRouter::markPeerDelivered(const String& messageId,
                                      const String& peerDeviceId) {
    _queue.markDelivered(messageId, peerDeviceId);
}

void MessageRouter::handlePeerInbound(const String& senderPeerDeviceId,
                                      const String& json) {
    BleMessage msg = MessageParser::parse(json);
    if (!msg.isValid) {
        Serial.printf("[Router] invalid peer message from %s\n",
                      senderPeerDeviceId.c_str());
        return;
    }
    Serial.printf("[Router] peer-inbound type=%s from=%s ttl=%d hop=%d (via %s)\n",
                  msg.messageType.c_str(), msg.senderDeviceId.c_str(),
                  msg.ttl, msg.hopCount, senderPeerDeviceId.c_str());
    if (msg.messageType == MSG_TYPE_DATA_UPDATE) {
        handleDataUpdate(0xFFFF, msg, senderPeerDeviceId);
    } else if (msg.messageType == MSG_TYPE_DIGEST_ANNOUNCE ||
               msg.messageType == MSG_TYPE_DIGEST_REQUEST ||
               msg.messageType == MSG_TYPE_MERKLE_WALK_REQUEST ||
               msg.messageType == MSG_TYPE_MERKLE_WALK_RESPONSE ||
               msg.messageType == MSG_TYPE_ROW_REQUEST ||
               // Phase G: manifest-exchange envelopes over the peer hop.
               msg.messageType == MSG_TYPE_MANIFEST_REQUEST ||
               msg.messageType == MSG_TYPE_MANIFEST_PAGE ||
               msg.messageType == MSG_TYPE_BATCH_ROW_REQUEST ||
               msg.messageType == MSG_TYPE_BATCH_ROW_DONE) {
        handleDigestRelay(0xFFFF, msg, senderPeerDeviceId);
    }
    // sync_request / ack / ping / peer_hello are not exchanged over the
    // reliable peer channel — silently ignore.
}
#endif

void MessageRouter::_sendChunked(uint16_t connHandle, const String& json) {
    _send(connHandle, json);
}

String MessageRouter::_generateId() {
    uint8_t bytes[16];
    esp_fill_random(bytes, sizeof(bytes));
    char buf[37];
    snprintf(buf, sizeof(buf),
             "%02x%02x%02x%02x-%02x%02x-%02x%02x-%02x%02x-%02x%02x%02x%02x%02x%02x",
             bytes[0], bytes[1], bytes[2], bytes[3],
             bytes[4], bytes[5],
             bytes[6], bytes[7],
             bytes[8], bytes[9],
             bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]);
    return String(buf);
}
