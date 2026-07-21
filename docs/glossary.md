# Glossary

Project-specific terminology, in alphabetical order. Cross-references
point to the primary document where the term is defined or used.

---

**Anti-entropy round.** A periodic background exchange where two peers
compare Merkle roots, then reconcile mismatches via manifest set-diff and
bounded row requests. The positional Merkle walk is dormant.
Driven by `AutoSyncScheduler` on a fixed cadence (~2 min
default). See `conflict-resilience-design.md` §5.

**Branch.** A non-applied row stored in `conflict_branches` because
its parent did not match the local row. Displayed in the conflict
resolution modal as a separate card. Cleared en masse when the user
resolves the conflict. See `architecture.md` §3 and §5.2.

**Bug 1 / A / B / C / D / E.** The six defects surfaced during the
2-phone hardware smoke test (2026-05-17 → 2026-05-19) that revealed
the layered defence-in-depth invariants described in
`sync-design-evolution.md` §9 and `conflict-resilience-design.md` §14.

**Conflict-pending.** Denormalised boolean column on `patients` /
`medical_records`. Equals `EXISTS(conflict_branches WHERE table_name = ?
AND row_id = ?)`. Kept in sync transactionally by
`ConflictQueueService`; periodically reconciled by
`ConflictReconciler` (defence against the denormalisation drifting).

**Conflict resolution screen.** The bottom-sheet modal that renders
every branch of a conflicted row side-by-side and lets the user pick
the merged value field by field. See
`conflict-resilience-design.md` §6.

**Content hash.** SHA-128 of the row's non-sync-metadata fields,
joined with `\x1f` separators, with DateTimes normalised to UTC
second precision. Used as the row's identity for the parent-match
check and as a component of the leaf hash. See
`protocol-reference.md` "Hashing conventions".

**Defence-in-depth.** The layered correctness contract that emerged
from Phase E: each protocol layer enforces one local invariant
independently of the others. See `protocol-reference.md`
"Defence-in-depth summary".

**Dedup (messageId).** Bounded LRU on the receiving phone keyed by
inbound `messageId`. 200 entries × 10-minute TTL. Short-circuits at
the top of `processDataUpdate`. Defends against the ESP32 queue
replay pattern. See `sync-design-evolution.md` §9.2.

**Digest announce.** A `digest_announce` message carrying one Merkle
root per syncable table. Triggers manifest reconciliation on the receiver if
any root mismatches local. See `protocol-reference.md` and §5 of
`conflict-resilience-design.md`.

**Empty root.** The Merkle root of an empty table. Encoded as the
empty string `''` on the wire. A legitimate "I have no rows for this
table" signal — receivers must treat empty as valid input and
trigger reconciliation (Bug B fix). See `sync-design-evolution.md` §9.3.

**Fast-forward.** The receive-side path where an inbound write's
parent matches the local row exactly. Applied silently — no branch,
no user prompt. See `architecture.md` §5.1.

**G-Set (Grow-only Set).** A CRDT where elements can only be added,
never removed or modified. Vital signs are modelled as a G-Set:
every measurement is an immutable row keyed by its own UUID; an
inbound write on an existing `vital_id` is rejected. Corrections
happen via a new row with `correctsVitalId` pointing at the row
being corrected. See `conflict-resilience-design.md` §4.2.

**Lamport clock.** Per-device monotonic counter that increments on
every local write and updates to `max(local, remote) + 1` on every
inbound message. Used to attach total ordering to writes, but **not**
used as the conflict resolution criterion (replaced by parent-match
in Phase A). See `architecture.md` §5.3.

**Last-Writer-Wins (LWW).** The conflict resolution strategy in the
**predecessor design** (Lamport → wall-clock → device-id cascade).
Retired in Phase A in favour of parent-match detection. See
`conflict-resilience-design.md` §1.

**Leaf hash.** SHA-128 of `row_id || lamport || is_deleted ||
content_hash`. The leaf node of the Merkle tree for each table.
Persisted on the row as `row_leaf_hash` so the tree build avoids
re-hashing on every anti-entropy round. See
`protocol-reference.md`.

