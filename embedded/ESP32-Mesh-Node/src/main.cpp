#include <Arduino.h>
#include <NimBLEDevice.h>
#include <esp_mac.h>

#include "config.h"
#include "MessageBuffer.h"
#include "FrameCodec.h"
#include <vector>
#include "MessageParser.h"
#include "DeduplicationCache.h"
#include "RoutingTable.h"
#include "MessageQueue.h"
#include "MessageRouter.h"
#include "EventEmit.h"
#ifdef MULTI_HOP_ENABLED
#include "NodeDiscovery.h"
#include "PeerTransport.h"
#include "Debug.h"
#endif

// ── Globals ───────────────────────────────────────────────────────────────────
static NimBLEServer*         pServer           = nullptr;
static NimBLECharacteristic* pDataTransferChar = nullptr;
static NimBLECharacteristic* pPeerRelayChar    = nullptr;  // ESP↔ESP framed relay
static String                gLocalDeviceId;

static MessageBuffer      gMsgBuffer;
static RoutingTable       gRouting;
static MessageQueue       gQueue;
static DeduplicationCache gDedup;
static MessageRouter*     gRouter = nullptr;

#ifdef MULTI_HOP_ENABLED
// NodeDiscovery is constructed after gRouter is set in setup().
static NodeDiscovery* gNodeDiscovery = nullptr;
// Scope B (2026-05-25): tracks peripheral-side peer connections so
// ServerCallbacks::onDisconnect can find the peer's deviceId from the
// dropped connHandle and remove its registered notify-send fn from
// the router. Populated by DataTransferCallbacks::onWrite when a
// peer_hello arrives; an incoming connection that never sends a
// peer_hello (i.e. a phone) leaves no entry here.
static std::map<uint16_t, String> gPeerHandleToDeviceId;
// 2026-06-01: peripheral-side per-peer reliable transports, keyed by the
// peer-central's connHandle so PeerRelayCallbacks::onWrite can route inbound
// frames and ServerCallbacks::onDisconnect can tear them down.
static std::map<uint16_t, PeerTransport*> gPeerHandleTransports;
// Routes a peer-relay-char write (central→peripheral frame) to its transport.
// Defined below DataTransferCallbacks; forward-declared for the peer_hello path.
void gRoutePeerRxFrame(uint16_t connHandle, const uint8_t* d, size_t n);
// Patch A (2026-05-20): tracks when the most recent peer scan was
// kicked off. The initial scan in setup() seeds this; loop() uses it
// to schedule the next re-scan at PEER_RESCAN_INTERVAL_MS cadence.
// Without this, a peer absent during the boot window would never be
// rediscovered (see docs/sync-design-evolution.md §10).
static unsigned long gLastScanStartMs = 0;
#endif

static unsigned long gLastLedToggle = 0;
static bool          gLedOn         = false;

// Runtime verbose [PeerRx] tracing — see src/Debug.h. Toggle live from the
// serial console with "pdbg1"/"pdbg0"; defaults off (PEER_RX_DEBUG_DEFAULT).
bool gPeerRxDebug = PEER_RX_DEBUG_DEFAULT;

// ── Test-mode Serial RX accumulator ───────────────────────────────────────────
// gTestMode itself lives in EventEmit.cpp so MessageRouter can share it.
static String _serialRxBuffer;

static void _drainSerial() {
    while (Serial.available()) {
        char c = (char)Serial.read();
        if (c == '\n' || c == '\r') {
            if (_serialRxBuffer.length() > 0) {
                std::string line(_serialRxBuffer.c_str());
                if (line == "pdbg1") {
                    gPeerRxDebug = true;
                    Serial.println("[Debug] peer-rx tracing ON");
                } else if (line == "pdbg0") {
                    gPeerRxDebug = false;
                    Serial.println("[Debug] peer-rx tracing OFF");
                } else {
                    gTestMode.feedLine(line);
                }
                _serialRxBuffer = "";
            }
        } else {
            _serialRxBuffer += c;
            // Bound against a no-newline flood (test-harness bug / line noise)
            // growing the buffer until it exhausts the heap (M-5).
            if (_serialRxBuffer.length() > 256) _serialRxBuffer = "";
        }
    }
}

