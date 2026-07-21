# ESP32 Relay Integration Tests

Run these after flashing `relay` firmware. Requires 2 phones with the Flutter HMS app and 1 ESP32.

## Setup

- Flash: `pio run -e relay --target upload`
- Open Serial monitor: `pio device monitor`
- Install Flutter app on Phone A and Phone B

## Tests

### Test 1 — BLE Discovery
- [ ] Phone A discovers `ESP32-Mesh-Node` in the sync device list
- [ ] `deviceInfo` char returns `"deviceType":"esp32_relay"`

### Test 2 — Relay Routing (both phones online)
- [ ] Connect Phone A and Phone B to ESP32
- [ ] Create patient on Phone A
- [ ] Patient appears on Phone B within 10 seconds
- [ ] Serial: `[Router] Forwarding <id> to 1 phones`

### Test 3 — Store and Forward (offline queue)
- [ ] Disconnect Phone B
- [ ] Create 3 patients on Phone A
- [ ] Serial: `[Queue] Enqueued` appears 3 times
- [ ] Reconnect Phone B
- [ ] All 3 patients appear on Phone B within 15 seconds
- [ ] Serial: `[Router] Flushing 3 queued messages`

### Test 4 — Deduplication
- [ ] With both phones connected, trigger same sync twice
- [ ] Serial: `[Router] Dedup drop <id>` on second receipt
- [ ] Phone B receives the record exactly once

### Test 5 — Queue Expiry
- [ ] Temporarily set `MSG_QUEUE_TTL_MS` to `10000` in `config.h`
- [ ] Disconnect Phone B, create a patient on Phone A
- [ ] Wait 12 seconds
- [ ] Serial: `[Queue] Expired <id>`
- [ ] Reconnect Phone B — patient does NOT arrive
- [ ] Restore `MSG_QUEUE_TTL_MS` to `300000`

## Multi-hop Tests (mesh firmware only)

Flash: `pio run -e mesh --target upload` on 3 nodes.
Setup: Node-1 ↔ Node-2 ↔ Node-3. Phone A near Node-1, Phone B near Node-3 only.

- [ ] Phone A creates patient → Serial on Node-1: `Forwarding to 0 phones, peer send`
- [ ] Node-3 Serial: `Forwarding to 1 phones`
- [ ] Phone B receives patient within 15 seconds
- [ ] Received `hopCount` ≥ 2
- [ ] Resend same message → all 3 nodes show `Dedup drop`
