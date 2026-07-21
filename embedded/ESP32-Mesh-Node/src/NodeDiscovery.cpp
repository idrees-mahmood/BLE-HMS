#ifdef MULTI_HOP_ENABLED

#include "NodeDiscovery.h"
#include "PeerTransport.h"
#include "FrameCodec.h"
#include <ArduinoJson.h>
#include <esp_random.h>
#include <vector>

// ── Static definitions ────────────────────────────────────────────────────────
std::atomic<int> NodeDiscovery::_peerLinkCount{0};

// ── PeerCallbacks ─────────────────────────────────────────────────────────────
// Disconnect handler for a central-role peer link. Keyed by the scan address (the
// stable key of the PeerLink record), it simply funnels into teardownPeer — the
// single idempotent owner of all peer-link cleanup. This callback runs on the
// NimBLE host task; teardownPeer defers both the PeerTransport and NimBLEClient
// frees to the loop task so neither is freed under _connectToAddress mid-setup.
class PeerCallbacks : public NimBLEClientCallbacks {
public:
    PeerCallbacks(NodeDiscovery& discovery, std::string address)
        : _discovery(discovery), _address(std::move(address)) {}
    void onDisconnect(NimBLEClient* /*client*/) override {
        _discovery.teardownPeer(_address);   // idempotent single owner
    }
private:
    NodeDiscovery& _discovery;
    std::string    _address;
};

// ── NodeDiscovery ─────────────────────────────────────────────────────────────

NodeDiscovery::NodeDiscovery(MessageRouter& router, const String& localDeviceId)
    : _router(router), _localDeviceId(localDeviceId) {}

void NodeDiscovery::begin() {
    if (!_linksMux) _linksMux = xSemaphoreCreateMutex();
    // Documented precondition for every _linksMux user below: begin() ran once.
    // The unconditional xSemaphoreTake(_linksMux,...) calls rely on it.
    configASSERT(_linksMux != nullptr);
}

void NodeDiscovery::teardownPeer(const std::string& address) {
    // Atomically CLAIM the link: copy fields out, erase the record, so a second
    // caller (the other of {onDisconnect, setup guard}) finds nothing.
    PeerLink link;
    bool claimed = false;
    xSemaphoreTake(_linksMux, portMAX_DELAY);
    auto it = _links.find(address);
    if (it != _links.end()) { link = it->second; _links.erase(it); claimed = true; }
    xSemaphoreGive(_linksMux);
    if (!claimed) return;   // already torn down — idempotent no-op

    // Deregister the notify callback FIRST, before either deferred delete runs.
    // The subscription's callback captures `pt`; the loop drains pt (frees it)
    // BEFORE it drains the client (whose subscription removal would otherwise
    // clear the callback). Without this, a notify_rx arriving between those two
    // drains would invoke `pt->onRxFrame` on a freed pt (RX-window UAF). We run
    // on the host task (onDisconnect) or the loop task (setup guard); either way
    // this clears m_notifyCallback synchronously (the wire CCCD write is
    // best-effort and irrelevant on a dead link). See NimBLE setNotify().
    if (link.peerChar) link.peerChar->unsubscribe();   // clears local m_notifyCallback

    // Only un-publish if we actually published (step 7). published exists exactly
    // for this — a mid-setup failure never reached addPeerTransport, so calling
    // removePeerTransport would log a misleading stale-skip on every such failure.
    if (link.published && link.pt) {
        _router.removePeerTransport(link.deviceId, link.pt);   // compare-and-erase
        // Pairs with incPeerLink() in _connectToAddress step 7: only a
        // published central link was counted, so only a published link decrements.
        decPeerLink();
    }
    portENTER_CRITICAL(&_peersMux);
    _knownAddresses.erase(address);
    portEXIT_CRITICAL(&_peersMux);
    // Both deletes are DEFERRED to the loop task: scheduleDelete(pt) drains via
    // PeerTransport::drainDeletes; the client via drainClientDeletes. So a
    // host-task onDisconnect can never free a client _connectToAddress is mid-call
    // on (both run on the loop task). scheduleDelete(pt) before the client so the
    // pt dtor joins the TX task (which writes peerChar, owned by the client)
    // before the client is freed — TX-side safety. The RX side is covered by the
    // unsubscribe() above, not by the delete order.
    if (link.pt)     PeerTransport::scheduleDelete(link.pt);
    if (link.client) scheduleClientDelete(link.client);
    Serial.printf("[NodeDiscovery] tore down peer %s\n", address.c_str());
}

