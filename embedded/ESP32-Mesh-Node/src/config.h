#pragma once

// ── BLE UUIDs (must match Flutter's BleConstants exactly) ──────────────────
#define SERVICE_UUID            "a1b2c3d4-e5f6-7890-abcd-ef1234567890"
#define DEVICE_INFO_CHAR_UUID   "a1b2c3d4-e5f6-7890-abcd-ef1234567891"
#define DATA_TRANSFER_CHAR_UUID "a1b2c3d4-e5f6-7890-abcd-ef1234567892"
#define SYNC_CONTROL_CHAR_UUID  "a1b2c3d4-e5f6-7890-abcd-ef1234567893"
// 2026-06-01: dedicated inter-relay (ESP↔ESP) characteristic. Framed +
// ACKed reliable transport rides this; phones never subscribe/write it,
// so the phone protocol on DATA_TRANSFER_CHAR is untouched.
#define PEER_RELAY_CHAR_UUID    "a1b2c3d4-e5f6-7890-abcd-ef1234567894"

// ── Device identity ─────────────────────────────────────────────────────────
#define DEVICE_NAME "ESP32-Mesh-Node"
#define DEVICE_TYPE "esp32_relay"

// ── Message types (match Flutter's BleConstants) ────────────────────────────
#define MSG_TYPE_SYNC_REQUEST     "sync_request"
#define MSG_TYPE_DATA_UPDATE      "data_update"
#define MSG_TYPE_ACK              "ack"
#define MSG_TYPE_PING             "ping"
// Anti-entropy digest (docs/sync-design-evolution.md §3.3). Relayed
// like data_update — dedup, fan-out, queue-for-offline — but does NOT
// touch _highestLamportSeen because no row payload is carried.
#define MSG_TYPE_DIGEST_ANNOUNCE  "digest_announce"
#define MSG_TYPE_DIGEST_REQUEST   "digest_request"
// Merkle message support — Merkle anti-entropy walk envelopes. Relayed via
// the same fan-out + queue + multi-hop path as digest_announce /
// digest_request; the relay itself never inspects the payload (the
// initiator and responder phones own the walk state). Wire shape
// is documented in `docs/protocol-reference.md`.
#define MSG_TYPE_MERKLE_WALK_REQUEST  "merkle_walk_request"
#define MSG_TYPE_MERKLE_WALK_RESPONSE "merkle_walk_response"
#define MSG_TYPE_ROW_REQUEST          "row_request"
// Phase G (2026-06-03): manifest-exchange reconciliation replaces the
// Merkle walk for divergent tables. Same relay treatment as the walk
// envelopes — pure phone↔phone metadata the relay fans out + queues
// without inspecting the payload. A manifest_page is capped at ~40
// entries (~3.6 KB) to stay under MSG_BUFFER_MAX_BYTES.
#define MSG_TYPE_MANIFEST_REQUEST     "manifest_request"
#define MSG_TYPE_MANIFEST_PAGE        "manifest_page"
#define MSG_TYPE_BATCH_ROW_REQUEST    "batch_row_request"
#define MSG_TYPE_BATCH_ROW_DONE       "batch_row_done"
// Scope B (2026-05-25): asymmetric peer pairing. The central side of
// a peer pair writes a peer_hello immediately after subscribing to
// the peer's dataTransfer notify, so the peripheral side can register
// a return-path send fn (notify→central) keyed by the central's
// deviceId. Without this, only the central can push to the peer; the
// peripheral has no way to know who is on the other end of an
// accepted connection.
#define MSG_TYPE_PEER_HELLO           "peer_hello"