// ── Transport: per-connection notify with flow control ────────────────────────
// Send ONE chunk to ONE phone, blocking on back-pressure instead of dropping it.
//
// NimBLE-Arduino's NimBLECharacteristic::notify() was the source of a tail-chunk
// drop on weak links (the Samsung at -81 dBm consistently lost the last chunk of
// a multi-chunk manifest_page). Two compounding flaws, confirmed against the
// pinned NimBLE-Arduino 1.4.3 headers:
//   1. It BROADCASTS each PDU to every subscriber (it loops m_subscribedVec, not
//      connHandle), so two tethered phones each carry ~2× the notify traffic.
//   2. It returns void — the mbuf-allocation failure that occurs when a slow
//      link's TX queue backs up is dropped silently through two layers
//      (ble_hs_mbuf_from_flat → NULL, then the discarded ble_gattc_notify_custom
//      return). The 12-entry default MSYS pool exhausts on the slow link and the
//      tail chunk simply never goes out.
// notifyChunk() instead targets the one connHandle via the (non-deprecated)
// lower-level ble_gatts_notify_custom(), and retries on mbuf/queue exhaustion so
// the sender blocks until the frame is accepted. Paired with a larger MSYS pool
// (-D CONFIG_BT_NIMBLE_MSYS1_BLOCK_COUNT=32 in platformio.ini).
static bool notifyChunk(uint16_t connHandle, const uint8_t* data, size_t len) {
    if (!pDataTransferChar) return false;  // precondition; sendToPhones guards too
    const uint16_t attHandle = pDataTransferChar->getHandle();
    // Retries are reserved for ONE failure mode: host mbuf-pool exhaustion
    // (om == NULL), the only way TX back-pressure surfaces here. ACL/controller
    // back-pressure does NOT — ble_l2cap_tx absorbs EAGAIN by queuing on the
    // connection's bhc_tx_q and returns 0 (verified vs NimBLE 1.4.3). So a
    // non-zero rc is STRUCTURAL (closed/invalid handle, security, EINVAL) and
    // retrying it would just stall the shared host task — e.g. 24×10 ms on a
    // dropped handle, blocking every healthy phone behind us in the fan-out
    // loop — so we give up on it at once.
    for (int attempt = 0; attempt < BLE_NOTIFY_MAX_RETRIES; ++attempt) {
        os_mbuf* om = ble_hs_mbuf_from_flat(data, static_cast<uint16_t>(len));
        if (om == nullptr) {
            delay(10);  // pool momentarily empty — let the controller drain, retry
            continue;
        }
        // ble_gatts_notify_custom consumes `om` on every path (verified vs
        // 1.4.3), so neither a structural failure nor a retry leaks.
        int rc = ble_gatts_notify_custom(connHandle, attHandle, om);
        if (rc == 0) return true;
        Serial.printf("[!TX] notify rc=%d handle=%u len=%u (structural, no retry)\n",
                      rc, connHandle, (unsigned)len);
        return false;
    }
    Serial.printf("[!TX] notify GAVE UP (mbuf pool) handle=%u len=%u\n",
                  connHandle, (unsigned)len);
    return false;
}

static bool notifyPeerFrame(uint16_t connHandle, const uint8_t* data, size_t len) {
    if (!pPeerRelayChar) return false;
    const uint16_t attHandle = pPeerRelayChar->getHandle();
    for (int attempt = 0; attempt < BLE_NOTIFY_MAX_RETRIES; ++attempt) {
        os_mbuf* om = ble_hs_mbuf_from_flat(data, static_cast<uint16_t>(len));
        if (om == nullptr) {
            delay(10);
            continue;
        }
        int rc = ble_gatts_notify_custom(connHandle, attHandle, om);
        if (rc == 0) return true;
        Serial.printf("[!PeerTx] notify rc=%d handle=%u len=%u\n",
                      rc, connHandle, (unsigned)len);
        return false;
    }
    Serial.printf("[!PeerTx] notify GAVE UP (mbuf pool) handle=%u len=%u\n",
                  connHandle, (unsigned)len);
    return false;
}

