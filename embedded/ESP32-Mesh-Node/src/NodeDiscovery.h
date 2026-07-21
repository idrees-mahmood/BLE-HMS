#pragma once
#ifdef MULTI_HOP_ENABLED

#include <Arduino.h>
#include <NimBLEDevice.h>
#include <atomic>
#include <map>
#include <set>
#include <string>
#include <vector>
#include "freertos/FreeRTOS.h"
#include "freertos/semphr.h"
#include "config.h"
#include "MessageRouter.h"

class PeerTransport;  // src/PeerTransport.h — owned here, non-owning ref in router

// One per in-flight or established central-role peer link, keyed by scan address
// (known before connect; deviceId is only read mid-setup). Carries the evolving
// setup state so teardownPeer cleans up exactly what was reached.
//
// Lifetime: client/pt/peerChar are NON-OWNING. teardownPeer claim-copies the
// record out, erases it, and is the sole owner of the (deferred) frees. Do NOT
// add a destructor here — the claim-copy teardownPeer holds would then
// double-free the pointers it has already scheduled for delete.
struct PeerLink {
    std::string    address;
    String         deviceId;            // empty until char-read
    NimBLEClient*  client    = nullptr;
    PeerTransport* pt        = nullptr; // owned here until scheduleDelete
    NimBLERemoteCharacteristic* peerChar = nullptr; // notify sub deregistered in teardownPeer
    bool           published = false;   // true once in the router PeerRegistry
};

class NodeDiscovery : public NimBLEAdvertisedDeviceCallbacks {
public:
    // Scope B (2026-05-25): localDeviceId is needed so the central
    // side can stamp peer_hello messages with its own identity.
    NodeDiscovery(MessageRouter& router, const String& localDeviceId);

    // Start BLE scanning for peer ESP32 nodes.
    void startScan(uint32_t durationSecs = 10);

    // Stop scanning.
    void stopScan();

    // NimBLE callback: called when a device is advertised during scan.
    // Queues the device for deferred connection from loop() — never connects
    // directly from the scan callback thread to avoid NimBLE host task deadlock.
    void onResult(NimBLEAdvertisedDevice* advertisedDevice) override;

    // Process any peers queued by onResult. Call from loop().
    void processPendingConnections();

    // Quick check used by main.cpp's ServerCallbacks to tag a freshly
    // accepted peripheral connection as "peer connecting in central
    // role" vs "phone" — useful for log clarity when both sides race
    // each other during peer pairing.
    bool isKnownPeerAddress(const std::string& addr) const;

    // Central-role hardening:  the central-role peer state, replacing the old
    // unguarded _clients + _peerTransports maps. One PeerLink per scan address,
    // mutated only under _linksMux (the loop task creates/advances them in
    // _connectToAddress; the NimBLE host task tears them down via the disconnect
    // callback). teardownPeer is the SINGLE idempotent owner of erase + delete.
    // Public so the .cpp's PeerCallbacks can reach _links/_linksMux.
    std::map<std::string, PeerLink> _links;          // keyed by address
    mutable SemaphoreHandle_t _linksMux = nullptr;   // FreeRTOS mutex; created in begin()
    void begin();                                    // create _linksMux; call once from setup()
    void teardownPeer(const std::string& address);   // idempotent single teardown owner
    size_t centralClientCount() const;               // _links.size() under _linksMux
    void scheduleClientDelete(NimBLEClient* c);       // defer deleteClient to loop (Finding 1)
    void drainClientDeletes();                        // call from loop()

    // Total peer links on THIS node (central in _links + peripheral in
    // main.cpp's gPeerHandleTransports), tracked race-free across the loop +
    // host tasks. Incremented when a link is ESTABLISHED, decremented on
    // teardown. Used to enforce PEER_MAX_LINKS at both admission points.
    static std::atomic<int> _peerLinkCount;
    static int  peerLinkCount() { return _peerLinkCount.load(); }
    static void incPeerLink()   { _peerLinkCount.fetch_add(1); }
    static void decPeerLink()   { _peerLinkCount.fetch_sub(1); }

    // Patch C (2026-05-20): addresses we know about — either currently
    // pending connection or currently connected. Used by onResult to
    // skip redundant queue-pushes when the same advertised device shows
    // up twice in a scan window, and to skip re-connection attempts on
    // periodic re-scans (Patch A) for peers we are already linked to.
    //
    // Public so PeerCallbacks (in .cpp) can erase the entry on
    // disconnect — otherwise a peer that drops and re-advertises would
    // be filtered out permanently.
    std::set<std::string> _knownAddresses;

private:
    MessageRouter& _router;
    String         _localDeviceId;

    // Peers queued for connection (populated from scan callback thread).
    // Stores BLE address strings — the raw NimBLEAdvertisedDevice* is owned by
    // NimBLE and may be freed/reused after the scan callback returns.
    std::vector<std::string> _pendingPeers;

    // Spinlock protecting _pendingPeers / _knownAddresses against concurrent
    // access from the NimBLE scan + GAP callbacks (host task) and the Arduino
    // loop() task. mutable so the const isKnownPeerAddress() can lock it.
    mutable portMUX_TYPE _peersMux = portMUX_INITIALIZER_UNLOCKED;

    // NimBLEClients claimed by teardownPeer but freed on the loop task (Finding 1):
    // a host-task onDisconnect must never deleteClient() a client _connectToAddress
    // is mid-setup on. Guarded by _linksMux; drained by drainClientDeletes().
    std::vector<NimBLEClient*> _pendingClientDeletes;

    // Attempt to connect to a discovered peer by BLE address, stand up its
    // PeerTransport, and subscribe to its peer-relay characteristic.
    void _connectToAddress(const std::string& addr);
};

#endif // MULTI_HOP_ENABLED