**Live recipient.** A phone that received a message via the ESP32's
synchronous fan-out at the moment of enqueue. Pre-marked in the
queued entry's `deliveredTo` set so a later `sync_request` from
that phone does not replay (Phase E Bug E). See
`sync-design-evolution.md` §9.6.

**Merkle bisection.** A retained but dormant protocol where two peers descend
their trees along positional paths. Its projected cost is O(K · log N), but it
is not the live repair path because differing row sets can produce incompatible
tree shapes. See `conflict-resilience-design.md` §5.

**Merkle root.** The hash at the top of the per-table Merkle tree.
Identical roots on two peers prove every row in the table is
identical. Exchanged in `digest_announce` payloads.

**Merkle tree (per-table).** Binary tree of row hashes for one
syncable table. Built on demand by `MerkleTreeBuilder`, reads
cached `row_leaf_hash` values from disk. See
`merkle/merkle_tree.dart`.

**Parent-match.** The conflict detection mechanism. An inbound write
carries `parentLamport` + `parentRowHash` recording the version the
editor was looking at. On receive: if those match local, fast-forward;
else raise a branch. See `conflict-resilience-design.md` §4.

**Parent-row-hash.** The `parent_row_hash` column / field. Equals
the local row's `content hash` at the moment the user pressed save.
Null on creates. The sentinel value when the write is a manual
conflict resolution. See `conflict-resilience-design.md` §4.

**Per-peer delivery tracking.** The Phase E (Bug E) addition to the
ESP32 queue: each queued message records the set of device ids it
has already been delivered to (live or via prior sync_request
flush). `getUndeliveredFor(deviceId)` filters by this set. Mirrored
in `virtual_esp32_relay.dart`. See `sync-design-evolution.md` §9.6.

**Phase A / B / C / D / E.** The implementation phases of the
conflict-resilience work. A = detection, B = resolution UI, C =
Merkle anti-entropy, D = telemetry / evaluation evidence, E =
hardware-smoke-test findings.

**Reconciler.** `ConflictReconciler` — the periodic cache-health
job that recomputes `conflict_pending` from `conflict_branches`
contents. Defence against the denormalisation drifting.

**Ripple.** The compounding conflict scenario where one resolution
triggers another because a third device's edit arrived in the
window. Bounded in expected workflows to depth ≤ 3. See
`conflict-resilience-design.md` §7.

**Row leaf hash (cached).** See "Leaf hash". The `row_leaf_hash`
column persists the leaf so Merkle build doesn't re-hash on every
round. Nullable to allow pre-existing rows to defer recomputation
until the next write.

**Sentinel hash.** The `parent_row_hash` value written by a manual
conflict resolution. Computed as `sha128(sort_ascending(local_hash
+ branch_hashes))`. When a peer receives a write whose parent
matches the sentinel they would compute from their own branch set,
the resolution closes their conflicts automatically. See
`conflict-resilience-design.md` §7.

**Structural duplicate.** An inbound write whose row content,
Lamport, and `is_deleted` flag exactly match the local row. The
Phase E (Bug D) guard skips these silently — they're typically the
Merkle row-request fulfilment path returning a row the receiver
already has. See `sync-design-evolution.md` §9.5.

**Tether.** The phone-to-ESP32 BLE link, modelled as a state
machine in `TetherSession`. States: Idle → Searching → Tethered →
(Reconnecting / Disconnected on drop). See `architecture.md` "Always-on
Mesh Sync".

**Tombstone.** A soft-deleted row (`isDeleted = true`). Under the
predecessor LWW design, tombstones overrode every other write.
Under parent-match, a tombstone arriving with mismatched parent is
treated as a normal branch — the user sees "delete vs edit" as a
top-level binary choice in the resolution modal. See
`conflict-resilience-design.md` §4.3.

**Wire compatibility window.** A single-release period during
which a receiver accepts both the new and old wire format for a
given message. Used in Phase C to roll the digest_announce format
forward without breaking mixed-version fleets.