// ── Transport: notify one subscribed phone, chunked ───────────────────────────
// The router calls this once per phone in its routing table; each call now
// delivers ONLY to that phone's connHandle (see notifyChunk above), so there is
// no broadcast fan-out and no cross-phone dedup noise.
static void sendToPhones(uint16_t connHandle, const String& json) {
    if (!pDataTransferChar) return;
    // Scope B: 0xFFFF is the sentinel passed by NodeDiscovery's central-
    // side notify dispatch when routing a peer's notify through the
    // existing router handlers. Those handlers build an ack and call
    // _sendChunked → sendToPhones; we never want that ack to fan out
    // to phone subscribers (it would just generate dedup-noise on every
    // phone). Drop sentinel calls here.
    if (connHandle == 0xFFFF) return;

    // Frame the message (8-byte header + payload) and chunk the FRAMED bytes.
    // The receiver length-frames, CRC-checks, and
    // resyncs, so a dropped chunk costs one message, not the stream.
    if (json.length() > framecodec::MAX_PAYLOAD) {
        Serial.printf("[!TX] message %u B exceeds MAX_PAYLOAD %u — dropping\n",
                      (unsigned)json.length(), (unsigned)framecodec::MAX_PAYLOAD);
        return;
    }
    std::vector<uint8_t> framed(framecodec::HEADER_LEN + json.length());
    framecodec::encode(reinterpret_cast<const uint8_t*>(json.c_str()),
                       (uint16_t)json.length(), framed.data());
    const uint8_t* data = framed.data();
    size_t         len  = framed.size();

    // DIAG: outbound byte-level trace. Pairs with the receiver's
    // [BLE-peer] tail20 dump to localise where digest/ack bytes go bad —
    // at build ([Build] lines), here pre-notify, or in NimBLE transport.
    // freeHeap/maxAlloc snapshot the memory state at send time.
    Serial.printf("[TX] out len=%u freeHeap=%u maxAlloc=%u head='%.20s'\n",
                  (unsigned)len, (unsigned)ESP.getFreeHeap(),
                  (unsigned)ESP.getMaxAllocHeap(), json.c_str());

    // Chunk at BLE_NOTIFY_PAYLOAD (500 bytes), not BLE_MTU (512). NimBLE
    // silently truncates notify payloads to MTU - 3 bytes (ATT header),
    // so advancing by BLE_MTU per iteration drops 3 bytes per chunk.
    for (size_t offset = 0; offset < len; offset += BLE_NOTIFY_PAYLOAD) {
        size_t chunkLen = min(static_cast<size_t>(BLE_NOTIFY_PAYLOAD),
                              len - offset);
        // notifyChunk() builds the ATT HVN PDU directly from `data` via
        // ble_hs_mbuf_from_flat(). The previous approach (setValue +
        // notify()) wrote to the shared m_value buffer first — if a phone
        // GATT write arrived during the delay(20) yield and NimBLE updated
        // m_value with the write data before the next iteration, the send
        // carried corrupted bytes (the last ~5 bytes of every ack were heap
        // pointers from m_value's reallocated backing store). Sourcing the
        // mbuf straight from `data` bypasses m_value entirely.
        // (Per-chunk tail-hex DIAG removed: it ran on every
        // chunk for every phone, inflating the host-task stall window the
        // notify retry budget is tuned for. Framing + CRC superseded the
        // byte-level corruption hunt it was added for.)
        if (!notifyChunk(connHandle, data + offset, chunkLen)) {
            // A chunk was dropped (pool exhausted past the retry budget, or a
            // structural send error). Stop: the rest of this frame is now a
            // truncated frame at the receiver, which its phantom-length guard
            // resyncs past on the next frame's magic — so emitting the remaining
            // chunks would only waste the link. The next digest round re-detects
            // any gap.
            Serial.printf("[!TX] abort message to handle=%u after dropped chunk "
                          "at off=%u\n", connHandle, (unsigned)offset);
            return;
        }
        delay(20);
    }
}

