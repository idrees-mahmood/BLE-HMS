# ESP32 Mesh Node - Development Guide

## Overview

BLE store-and-forward relay node for the HMS Offline system. ESP32 nodes bridge phones that can't see each other directly over BLE. Two build targets: single-node relay and multi-hop mesh.

```
Phone A <--BLE--> [ESP32 Node] <--BLE--> Phone B
```

The ESP32 does not store patient data. It routes JSON messages between phones, queues messages for offline devices, and deduplicates to prevent routing loops.

---

## Source Files

| File | Purpose |
|------|---------|
| `src/main.cpp` | BLE server setup, GATT service, connection callbacks, main loop |
| `src/config.h` | UUIDs, message types, limits (must match Flutter `ble_constants.dart`) |
| `src/MessageParser.h` | JSON parsing, ACK builder, hop-forward builder |
| `src/MessageBuffer.h` | Reassemble chunked BLE writes (512-byte MTU) |
| `src/MessageRouter.h/.cpp` | Routing: sync_request handling, data_update forwarding, dedup, queue |
| `src/RoutingTable.h` | Tracks connected devices by connHandle and deviceId |
| `src/MessageQueue.h` | FIFO queue for offline phones (50 items, 5 min TTL) |
| `src/DeduplicationCache.h` | Ring buffer of last 512 message IDs |
| `src/NodeDiscovery.h/.cpp` | (mesh only) BLE scanning for peer ESP32 nodes |

---

## Build & Flash

```bash
cd embedded/ESP32-Mesh-Node

# Relay mode (single node)
~/.platformio/penv/bin/pio run -e relay --target upload

# Mesh mode (multi-hop, 2+ ESP32s)
~/.platformio/penv/bin/pio run -e mesh --target upload

# Serial monitor
~/.platformio/penv/bin/pio device monitor
```

---

## Serial Log Tags

| Tag | Source | What it logs |
|-----|--------|--------------|
| `[Setup]` | main.cpp | Device ID, MAC, config, heap, BLE init |
| `[BLE]` | main.cpp | Phone connect/disconnect, connection count, heap |
| `[RX]` | main.cpp | Every incoming BLE write: bytes, parsed fields |
| `[TX]` | main.cpp | Every outgoing notify: byte count, chunks |
| `[Router]` | MessageRouter | Sync request handling, data forwarding, dedup drops, ACKs |
| `[Routing]` | RoutingTable | Device add/remove, full table dump |
| `[Queue]` | MessageQueue | Enqueue, dequeue, expiry, queue fill level |
| `[Dedup]` | DeduplicationCache | Cache hits, adds, evictions |
| `[MsgBuf]` | MessageBuffer | Chunk reassembly, overflow, malformed JSON |
| `[Parser]` | MessageParser | Parse success/failure, ACK builds, hop forwarding |
| `[NodeDiscovery]` | NodeDiscovery | (mesh only) Peer scan, connect, disconnect |
| `[Status]` | main.cpp | 30-second status: uptime, connections, queue, heap |

### Filtering

```bash
~/.platformio/penv/bin/pio device monitor | grep Router
~/.platformio/penv/bin/pio device monitor | grep -E "Router|Queue|BLE"
```

---

## Testing with nRF Connect (no Flutter app needed)

1. Scan for `ESP32-Mesh-Node` in nRF Connect
2. Connect and find service `a1b2c3d4-e5f6-7890-abcd-ef1234567890`
3. Read characteristic `...567891` (Device Info) -- should return JSON with `deviceType: "esp32_relay"`
4. Subscribe to notifications on `...567892` (Data Transfer)
5. Write a sync_request JSON to `...567892`:
```json
{"messageId":"test-001","messageType":"sync_request","senderDeviceId":"nrf-test","senderLamportClock":0,"timestamp":"2026-01-01T00:00:00","ttl":5,"hopCount":0,"payload":{"lastSyncTime":null,"knownDevices":[],"dataTypes":["patients"]}}
```
6. Should receive an ACK notification back

---

## Testing with Flutter App

See `INTEGRATION_TESTS.md` for the full checklist. Quick test:

1. Flash relay firmware, open serial monitor
2. Open app on 2 phones, complete onboarding
3. Both phones: Sync screen > Start Scan > tap ESP32-Mesh-Node
4. Create patient on Phone A
5. Patient appears on Phone B within 10 seconds
6. Serial shows: `[Router] Forwarding ... to 1 phones`

---

## Configuration

All constants in `src/config.h`:

| Constant | Value | Purpose |
|----------|-------|---------|
| `BLE_MTU` | 512 | Max bytes per BLE chunk |
| `MSG_QUEUE_MAX_SIZE` | 50 | Max queued messages |
| `MSG_QUEUE_TTL_MS` | 300000 (5 min) | Queue message expiry |
| `DEDUP_CACHE_SIZE` | 512 | Seen message ID ring buffer |
| `DEFAULT_TTL` | 5 | Hop limit for messages |

### LED behaviour

| State | Meaning |
|-------|---------|
| Blinking (500ms) | Advertising, no phones connected |
| Solid on | At least one phone connected |

### Memory

- Base firmware: ~180 KB
- Per connection: ~8 KB
- Full queue: ~200 KB
- Safe threshold: Free heap > 50 KB
- Status report shows heap every 30 seconds

---

## UUID Alignment

These must match `mobile-app/lib/core/constants/ble_constants.dart`:

| Constant | UUID |
|----------|------|
| Service | `a1b2c3d4-e5f6-7890-abcd-ef1234567890` |
| Device Info | `...567891` |
| Data Transfer | `...567892` |
| Sync Control | `...567893` |

`DEVICE_TYPE` = `"esp32_relay"` must match `BleConstants.deviceTypeEsp32Relay` in Flutter.