void NodeDiscovery::scheduleClientDelete(NimBLEClient* c) {
    if (!c) return;
    xSemaphoreTake(_linksMux, portMAX_DELAY);
    _pendingClientDeletes.push_back(c);
    xSemaphoreGive(_linksMux);
}

void NodeDiscovery::drainClientDeletes() {   // loop task only
    std::vector<NimBLEClient*> todo;
    xSemaphoreTake(_linksMux, portMAX_DELAY);
    todo.swap(_pendingClientDeletes);
    xSemaphoreGive(_linksMux);
    // No explicit c->disconnect(): that re-fires onDisconnect -> teardownPeer
    // (a harmless idempotent no-op) but then deleteClient(deleteCallbacks=true)
    // frees the PeerCallbacks object, which could race a genuine host-task
    // onDisconnect. deleteClient() handles a still-connected client internally,
    // and by the time c is in this list its link was already claimed/erased.
    for (auto* c : todo) { NimBLEDevice::deleteClient(c); }
}

size_t NodeDiscovery::centralClientCount() const {
    xSemaphoreTake(_linksMux, portMAX_DELAY);
    size_t n = _links.size();
    xSemaphoreGive(_linksMux);
    return n;
}

void NodeDiscovery::startScan(uint32_t durationSecs) {
    NimBLEScan* scan = NimBLEDevice::getScan();
    scan->setAdvertisedDeviceCallbacks(this);
    scan->setInterval(1349);
    scan->setWindow(449);
    scan->setActiveScan(true);
    scan->start(durationSecs, false);
    // Suppress periodic 5s re-scan logs — only the initial boot scan
    // (>=10s) is worth surfacing. Cuts ~2 log lines per 30s of idle.
    if (durationSecs >= 10) {
        Serial.printf("[NodeDiscovery] scan started (%us)\n", durationSecs);
    }
}

void NodeDiscovery::stopScan() {
    NimBLEDevice::getScan()->stop();
    Serial.println("[NodeDiscovery] scan stopped");
}

void NodeDiscovery::onResult(NimBLEAdvertisedDevice* advertisedDevice) {
    if (!advertisedDevice->isAdvertisingService(NimBLEUUID(SERVICE_UUID))) return;
    // Use first 5 chars of DEVICE_NAME as prefix (e.g. "ESP32" from "ESP32-Mesh-Node")
    String namePrefix = String(DEVICE_NAME).substring(0, 5);
    if (!String(advertisedDevice->getName().c_str()).startsWith(namePrefix)) return;

    std::string addr = advertisedDevice->getAddress().toString();

    // Scope B (2026-05-25): asymmetric pair-wise initiation. Each
    // ESP↔ESP pair forms exactly one ACL link with deterministic roles:
    // the **higher** BLE address (lexicographic on the colon-separated
    // hex form) acts as central + initiates the connect; the lower one
    // just advertises and accepts. This removes the bidirectional race
    // we had pre-Scope-B where NimBLE-Arduino refused the second of
    // two same-peer ACL links and Node-1's central kept retrying
    // forever after Node-2 won the peripheral side.
    std::string myAddr = NimBLEDevice::getAddress().toString();
    if (addr >= myAddr) {
        // peer is higher (or impossibly equal) — they initiate, not us.
        // Silent skip; logging every advert from a higher peer would
        // spam the console on every scan window.
        return;
    }
    // We are the higher address → we initiate the central connect.
    //
    // Patch C (2026-05-20): dedup. The same advertised device may
    // surface multiple times within a single scan window, and Patch A's
    // periodic re-scan will surface already-connected peers on every
    // re-scan. Skip if the address is already known (pending or
    // connected). The set is updated under the spinlock atomically with
    // the queue push to avoid the obvious TOCTOU between two near-
    // simultaneous onResult invocations.
    bool accepted = false;
    portENTER_CRITICAL(&_peersMux);
    if (_knownAddresses.count(addr) == 0) {
        _knownAddresses.insert(addr);
        _pendingPeers.push_back(addr);
        accepted = true;
    }
    portEXIT_CRITICAL(&_peersMux);
    if (accepted) {
        Serial.printf("[NodeDiscovery] queued peer %s\n", addr.c_str());
    }
}