// ── Link-aware advertising ────────────────────────────────────────────────────
// Total live BLE links = incoming/server connections + outgoing peer clients.
// Stop advertising at MAX-1 to keep a slot for a peer reconnect; restart below it.
// Driven by loop() polling + the server callbacks so a central-peer disconnect
// (which does not hit ServerCallbacks) is still picked up.
//
// We read NimBLE's REAL advertising state each call via isAdvertising() rather
// than caching it: the controller auto-stops advertising when a peripheral
// connection is accepted (the C++ layer never sees a stop call), so a cached
// "still advertising" flag goes stale and we'd skip the restart after a later
// disconnect — silently dropping discoverability. isAdvertising() returns
// ble_gap_adv_active() (host ground truth), so the auto-stop is observed and we
// only act when the real state differs from `want` — no thrash.
static void recomputeAdvertising() {
    NimBLEServer* srv = NimBLEDevice::getServer();
    if (!srv) return;
    size_t live = srv->getConnectedCount() +
                  (gNodeDiscovery ? gNodeDiscovery->centralClientCount() : 0);
    bool want   = live < (size_t)(CONFIG_BT_NIMBLE_MAX_CONNECTIONS - 1);
    bool isAdv  = NimBLEDevice::getAdvertising()->isAdvertising();
    if (want && !isAdv)      srv->startAdvertising();
    else if (!want && isAdv) srv->stopAdvertising();
}

// ── Server connection callbacks ───────────────────────────────────────────────
// Tags incoming peripheral connections as "peer" (an ESP32 that has
// also been discovered by our scan) vs "phone" (everything else).
// The tag is best-effort — the scan may not have run yet when the
// peer's central connects, in which case it's logged as "phone?" and
// the truth surfaces when (a) a sync_request arrives → real phone or
// (b) the connection cycles with our central trying to reach the
// same address → race symptom.
class ServerCallbacks : public NimBLEServerCallbacks {
    // Best-effort classify-on-connect. The high-address side's scan
    // already populated _knownAddresses, so its incoming peer shows
    // "Peer" immediately. The low-address side (Scope B's passive
    // role) doesn't scan/queue, so its _knownAddresses is empty for
    // peers — those connections initially log as "Phone?" and are
    // re-classified to "Peer" when the peer_hello write arrives a few
    // ms later. Two log lines per peer connect on the low side is the
    // tradeoff for avoiding wasted scan radio time.
    const char* _classify(const std::string& addr, uint16_t connHandle) {
#ifdef MULTI_HOP_ENABLED
        if (gPeerHandleToDeviceId.count(connHandle) > 0) {
            return "Peer";
        }
        if (gNodeDiscovery && gNodeDiscovery->isKnownPeerAddress(addr)) {
            return "Peer";
        }
#else
        (void)addr;
        (void)connHandle;
#endif
        return "Phone?";
    }

    void onConnect(NimBLEServer* pSrv, ble_gap_conn_desc* desc) override {
        std::string addr =
            NimBLEAddress(desc->peer_ota_addr).toString();
        const char* kind = _classify(addr, desc->conn_handle);
        Serial.printf("[BLE] %s connected: handle=%d addr=%s (slots %d/%d)\n",
                      kind,
                      desc->conn_handle,
                      addr.c_str(),
                      pSrv->getConnectedCount(),
                      CONFIG_BT_NIMBLE_MAX_CONNECTIONS);
        emitTestEvent("peer_connect",
                      String("handle=") + desc->conn_handle +
                      " addr=" + addr.c_str());
        digitalWrite(LED_PIN, HIGH);
        recomputeAdvertising();  // admit more only if below MAX-1 total links
    }

    void onDisconnect(NimBLEServer* pSrv, ble_gap_conn_desc* desc) override {
        std::string addr =
            NimBLEAddress(desc->peer_ota_addr).toString();
        const char* kind = _classify(addr, desc->conn_handle);
        Serial.printf("[BLE] %s disconnected: handle=%d (slots %d/%d)\n",
                      kind,
                      desc->conn_handle,
                      pSrv->getConnectedCount(),
                      CONFIG_BT_NIMBLE_MAX_CONNECTIONS);
        gRouting.remove(desc->conn_handle);
        gMsgBuffer.clear(desc->conn_handle);
#ifdef MULTI_HOP_ENABLED
        // Scope B: if this handle was a peer central (peer_hello had
        // registered a return-path send fn), drop that registration so
        // the router stops trying to notify a dead conn_handle. The
        // peer's own central-side disconnect handler (PeerCallbacks::
        // onDisconnect in NodeDiscovery.cpp) also fires, but that
        // cleans up the central-→-peripheral write side; this is the
        // symmetric cleanup for the peripheral-→-central notify side.
        auto it = gPeerHandleToDeviceId.find(desc->conn_handle);
        if (it != gPeerHandleToDeviceId.end()) {
            Serial.printf("[BLE] dropping peer transport for %s (handle=%d)\n",
                          it->second.c_str(), desc->conn_handle);
            auto pit = gPeerHandleTransports.find(desc->conn_handle);
            PeerTransport* pt = (pit != gPeerHandleTransports.end()) ? pit->second : nullptr;
            gRouter->removePeerTransport(it->second, pt);
            if (pit != gPeerHandleTransports.end()) {
                // Defer the delete to loop() — deleting here would block the
                // NimBLE host task on the TX-task teardown.
                PeerTransport::scheduleDelete(pit->second);
                gPeerHandleTransports.erase(pit);
                // Pairs with NodeDiscovery::incPeerLink() in the peer_hello
                // handler — exactly one dec per established peripheral link torn down.
                NodeDiscovery::decPeerLink();
            }
            gPeerHandleToDeviceId.erase(it);
        }
#endif
        if (pSrv->getConnectedCount() == 0) {
            digitalWrite(LED_PIN, LOW);
        }
        recomputeAdvertising();  // reopen slot now that a link dropped
    }
};

