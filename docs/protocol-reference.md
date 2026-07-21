# BLE Mesh Wire Protocol — Reference

Single-page summary of every message type the system puts on the
BLE GATT data-transfer characteristic. Used as the canonical
specification for implementation, interoperability, and evaluation.

The full design rationale for each message family lives in:
- `docs/conflict-resilience-design.md` — parent-match,
  Merkle, sentinel resolution.
- `docs/sync-design-evolution.md` — the bugs that shaped the
  current protocol and the per-layer defence-in-depth contract.

---

## Transport

- **BLE GATT** with notify+write on a single data-transfer
  characteristic (UUID `BleConstants.dataTransferCharUuid`).
- **MTU**: phones request 512 bytes; ESP32 chunks larger payloads
  at `AppConstants.bleMessageMtu` (500 bytes after envelope
  overhead).
- **Framing** (Phase H, 2026-06-03): each message is wrapped in an
  **8-byte length-prefixed frame** before chunking — `MAGIC 0xF15C`,
  `VERSION`, `FLAGS`, `LENGTH` (uint16 BE, ≤ 8192), `CRC16`
  (CCITT-FALSE over the payload) — then the UTF-8 JSON. The receiver
  (`framecodec::Reassembler` on the ESP32, `FrameReassembler` on the
  phone) reads the header, accumulates exactly `LENGTH` bytes, checks
  the CRC, and emits; on a bad header/CRC or a truncated frame it
  **resyncs to the next magic** (a phantom-length guard prevents a lost
  chunk from head-of-line-blocking the next frame). The codecs are
  byte-identical Dart↔C++, pinned by the CRC vectors. This replaced the
  earlier length-less brace-depth / try-parse model (which silently
  desynced after one lost chunk — `sync-design-evolution.md` §12).
- **Direction**: phones send via the characteristic's write
  endpoint; ESP32 notifies on its outbound subscription.

---

## Common envelope

Every wire message is a JSON object with these top-level fields:

| Field | Type | Notes |
|---|---|---|
| `messageId` | string (UUIDv4) | Globally unique per message. Receiver-side LRU dedup keys on this. |
| `messageType` | string | One of the enum values below. |
| `senderDeviceId` | string | The originating phone's device id. The ESP32 routing filter relies on this being non-empty (see Bug 1 in `sync-design-evolution.md` §9.1). |
| `senderLamportClock` | int | Sender's Lamport clock at time of emission. |
| `timestamp` | ISO 8601 string | Sender's wall-clock at emission. Not used for ordering; preserved for provenance. |
| `ttl` | int | Initial value `5`. Decremented on each ESP32 hop via `MessageParser::buildHopForward`. Dropped at `ttl <= 0`. |
| `hopCount` | int | Initial value `0`. Incremented by `buildHopForward`. |
| `payload` | object | Message-type-specific. See below. |

---

## Message types

### `sync_request`

**Direction**: phone → ESP32.

**Purpose**: announces a phone's presence and triggers the ESP32 to
flush any **undelivered** queued messages back to it using
`QueuedMessage::deliveredTo` and `MessageQueue::getUndeliveredFor`.

**Payload**

```json
{
  "lastSyncTime": "ISO-8601 string or null",
  "knownDevices": [],
  "dataTypes": ["patients", "medical_records", "vital_signs"]
}
```

**Response**: ESP32 sends `ack` plus zero or more queued messages
of any type. `ack.payload.highestLamportSeen` carries the ESP32's
high-water-mark for backward compatibility with v3–v5 peers; modern
phones ignore it (Step 7 of the digest-driven design).

---

### `data_update`

**Direction**: phone → ESP32 → other phones. Symmetric: every phone
emits data_updates for local writes; ESP32 relays via fan-out + queue.

**Purpose**: ship one or more row creates / edits / deletes.

**Payload**