bool NodeDiscovery::isKnownPeerAddress(const std::string& addr) const {
    // Lock: _knownAddresses is a std::set mutated under _peersMux from the loop
    // task (onResult) and teardownPeer; a concurrent count() here (host task) on
    // the rbtree is a data race. Short critical section — just a lookup.
    portENTER_CRITICAL(&_peersMux);
    bool found = _knownAddresses.count(addr) > 0;
    portEXIT_CRITICAL(&_peersMux);
    return found;
}

void NodeDiscovery::processPendingConnections() {
    std::string one;
    bool have = false;
    portENTER_CRITICAL(&_peersMux);
    if (!_pendingPeers.empty()) {                 // FIFO — don't starve older peers
        one = _pendingPeers.front();
        _pendingPeers.erase(_pendingPeers.begin());
        have = true;
    }
    portEXIT_CRITICAL(&_peersMux);
    if (have) _connectToAddress(one);             // one bounded connect per loop pass
}

void NodeDiscovery::_connectToAddress(const std::string& addr) {
    // Guardrail: cap total peer links (central + peripheral) so a node isn't
    // overloaded by many peers in range. Forget the address so a later rescan
    // retries once a slot frees. At ≤3 nodes this never triggers; it's a
    // safety net for 4+ node setups.
    if (peerLinkCount() >= PEER_MAX_LINKS) {
        Serial.printf("[NodeDiscovery] at peer cap (%d) — skip %s\n",
                      PEER_MAX_LINKS, addr.c_str());
        portENTER_CRITICAL(&_peersMux);
        _knownAddresses.erase(addr);   // forget so a later rescan retries when a slot frees
        portEXIT_CRITICAL(&_peersMux);
        return;
    }

    // 1. Create the link record + connect (bounded). On connect failure, teardown
    //    self-cleans (the one pre-callback path: no callback installed yet).
    NimBLEClient* client = NimBLEDevice::createClient();
    client->setConnectTimeout((uint8_t)(PEER_CONNECT_TIMEOUT_MS / 1000));  // NimBLE wants seconds
    {
        // Field-wise init: PeerLink's default-member-initialisers make it a
        // non-aggregate under this toolchain's -std, so brace-init won't bind.
        PeerLink link;
        link.address   = addr;
        link.client    = client;
        xSemaphoreTake(_linksMux, portMAX_DELAY);
        _links[addr] = link;
        xSemaphoreGive(_linksMux);
    }
    Serial.printf("[NodeDiscovery] -> central connect %s\n", addr.c_str());
    if (!client->connect(NimBLEAddress(addr))) {
        Serial.printf("[!NodeDiscovery] connect failed %s\n", addr.c_str());
        teardownPeer(addr);
        return;
    }

    // 2. Install the disconnect callback (keyed by address). From here, every
    //    failure path is just teardownPeer(addr) — it owns cleanup.
    client->setClientCallbacks(new PeerCallbacks(*this, addr), true);
    if (!client->isConnected()) { teardownPeer(addr); return; }

    // 2b. Bound the blocking peer_hello write-with-response (step 6): without a
    //     short supervision timeout, writeValue(...,true) parks the loop task for
    //     the full default (~4 s, or longer if a menuconfig override raised it) on
    //     a peer that silently dropped. Pin it to ~4 s explicitly. updateConnParams
    //     args (verified vs pinned NimBLE-Arduino headers): itvl_min/itvl_max in
    //     1.25 ms units (16/32 -> 20/40 ms, NimBLE defaults), latency = 0,
    //     supervision_timeout in 10 ms units (400 -> 4000 ms). This 4 s value is
    //     the SETUP-phase timeout (it bounds the step-6 hello write); step 7 widens
    //     the *established* link to ~10 s so it survives the radio-busy window while
    //     this node later initiates a sibling central connect — the teardown-churn
    //     fix (2026-06-06). Keeping setup short preserves the bounded-write property.
    client->updateConnParams(16, 32, 0, 400);

    // 3. Resolve characteristics + read deviceId.
    NimBLERemoteService* svc = client->getService(SERVICE_UUID);
    NimBLERemoteCharacteristic* dataChar = svc ? svc->getCharacteristic(DATA_TRANSFER_CHAR_UUID) : nullptr;
    NimBLERemoteCharacteristic* infoChar = svc ? svc->getCharacteristic(DEVICE_INFO_CHAR_UUID) : nullptr;
    NimBLERemoteCharacteristic* peerChar = svc ? svc->getCharacteristic(PEER_RELAY_CHAR_UUID) : nullptr;
    if (!svc || !dataChar || !infoChar || !peerChar) {
        Serial.printf("[!NodeDiscovery] missing chars on %s\n", addr.c_str());
        teardownPeer(addr); return;
    }
    String peerDeviceId = "unknown";
    if (infoChar->canRead()) {
        std::string raw = infoChar->readValue();
        StaticJsonDocument<256> doc;
        if (deserializeJson(doc, raw.c_str(), raw.size()) == DeserializationError::Ok) {
            peerDeviceId = doc["deviceId"].as<String>();
        }
    }
    if (!client->isConnected()) { teardownPeer(addr); return; }
    if (peerDeviceId == "unknown" || peerDeviceId.length() == 0) {
        Serial.printf("[!NodeDiscovery] no deviceId from %s\n", addr.c_str());
        teardownPeer(addr); return;
    }
    Serial.printf("[NodeDiscovery] resolved peer %s (mtu=%u)\n",
                  peerDeviceId.c_str(), (unsigned)client->getMTU());
    if (peerNodeIdToUint16(peerDeviceId) == peerNodeIdToUint16(_localDeviceId)) {
        Serial.printf("[!NodeDiscovery] peer %s shares our node-id suffix 0x%04x — routing may misfire\n",
                      peerDeviceId.c_str(), (unsigned)peerNodeIdToUint16(_localDeviceId));
    }

    // 4. Create the transport, store it in the PeerLink (NOT yet published to the
    //    fan-out registry — black-hole guard). If the link was already torn down
    //    (a disconnect during step 3), drop the fresh pt and bail.
    auto* pt = new PeerTransport(
        peerDeviceId, peerNodeIdToUint16(peerDeviceId), peerNodeIdToUint16(_localDeviceId),
        [peerChar](const uint8_t* d, size_t n) { return peerChar->writeValue(d, n, false); },
        [this, peerDeviceId](const String& mid) { _router.markPeerDelivered(mid, peerDeviceId); },
        [this, peerDeviceId](const String& json) { _router.handlePeerInbound(peerDeviceId, json); });
    {
        xSemaphoreTake(_linksMux, portMAX_DELAY);
        auto it = _links.find(addr);
        if (it == _links.end()) {            // torn down already
            xSemaphoreGive(_linksMux);
            PeerTransport::scheduleDelete(pt);
            return;
        }
        it->second.deviceId = peerDeviceId;
        it->second.pt = pt;
        it->second.peerChar = peerChar;   // teardownPeer unsubscribe()s this
        xSemaphoreGive(_linksMux);
    }

    // 5. Subscribe to inbound notify (pt is owned by the PeerLink; teardownPeer
    //    unsubscribe()s peerChar — clearing this callback — before pt's deferred
    //    free, closing the RX-window UAF).
    if (!peerChar->subscribe(true,
            [pt](NimBLERemoteCharacteristic*, uint8_t* data, size_t len, bool) {
                pt->onRxFrame(data, len);
            })) {
        Serial.printf("[!NodeDiscovery] subscribe failed for %s\n", peerDeviceId.c_str());
        teardownPeer(addr); return;
    }
    if (!client->isConnected()) { teardownPeer(addr); return; }

    // 6. Send peer_hello WITH RESPONSE — guarantees the peripheral built its
    //    receive path before we publish + replay (its onWrite runs before the ATT
    //    response). Bounded by the BLE supervision timeout; on failure -> teardown.
    String helloId = String("peer_hello-") + _localDeviceId + "-" +
                     String(millis()) + "-" + String(esp_random());
    String peerHello = MessageParser::buildPeerHello(_localDeviceId, helloId);
    if (peerHello.length() > framecodec::MAX_PAYLOAD) {
        Serial.printf("[!NodeDiscovery] peer_hello too large — aborting %s\n", peerDeviceId.c_str());
        teardownPeer(addr); return;
    }
    std::vector<uint8_t> framed(framecodec::HEADER_LEN + peerHello.length());
    framecodec::encode(reinterpret_cast<const uint8_t*>(peerHello.c_str()),
                       (uint16_t)peerHello.length(), framed.data());
    if (!dataChar->writeValue(framed.data(), framed.size(), /*response=*/true)) {
        Serial.printf("[!NodeDiscovery] peer_hello write failed %s\n", peerDeviceId.c_str());
        teardownPeer(addr); return;
    }
    if (!client->isConnected()) { teardownPeer(addr); return; }

    // 7. Publish to the registry ATOMICALLY with the link's published flag (under
    //    _linksMux), so a concurrent teardownPeer either (a) claims BEFORE we
    //    publish -> we see !published below and bail (teardown already scheduled
    //    pt), or (b) claims AFTER -> it sees published + pt-in-registry and removes
    //    it from the registry before pt is freed. Replay runs OUTSIDE the lock.
    bool published = false;
    xSemaphoreTake(_linksMux, portMAX_DELAY);
    auto it = _links.find(addr);
    if (it != _links.end()) {
        it->second.published = true;
        _router.publishPeerTransport(peerDeviceId, pt);   // registry add under _linksMux
        published = true;
    }
    xSemaphoreGive(_linksMux);
    if (!published) return;             // torn down during step 6 — teardown owns pt
    // Count the link AFTER successful publish (pairs with decPeerLink in
    // teardownPeer's published-link block — exactly one inc per established link).
    incPeerLink();
    // Widen supervision now the link is established: the 4 s setup value (step 2b)
    // is too tight for an established link to survive while THIS node later parks
    // its radio initiating a *sibling* central connect (connect ~6 s + GATT
    // discovery + subscribe + hello). That starvation is the observed teardown-
    // churn — the healthy sibling hits 4 s supervision and drops mid-bring-up.
    // 1000 x 10 ms = 10 s. Guarded + best-effort: if the link just dropped or the
    // peer rejects the update, it stays at the setup value (no worse).
    // (2026-06-06 bring-up cleanup, minimal-first step.)
    if (client->isConnected()) client->updateConnParams(16, 32, 0, 1000);
    _router.replayQueueTo(peerDeviceId, pt);
    Serial.printf("[NodeDiscovery] peer %s up + published\n", peerDeviceId.c_str());
}

// _handlePeerNotifyMessage removed 2026-06-01: inbound peer messages now arrive
// reassembled by PeerTransport and are routed via MessageRouter::handlePeerInbound
// (which tags them with the source peer for split-horizon).

#endif // MULTI_HOP_ENABLED