// ── dataTransfer characteristic callbacks ─────────────────────────────────────
class DataTransferCallbacks : public NimBLECharacteristicCallbacks {
    void onWrite(NimBLECharacteristic* pChar, ble_gap_conn_desc* desc) override {
        std::string val = pChar->getValue();
        const uint16_t connHandle = desc->conn_handle;
        // Framed reassembly: one write may complete 0..n messages.
        // gMsgBuffer wraps framecodec::Reassembler.
        gMsgBuffer.append(
            connHandle,
            reinterpret_cast<const uint8_t*>(val.data()),
            val.length(),
            [this, connHandle](const String& json) {
                handleDataTransferMessage(connHandle, json);
            });
    }

    void handleDataTransferMessage(uint16_t connHandle, const String& json) {
        BleMessage msg = MessageParser::parse(json);
        if (!msg.isValid) {
            Serial.printf("[!BLE] invalid message from handle=%d\n",
                          connHandle);
            return;
        }

        Serial.printf("[BLE] type=%s from=%s ttl=%d hop=%d\n",
                      msg.messageType.c_str(),
                      msg.senderDeviceId.c_str(),
                      msg.ttl,
                      msg.hopCount);

#ifdef MULTI_HOP_ENABLED
        // ── Scope B (2026-05-25): peripheral-side peer_hello handler ─
        // The central side of a peer pair writes peer_hello immediately
        // after subscribing to our notify. We extract its senderDeviceId
        // and register a return-path send fn so the router's existing
        // peer-fanout loop can push hop-forwards back to the peer.
        //
        // IMPLEMENTATION NOTE — how this peer return-path delivers:
        // NimBLE-Arduino's C++ NimBLECharacteristic::notify() has no
        // per-conn_handle overload (`notify(connHandle)` silently binds to
        // `notify(bool)` and fans out to every subscriber). Peer relay uses
        // notifyPeerFrame() so this return path targets the central peer's
        // connHandle and exposes mbuf/structural failures to PeerTransport.
        //
        // Don't relay peer_hello onwards — it's a 1-hop introduction.
        if (msg.messageType == MSG_TYPE_PEER_HELLO) {
            const String peerDeviceId = msg.senderDeviceId;
            // Validate senderDeviceId before
            // keying any state by it. Without this, an empty string
            // (buggy client) or a spoofed deviceId (impersonating an
            // existing peer) could clobber the route slot. Real ESP
            // peers always identify as "esp32-node-XXXX" per main.cpp
            // setup; phones use UUID-style ids and won't pass the
            // prefix check.
            if (peerDeviceId.length() == 0 ||
                !peerDeviceId.startsWith("esp32-node-")) {
                Serial.printf("[!BLE] rejected peer_hello: invalid "
                              "senderDeviceId='%s' (handle=%d)\n",
                              peerDeviceId.c_str(), connHandle);
                return;
            }
            gPeerHandleToDeviceId[connHandle] = peerDeviceId;
            // Guardrail: cap total peer links (central + peripheral). Reject
            // the incoming peripheral peer if we are already at the limit —
            // disconnect it immediately so it can retry once a slot frees.
            if (NodeDiscovery::peerLinkCount() >= PEER_MAX_LINKS) {
                Serial.printf("[BLE] at peer cap (%d) — rejecting peer %s (handle=%d)\n",
                              PEER_MAX_LINKS, peerDeviceId.c_str(), connHandle);
                pServer->disconnect(connHandle);
                return;
            }
            // Stand up the peripheral-side reliable transport for this peer.
            // peripheral→central is a targeted notify on PEER_RELAY_CHAR.
            if (gPeerHandleTransports.count(connHandle) == 0) {
                auto* pt = new PeerTransport(
                    peerDeviceId,
                    peerNodeIdToUint16(peerDeviceId),     // targetNode = the peer
                    peerNodeIdToUint16(gLocalDeviceId),   // selfNode = us
                    /*rawEmit*/ [connHandle](const uint8_t* d, size_t n) {
                        return notifyPeerFrame(connHandle, d, n);
                    },
                    /*onDelivered*/ [peerDeviceId](const String& mid) {
                        gRouter->markPeerDelivered(mid, peerDeviceId);
                    },
                    /*onComplete*/ [peerDeviceId](const String& json) {
                        gRouter->handlePeerInbound(peerDeviceId, json);
                    });
                gPeerHandleTransports[connHandle] = pt;
                // Publish + replay (split). The peripheral side is host-task-
                // serialized (gPeerHandleTransports + ServerCallbacks::onDisconnect
                // both run on the NimBLE host task), so no _linksMux is needed here.
                gRouter->publishPeerTransport(peerDeviceId, pt);
                gRouter->replayQueueTo(peerDeviceId, pt);
                // Count the link AFTER successful registration (pairs with
                // decPeerLink in onDisconnect's gPeerHandleTransports erase block).
                NodeDiscovery::incPeerLink();
            }
            Serial.printf("[BLE] handle=%d re-classified as Peer %s — "
                          "peer transport registered (relay char)\n",
                          connHandle, peerDeviceId.c_str());
            return;
        }
#endif

        if (msg.messageType == MSG_TYPE_SYNC_REQUEST) {
            gRouter->handleSyncRequest(connHandle, msg);
        } else if (msg.messageType == MSG_TYPE_DIGEST_ANNOUNCE ||
                   msg.messageType == MSG_TYPE_DIGEST_REQUEST ||
                   // Merkle message support: Merkle anti-entropy walk envelopes
                   // are pure metadata between two phones; the relay
                   // simply fans them out + queues them like a digest
                   // message and never touches _highestLamportSeen.
                   msg.messageType == MSG_TYPE_MERKLE_WALK_REQUEST ||
                   msg.messageType == MSG_TYPE_MERKLE_WALK_RESPONSE ||
                   msg.messageType == MSG_TYPE_ROW_REQUEST ||
                   // Phase G: manifest-exchange envelopes — relayed like
                   // the walk metadata above.
                   msg.messageType == MSG_TYPE_MANIFEST_REQUEST ||
                   msg.messageType == MSG_TYPE_MANIFEST_PAGE ||
                   msg.messageType == MSG_TYPE_BATCH_ROW_REQUEST ||
                   msg.messageType == MSG_TYPE_BATCH_ROW_DONE) {
            gRouter->handleDigestRelay(connHandle, msg);
        } else if (msg.messageType == MSG_TYPE_DATA_UPDATE) {
            gRouter->handleDataUpdate(connHandle, msg);
        }
        // ack and ping silently accepted (no relay action needed)
    }
};