// ── Limits ──────────────────────────────────────────────────────────────────
// Requested ATT MTU during negotiation. BLE notifies can carry (MTU - 3)
// bytes of payload due to the ATT header. Chunking at 512 caused 3
// bytes per chunk to silently drop on the wire, so we chunk at a safer
// size. Must match Flutter's AppConstants.bleMessageMtu.
#define BLE_MTU              512
#define BLE_NOTIFY_PAYLOAD   500
// Max notify re-tries per chunk in sendToPhones' per-connection flow
// control. On a weak link (e.g. -81 dBm) the host mbuf pool / per-conn TX
// queue can be momentarily empty; notifyChunk re-allocates and re-sends up
// to this many times (10 ms apart) before giving up, so back-pressure
// BLOCKS the sender instead of silently dropping the tail chunk. 24 × 10 ms
// caps the worst-case stall at ~240 ms/chunk.
#define BLE_NOTIFY_MAX_RETRIES 24
// Per-phone-handle reassembly cap. The phone now byte-bounds every data_update
// to ~3 KB (mobile-app row_batcher.dart), so 4096 would normally suffice — but
// a single unsplittable record can encode above ~3.7 KB, and 8192 is cheap
// defense-in-depth: the buffer is a dynamic per-handle String (worst case
// 5 conns × 8192 = 40 KB + one transient ~8 KB parse doc), well under the
// ~110 KB maxAlloc headroom. 16384 would start crowding it / risk
// fragmentation, so 8192 is the sweet spot (after a 9-record ~4.5 KB
// data_update was discarded at 4096 on hardware).
#define MSG_BUFFER_MAX_BYTES 8192
// ── Phone↔ESP framing
// Frame = 8-byte header (magic F15C, ver, flags, uint16 len, CRC16) + payload.
// The codec constants (MAGIC, VERSION, HEADER_LEN, MAX_PAYLOAD, RX_BUFFER_MAX)
// live in src/FrameCodec.h (framecodec namespace) — dependency-free +
// native-tested. Defined there, not here, to avoid a macro/constexpr clash.
#define MSG_QUEUE_MAX_SIZE   50
#define MSG_QUEUE_TTL_MS     300000UL
#define DEDUP_CACHE_SIZE     512  // 512 gives headroom so a true mesh (triangle) backfill burst catches a message's duplicate before FIFO eviction; the flood is already TTL-bounded so this is efficiency, not a crash fix
#define DEFAULT_TTL          5

// ── Peer reliable transport (per-hop stop-and-wait ARQ, ESP↔ESP) ────────────
// 9-byte header: type, targetNode, seq, chunkIdx, chunkCount, + a 2-byte
// payloadLen. The payloadLen lets the receiver REJECT a truncated chunk (a
// low-MTU race that clips a notify) → ARQ retransmits once the MTU is
// established, instead of dispatching a partial JSON (2026-06-04). Must equal
// peer::FRAME_HEADER_LEN in PeerFrame.h.
#define PEER_FRAME_HEADER_LEN   9
// Peer relay sends via per-connection notifyPeerFrame() (ble_gatts_notify_custom).
// HARDWARE LIMIT (2026-06-04): an ESP that is the *central* of a peer pair only
// delivers the FIRST NimBLE MSYS mbuf block (~266 usable B) of an inbound
// notification — a larger notify arrives with its tail zero-padded (a 410-byte
// frame delivered 266 real bytes + NUL, breaking JSON reassembly). The phone
// path never hits this (the phone is the central there; flutter reassembles its
// own RX). So keep each whole peer frame (header + payload) within one block:
// 240-byte payload -> 249-byte frame, safely under ~266. Larger messages are
// split into multiple frames; the payloadLen guard + reassembler handle them.
#define PEER_CHUNK_PAYLOAD      240
#define PEER_ACK_TIMEOUT_MS     1500UL
#define PEER_MAX_RETRIES        3
#define PEER_TX_QUEUE_DEPTH     16
// Heap budget: each queued TxItem holds pointers to two heap Strings (the
// hop-forward JSON is bounded by MSG_BUFFER_MAX_BYTES=8192 but is typically
// ~1–2 KB). 16 deep × ≤2 peers is a transient burst buffer drained by the
// stop-and-wait ARQ; validate freeHeap on hardware before raising further.
#define PEER_TX_TASK_STACK      4096
// Priority 2: above the Arduino loop task (prio 1) so a busy loop can't inflate
// ACK latency and trigger spurious ARQ retransmits; still below NimBLE host (6).
#define PEER_TX_TASK_PRIO       2
#define PEER_COMPLETED_SEQ_RING 16
#define PEER_TX_TICK_MS         20
#define PEER_CONNECT_TIMEOUT_MS 6000UL   // bounded peer connect (one-per-loop)
// Boot default for the runtime-toggleable verbose [PeerRx] per-frame tracing
// (src/Debug.h). 0 = quiet at boot; flip on/off live from the serial console
// with "pdbg1"/"pdbg0" without reflashing. The [!PeerRx] embedded-NUL canary in
// PeerTransport.cpp is unconditional and unaffected by this flag.
#define PEER_RX_DEBUG_DEFAULT   0

// ── Multi-hop discovery cadence (MULTI_HOP_ENABLED only) ────────────────────
// Patch A (2026-05-20): the original single 15s boot-window scan
// silently sterilises any peer that wasn't powered and advertising
// during those 15 seconds. We now re-scan periodically so peers can
// join late (or re-join after a transient drop).
#define PEER_MAX_LINKS 2   // cap peer links per node (central + peripheral) so a node isn't overloaded by many peers in range
#define PEER_RESCAN_INTERVAL_MS 30000UL
#define PEER_RESCAN_DURATION_S  5

// ── Hardware ─────────────────────────────────────────────────────────────────
#define LED_PIN 2