```json
{
  "dataType": "patients" | "medical_records" | "vital_signs",
  "operation": "update",
  "records": [
    {
      "patientId": "<uuid>",
      "firstName": "...",
      "...other content fields...": "...",
      "lamportTimestamp": 42,
      "originDeviceId": "<uuid>",
      "lastModifiedDeviceId": "<uuid>",
      "lastModifiedAt": "ISO-8601",
      "isDeleted": false,
      "parentLamport": 41,
      "parentRowHash": "<32-hex-char SHA-128>"
    }
  ]
}
```

`parentLamport` and `parentRowHash` are present on writes to
`patients` and `medical_records`. They are `null` on creates (no
parent version exists) and the sentinel value
`sentinelHash(local + branches)` on a manual conflict-resolution
write. `vital_signs` records carry neither field — vitals are
G-Set.

**Receive-side handling** is the decision tree documented in
`docs/architecture.md` §5.1: messageId dedup → structural-
duplicate guard → parent-match fast-forward → sentinel close →
otherwise queue as branch.

---

### `digest_announce`

**Direction**: phone → ESP32 → other phones. Periodic + on-tether
transition.

**Purpose**: announce the local Merkle root for each table so peers
can detect divergence and reconcile. (Phase G, 2026-06-03: a mismatch
now drives **manifest set-diff**, documented below — not the Merkle
walk, which is retained but dormant.)

**Payload (post-Phase C)**

```json
{
  "roots": {
    "patients": "<32-hex-char SHA-128 of Merkle root>",
    "vital_signs": "<32-hex-char SHA-128 of Merkle root>",
    "medical_records": "<32-hex-char SHA-128 of Merkle root>"
  }
}
```

An **empty-string root** for a table means "this peer has no rows
for this table". The receiver must treat empty as a valid signal
and trigger reconciliation (see Bug B in `sync-design-evolution.md`
§9.3). Pre-Phase-C wire format had each table hash inlined at the
payload root; receivers still accept that format for one release
window.

---

### Manifest reconciliation — `manifest_request` / `manifest_page` / `batch_row_request` / `batch_row_done`

**Direction**: initiator phone ↔ ESP32 ↔ responder phone. One table at a
time, cursor-paginated. **This is the live reconciliation path** (Phase
G); it replaced the Merkle walk below.

On a digest mismatch the initiator pulls the responder's per-row
`(rowId, leafHash)` **manifest** page by page, **set-diffs** it against
its own leaf hashes, and requests exactly the divergent rows. Set-diff
is key-addressed, so — unlike the path-addressed walk — it is immune to
tree-shape drift between phones with different row counts (see
`sync-design-evolution.md` §11.2).

`manifest_request` (initiator → responder):

```json
{
  "requestId": "<uuid>",       // paging-session id
  "table": "patients" | "medical_records" | "vital_signs",
  "afterId": "<rowId>" | null, // cursor; null = first page
  "limit": 32,                 // entries per page (responder clamps)
  "targetDeviceId": "<peer app device id>"
}
```

`manifest_page` (responder → initiator):

```json
{
  "requestId": "<uuid>",
  "table": "patients",
  "baseRoot": "<32-hex-char Merkle root at page time>",
  "afterId": "<rowId>" | null,     // the cursor this page answers
  "nextAfterId": "<rowId>" | null,
  "hasMore": true | false,
  "entries": [ { "rowId": "<uuid>", "leafHash": "<32-hex-char>" } ]
}
```

`baseRoot` guards against a mid-pull dataset change: if a later page's
`baseRoot` differs from the session's, the initiator restarts from page
0 under a fresh `requestId` — bounded by a **restart budget** (default
5) so a peer under sustained writes cannot livelock the pull
(`sync-design-evolution.md` §11.4). A page is also held to ≤ ~40
entries (~3.9 KB) to clear the relay reassembly buffer.

`batch_row_request` (initiator → responder) — the divergent rowIds, in
bounded batches:

```json
{
  "requestId": "<uuid>",
  "table": "patients",
  "rowIds": ["<uuid>"],
  "targetDeviceId": "<peer app device id>"
}
```

**Response**: one or more **byte-bounded** `data_update`s carrying the
requested rows (≤ ~3 KB each so they clear the relay buffer; see
`row_batcher.dart`), then:

`batch_row_done` (responder → initiator):