#ifdef MULTI_HOP_ENABLED
// Route a central→peripheral peer frame (write on PEER_RELAY_CHAR) to the
// PeerTransport owning that connHandle. (Forward-declared up top.)
void gRoutePeerRxFrame(uint16_t connHandle, const uint8_t* d, size_t n) {
    auto it = gPeerHandleTransports.find(connHandle);
    if (it != gPeerHandleTransports.end()) it->second->onRxFrame(d, n);
}

// Peripheral-side callbacks for the dedicated peer-relay characteristic.
class PeerRelayCallbacks : public NimBLECharacteristicCallbacks {
    void onWrite(NimBLECharacteristic* c, ble_gap_conn_desc* desc) override {
        std::string v = c->getValue();
        gRoutePeerRxFrame(desc->conn_handle,
                          reinterpret_cast<const uint8_t*>(v.data()), v.length());
    }
    void onSubscribe(NimBLECharacteristic* /*c*/, ble_gap_conn_desc* desc,
                     uint16_t /*subValue*/) override {
        // Only real peers should subscribe. Scan-before-
        // connect means a peer's address is known before it subscribes; a
        // non-peer here is the residual race — log it, frames are still
        // filtered by targetNode so it can't poison a peer's stream.
        std::string addr = NimBLEAddress(desc->peer_ota_addr).toString();
        if (gNodeDiscovery && !gNodeDiscovery->isKnownPeerAddress(addr)) {
            Serial.printf("[PeerRelay] non-peer %s subscribed to relay char "
                          "(residual race)\n", addr.c_str());
        }
    }
};
#endif

// ── Setup ─────────────────────────────────────────────────────────────────────
void setup() {
    Serial.begin(115200);
    pinMode(LED_PIN, OUTPUT);
    digitalWrite(LED_PIN, LOW);

    // Build device ID from last 2 bytes of BT MAC address.
    uint8_t mac[6];
    esp_read_mac(mac, ESP_MAC_BT);
    char idBuf[32];
    snprintf(idBuf, sizeof(idBuf), "esp32-node-%02x%02x", mac[4], mac[5]);
    gLocalDeviceId = String(idBuf);

    Serial.printf("[Setup] Device ID: %s\n", gLocalDeviceId.c_str());
    // Build marker — lets the serial monitor confirm WHICH firmware is on this
    // board (a flash that lands on the wrong board looks identical otherwise).
    // Bump the tag whenever the transport changes. notifyChunk = per-connection
    // notify + flow control (2026-06-03); MSYS pool = 32.
    Serial.printf("[Setup] BUILD=mesh-bringup-fix2-2026-06-06 (compiled %s %s)\n",
                  __DATE__, __TIME__);

    // DIAG/verification: reset reason distinguishes a clean power-on from
    // a crash. After the unchunked-peer-write fix, a >509B hop-forward
    // must NOT produce TASK_WDT (== the self-deadlock reboot). Anything
    // other than POWERON/SW after a forward means we're not done.
    Serial.printf("[Setup] reset reason: %d (1=POWERON 3=SW 4=INT_WDT "
                  "5=TASK_WDT 6=WDT 8=BROWNOUT)\n",
                  (int)esp_reset_reason());

    // Create the MessageQueue mutex before any task can touch it (the per-peer
    // TX tasks are new concurrent writers).
    gQueue.begin();

    // Initialise MessageRouter with the sendToPhones transport function.
    gRouter = new MessageRouter(gLocalDeviceId, gRouting, gQueue, gDedup,
                                sendToPhones);

    // Initialise NimBLE stack.
    NimBLEDevice::init(DEVICE_NAME);
    NimBLEDevice::setMTU(BLE_MTU);

#ifdef MULTI_HOP_ENABLED
    gNodeDiscovery = new NodeDiscovery(*gRouter, gLocalDeviceId);
    // Create the _linksMux that guards the central-role PeerLink map before any
    // scan can queue a connect or any disconnect callback can fire (deferred client cleanup).
    gNodeDiscovery->begin();
#endif

    pServer = NimBLEDevice::createServer();
    pServer->setCallbacks(new ServerCallbacks());

    NimBLEService* pService = pServer->createService(SERVICE_UUID);

    // ── deviceInfo: Read-only, returns PeerDeviceInfo JSON for Flutter ────────
    NimBLECharacteristic* pDeviceInfoChar =
        pService->createCharacteristic(DEVICE_INFO_CHAR_UUID,
                                       NIMBLE_PROPERTY::READ);
    String info = String("{\"deviceId\":\"") + gLocalDeviceId +
                  "\",\"deviceName\":\"" DEVICE_NAME
                  "\",\"deviceType\":\"" DEVICE_TYPE
                  "\",\"lamportClock\":0}";
    // CRITICAL: do NOT use setValue(info.c_str()). NimBLE-Arduino's
    // templated setValue<T> overload binds to const char*, takes &s,
    // and writes sizeof(const char*) = 4 bytes of the pointer address
    // as the characteristic value — not the string contents. The bug
    // is silent because phones identify peers by BLE address and never
    // read this characteristic, so it stayed latent until peer-ESP↔ESP
    // pairing tried to consume it (4-byte garbage → JSON parse fails →
    // "Could not read deviceId" → connect loop).
    // Use the explicit (uint8_t*, size_t) overload to avoid the trap.
    pDeviceInfoChar->setValue(
        reinterpret_cast<const uint8_t*>(info.c_str()),
        info.length());

    // ── dataTransfer: Write + Notify — all message exchange ──────────────────
    pDataTransferChar =
        pService->createCharacteristic(DATA_TRANSFER_CHAR_UUID,
                                       NIMBLE_PROPERTY::WRITE |
                                       NIMBLE_PROPERTY::NOTIFY);
    pDataTransferChar->setCallbacks(new DataTransferCallbacks());

    // ── syncControl: Write-only, reserved ────────────────────────────────────
    pService->createCharacteristic(SYNC_CONTROL_CHAR_UUID,
                                   NIMBLE_PROPERTY::WRITE);

#ifdef MULTI_HOP_ENABLED
    // ── peerRelay: dedicated ESP↔ESP framed/ACKed transport ──────────────────
    // Write (central→peripheral) + Notify (peripheral→central). Phones never
    // subscribe/write it, so the phone protocol on dataTransfer is untouched.
    pPeerRelayChar =
        pService->createCharacteristic(PEER_RELAY_CHAR_UUID,
                                       NIMBLE_PROPERTY::WRITE_NR |
                                       NIMBLE_PROPERTY::NOTIFY);
    pPeerRelayChar->setCallbacks(new PeerRelayCallbacks());
#endif

    pService->start();

    NimBLEAdvertising* pAdv = NimBLEDevice::getAdvertising();
    pAdv->addServiceUUID(SERVICE_UUID);
    pAdv->setScanResponse(true);
    pAdv->start();

    Serial.println("[Setup] ESP32 BLE relay ready — advertising");

#ifdef MULTI_HOP_ENABLED
    // Initial 15-second discovery scan — a longer first sweep gives
    // co-booting peers a wide window to find each other. Subsequent
    // re-scans from loop() use the shorter PEER_RESCAN_DURATION_S so
    // the radio isn't tied up for 15s every interval.
    gNodeDiscovery->startScan(15);
    gLastScanStartMs = millis();
#endif
}