```json
{
  "requestId": "<uuid>",
  "table": "patients",
  "sentIds": ["<uuid>"],
  "missingIds": ["<uuid>"]   // rowIds the responder no longer holds
}
```

The pull settles — stamping the per-peer cooldown — once every
outstanding `batch_row_done` returns (or a request exhausts its
retransmits; the phone↔ESP leg carries no app-layer ACK, so every
request is retransmitted on silence up to a small bound).

---

> **Phase G: the Merkle walk below is dormant.** The
> `merkle_walk_request` / `merkle_walk_response` / `row_request`
> envelopes remain wired and relayed but are no longer driven on a
> digest mismatch — manifest reconciliation (above) replaced them. They
> are documented here for completeness and may be removed in a later
> release. The walk's path-vs-key fragility over random-UUID trees is
> what motivated the change (`sync-design-evolution.md` §11.2).

### `merkle_walk_request`

**Direction**: initiator phone → ESP32 → responder phone.

**Purpose**: ask the responder for the Merkle node at a specific
path in their tree, to bisect a divergent subtree.

**Payload**

```json
{
  "table": "patients" | "medical_records" | "vital_signs",
  "path": [0, 1, 0],
  "expected_node_hash": "<32-hex-char>"
}
```

`path` is a sequence of `0` (left) and `1` (right) bits starting
from the root. The empty path `[]` references the root itself.
`expected_node_hash` is the initiator's local node at that path —
included so the responder can short-circuit if the initiator's
view happens to be stale.

The walk is **stateless on both sides**. Every request is
self-contained; no per-session state is kept anywhere. A dropped
message terminates the walk silently and the next anti-entropy
round restarts it from the root.

---

### `merkle_walk_response`

**Direction**: responder phone → ESP32 → initiator phone.

**Purpose**: reply with the responder's node at the requested
path.

**Payload** — one of three shapes:

```json
// Internal node — both children exist
{
  "table": "patients",
  "path": [0],
  "left_hash": "<32-hex-char>",
  "right_hash": "<32-hex-char>"
}

// Leaf node
{
  "table": "patients",
  "path": [0, 1, 0],
  "leaf": {
    "row_id": "<uuid>",
    "leaf_hash": "<32-hex-char>"
  }
}

// Empty subtree (responder has no node at this path — peer's tree
// is shorter at this branch)
{
  "table": "patients",
  "path": [1, 1],
  "leaf": null
}
```

---

### `row_request`

**Direction**: initiator phone → ESP32 → responder phone.

**Purpose**: at a divergent leaf, ask the responder for the
**actual row content** so the initiator can apply or reconcile.

**Payload**

```json
{
  "table": "patients" | "medical_records" | "vital_signs",
  "row_id": "<uuid>"
}
```

**Response**: a normal `data_update` carrying that single row.
The responder constructs the data_update with a fresh `messageId`
(intentional — walks must not coordinate global ids). The
initiator's structural-duplicate guard (`SyncEngine.processDataUpdate`)
catches the case where the fulfilled row is already known locally
(see Bug D in `sync-design-evolution.md` §9.5).

---

### `ack`

**Direction**: ESP32 → phone.

**Purpose**: acknowledges receipt of a sender-initiated message.

**Payload**

```json
{
  "acknowledgedMessageId": "<uuid>",
  "status": "success",
  "highestLamportSeen": 1234
}
```

`highestLamportSeen` is preserved for v3–v5 wire compatibility;
phones at schema v7+ do not consult it.

---

### `digest_request` (legacy, no-op handler)

**Direction**: phone → ESP32 → other phones. **Retired when manifest reconciliation shipped.**

Pre-Phase-C, this was the request a phone sent when its digest
diverged from a peer's, asking for a full table re-send. The flat
re-send path was replaced by manifest set-diff; the intermediate positional
Merkle walk is retained but dormant. The constant +
no-op handler remain for one release window so a v3–v5 peer's
`digest_request` does not produce an "unknown messageType" error
flood on a Phase C receiver.

---

## ESP32 forwarding routing

The ESP32 `MessageRouter` dispatches by `messageType`:

| Type | Handler |
|---|---|
| `sync_request` | `handleSyncRequest` — registers phone, flushes undelivered queued. |
| `data_update` | `handleDataUpdate` — dedup, TTL, fan-out + per-peer mark, queue, multi-hop, ack. |
| `digest_announce` | `handleDigestRelay` — same shape as `handleDataUpdate` minus the lamport bump. |
| `digest_request` | `handleDigestRelay`. |
| `manifest_request` / `manifest_page` | `handleDigestRelay` (Phase G — **live** reconciliation). |
| `batch_row_request` / `batch_row_done` | `handleDigestRelay` (Phase G). |
| `merkle_walk_request` / `merkle_walk_response` / `row_request` | `handleDigestRelay` (**dormant** — superseded by manifest). |
| `ack` | Logged, no further routing. |
| `ping` | Silently accepted. |

`handleDigestRelay` is the workhorse: it covers every type that
needs dedup + fan-out + queue + multi-hop forward, without
touching `_highestLamportSeen` (digest-family messages don't
carry row state).

`getPhoneHandles(senderDeviceId)` excludes the originator from
fan-out. The empty `senderDeviceId` regression (Bug 1, Phase E)
defeated this filter and motivated the explicit `localDeviceId`
plumbing in `MerkleWalkCoordinator`.

---

## Hashing conventions

All hashes are **SHA-256 truncated to 128 bits**, hex-encoded
(32 chars). Chosen for cryptographic-strength collision resistance
at protocol scale while halving the wire-payload size compared
to full SHA-256. See `docs/conflict-resilience-design.md`
§5.4 for the bit-width vs energy Pareto analysis.

### `contentHash(fields)`

SHA-128 over a deterministic serialisation of the row's
non-sync-metadata fields, joined with `\x1f` (ASCII unit
separator). Used as:
- The leaf's content component (next).
- The `parentRowHash` an editor records.
- The input to the merge-commit sentinel.

DateTimes are normalised to UTC second precision before hashing
(patient leaf hashing — Drift's int-seconds storage codec would
otherwise drift across the wire round-trip).

### `leafHash(row_id, lamport, is_deleted, content_hash)`

```
leaf = sha128(row_id || ':' || lamport || ':' || ('1' if is_deleted else '0') || ':' || content_hash)
```

Cached on each row as `row_leaf_hash` and updated transactionally
on every write.

### `internalNode(left, right)`

```
internal = sha128(left_bytes || right_bytes)
```

`bytes` here are the 16 raw bytes of the truncated hash, not the
hex-encoded form.

### `sentinelHash(parent_hashes)`

```
sentinel = sha128(concat(sort_ascending(parent_hashes)))
```

Used by `ConflictResolutionService` when writing a manual merge to
encode "this resolution covers exactly these branches". A peer
that holds the same branch set recomputes the same sentinel and
recognises the resolution.

---

## Defence-in-depth summary

The protocol's correctness contract is layered. Each layer
enforces one invariant independently of the others. The matrix is
the empirical-validation discovery of Phase E (see
`docs/sync-design-evolution.md` §9.7 and
`docs/conflict-resilience-design.md` §14.4).

| Layer | Invariant | Mechanism |
|---|---|---|
| ESP32 queue | At-most-once delivery per (peer, messageId) | `QueuedMessage::deliveredTo` + `getUndeliveredFor()` |
| Phone transport | Inbound messageId processed at most once | LRU 200 × 10 min in `processDataUpdate` |
| Phone application | Structurally-identical (lamport, content, isDeleted) inbound never raises a branch | Short-circuit in per-table handlers |
| Outbound walks | Every envelope carries `senderDeviceId` | `localDeviceId` plumbed into `MerkleWalkCoordinator` |
| Display | Primary keys never surface as conflict choices | `_kHiddenFields` in `conflict_resolution_screen.dart` |
| Protocol | Empty digest roots trigger walks, not silent ignore | `handleDigestAnnounce` accepts `v is String` |

Each layer holds its own invariant. Together they make the system
robust to bugs in any single layer.