// ── Loop ──────────────────────────────────────────────────────────────────────
void loop() {
    _drainSerial();

    // Blink LED at 500ms when no phones are connected.
    if (pServer && pServer->getConnectedCount() == 0) {
        unsigned long now = millis();
        if (now - gLastLedToggle >= 500) {
            gLedOn = !gLedOn;
            digitalWrite(LED_PIN, gLedOn ? HIGH : LOW);
            gLastLedToggle = now;
        }
    }

#ifdef MULTI_HOP_ENABLED
    // Process peers queued by the scan callback on the NimBLE host thread.
    // Connecting here (on the Arduino loop task) avoids deadlocking the host task.
    if (gNodeDiscovery) {
        gNodeDiscovery->processPendingConnections();
    }

    // Perform deferred PeerTransport deletes here (off the BLE host task).
    PeerTransport::drainDeletes();
    // Perform deferred central-role NimBLEClient deletes here too (deferred client cleanup): a
    // host-task disconnect callback claims the link but defers deleteClient() to
    // this loop task so it can never free a client _connectToAddress is mid-setup on.
    if (gNodeDiscovery) gNodeDiscovery->drainClientDeletes();

    // Recompute advertising state each loop iteration so a central-peer disconnect
    // (which fires PeerCallbacks::onDisconnect in NodeDiscovery, not ServerCallbacks)
    // is picked up and a freed slot reopens advertising promptly.
    recomputeAdvertising();

    // Patch A (2026-05-20): periodic re-scan. NimBLE's scan->start()
    // implicitly restarts an ongoing scan (we pass isContinue=false),
    // and Patch C's address-dedup in NodeDiscovery::onResult means
    // already-connected peers are silently skipped on each re-scan —
    // so this is safe to call unconditionally on the interval. The
    // 5-second duration is short enough to share the radio with the
    // peripheral role (ESP32 can both advertise and scan but scanning
    // periods do block GATT writes briefly).
    if (gNodeDiscovery) {
        unsigned long now = millis();
        if (now - gLastScanStartMs >= PEER_RESCAN_INTERVAL_MS) {
            gNodeDiscovery->startScan(PEER_RESCAN_DURATION_S);
            gLastScanStartMs = now;
        }
    }
#endif

    delay(10);
}
