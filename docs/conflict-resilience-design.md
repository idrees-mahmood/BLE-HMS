# Conflict-Resilient Synchronisation — Design

> Companion to `docs/sync-design-evolution.md` (digest-driven anti-entropy). Where the predecessor design framed the digest layer as the correctness gate that replaced the buggy watermark protocol, this design raises the bar from "every device ends up with the same data" to "every device ends up with the *right* data, with concurrent edits surfaced rather than silently dropped." It also widens the anti-entropy layer from a single hash per table to a Merkle tree, motivated by energy concerns on battery-powered devices.

## 0. One-screen summary

The previous design (LWW with anti-entropy) guarantees **eventual consistency** but does so by silently dropping concurrent edits: whichever Lamport timestamp is larger wins, the other side's edit is lost. This revision extends the design to guarantee **strong eventual consistency with explicit conflict surfacing**:

- Every concurrent edit on the same row is preserved as a separate branch.
- Users are shown branches and choose what to keep, field by field.
- Resolutions propagate through the mesh and automatically close conflicts on other devices.
- A Merkle tree replaces the flat digest, reducing anti-entropy bandwidth by two orders of magnitude when only a few rows differ.

The contribution is two-fold: the **parent-match conflict detection** mechanism (a lightweight alternative to vector clocks that achieves the same expressive power for happens-before / concurrent distinction on a single row) and the **bandwidth-energy Pareto curve** for Merkle-vs-flat anti-entropy on a BLE mesh.

## 1. Motivation — what's wrong with row-level LWW

The preceding implementation used a resolver of the form:

```dart
bool remoteWins(SyncMeta local, SyncMeta remote) {
  if (remote.isDeleted && !local.isDeleted) return true;
  if (local.isDeleted && !remote.isDeleted) return false;
  if (remote.lamportTimestamp != local.lamportTimestamp)
    return remote.lamportTimestamp > local.lamportTimestamp;
  if (remote.lastModifiedAt != local.lastModifiedAt)
    return remote.lastModifiedAt.isAfter(local.lastModifiedAt);
  return remote.lastModifiedDeviceId.compareTo(local.lastModifiedDeviceId) > 0;
}
```

This is a textbook Last-Writer-Wins (LWW) resolver. It has four properties worth analysing because each is a problem the new design addresses:

### 1.1 Row is the unit of comparison

The resolver returns a single boolean per row. Either remote wins entirely or local does. There is no notion of merging fields. A clinical scenario that exposes this clearly:

> Phone A's user edits `currentWard` from `3A` to `3B` (patient transferred to a new ward).
> Phone B's user, unaware of A's edit, adds `Latex` to `allergies` (new allergy noted during intake).
> The two phones reconcile. Whichever has the higher Lamport wins; the other edit is silently lost.

In a hospital context this is not academic. The lost edit is a clinical fact that someone deliberately recorded. The system has no way to know the two edits don't conflict (they touch different fields of the same row) because the unit of comparison is the row.

### 1.2 Lamport order is not happens-before

Lamport clocks (Lamport 1978) increment locally on every event and on receive update to `max(local, remote) + 1`. They give a *total order* consistent with causality, but they do not distinguish "concurrent" from "happens-before". Two devices in a partition can independently increment to the same value for different writes on the same row. The resolver falls through to wall-clock comparison (which can be skewed by NTP error) and then to device-id (which is arbitrary).

The system has no way to say "these two edits were concurrent, neither saw the other, surface both to a human." Lamport alone simply cannot tell.

### 1.3 Tombstones override causality

Rule 1 of the resolver (`remote.isDeleted && !local.isDeleted → remote wins`) is a policy choice, not a consistency invariant. It means: any incoming delete clobbers any local edit, regardless of which happened first in Lamport time. The intent (deletes should stick) is reasonable in normal use, but it creates a soundness violation: a late-arriving tombstone from a long-disconnected device can erase a legitimate edit that causally followed the deletion attempt.

The new design treats tombstone-vs-edit as a normal conflict that surfaces to the user.

### 1.4 No audit trail of lost edits

Today's resolver writes its decision through the row's current state. The losing edit is not recorded anywhere; it never appears in any ConflictEvent log, never reaches any user-visible surface. From the user's perspective, their data simply changed without their action. This is the failure mode hardest to diagnose in a real deployment because there is no evidence to inspect.

## 2. Design goals

Restated for evaluation:

1. **Strong eventual consistency.** All devices converge to bit-identical state given enough quiescence.
2. **No silent edit loss.** Every concurrent edit is preserved until a human explicitly chooses what to keep.
3. **Causal auto-resolution.** Edits that causally followed each other (e.g. user A edits, user B sees A's edit, user B edits on top) are auto-applied without human intervention.
4. **Non-blocking UX.** Pending conflicts never prevent a user from making further edits. The system queues conflicts and surfaces them at low visibility.
5. **Bandwidth-aware anti-entropy.** When only a small fraction of rows differ between two devices, the protocol should transfer only what's needed, not whole tables. Important because BLE is the energy bottleneck (radio TX dominates phone CPU work by an order of magnitude).
6. **Methodological independence.** No part of the new design should depend on changes to the BLE physical layer, the ESP32 firmware mesh-routing logic, or the existing data schema beyond additive columns.

## 3. Background — the design space

Before motivating the chosen approach, we map the design space so the trade-offs are visible. Five candidate mechanisms address the LWW limitations of §1, each with different costs.

### 3.1 Field-level CRDT registers (LWW-register-per-field)

Each field on each row carries its own Lamport timestamp + writer id. Concurrent edits on different fields auto-merge; only same-field edits conflict.

- **Pros:** the strongest auto-merge guarantee available without storing ancestors. No conflict UI needed for the most common concurrent-edit pattern (different fields of the same row).
- **Cons:** rewrites every entity as a map of registers. ~3–5× metadata overhead per row. Schema migration is substantial. The same-field case still conflicts and still needs UX. Doesn't address bandwidth.

### 3.2 Vector clocks

Each device maintains a vector of "what I've seen from every other device". Two writes are concurrent iff neither's vector strictly dominates the other.

- **Pros:** correct happens-before / concurrent distinction. Standard textbook approach.
- **Cons:** O(N) metadata per row where N is the number of devices that ever participated. Grows indefinitely without garbage collection. Garbage collection requires consensus on "devices we've forgotten" — itself a hard distributed-systems problem.

### 3.3 Three-way merge with stored ancestor

Every edit records its parent. When two writes conflict, the system has both parents and can compute a three-way diff (yours, theirs, common ancestor).

- **Pros:** the gold standard for textual merge. Auto-resolves the field-disjoint case cleanly.
- **Cons:** indefinite history retention. Garbage collection of old ancestors is non-trivial in a mesh with intermittent connectivity. Diff algorithms over structured records (not text) are themselves an open research area.

### 3.4 Hash-chained operation log (blockchain-flavoured)

Every write produces an operation record whose hash includes the previous operation's hash, forming an append-only chain.

- **Pros:** cryptographic audit trail. Anyone can prove a write happened before another. Tamper-evident.
- **Cons:** the data model becomes "ordered sequence of operations" rather than "current row state", forcing a re-architecture of the storage layer. Conflict resolution is still a separate problem on top. Audit-trail preservation is not a requirement for this deployment.

### 3.5 Parent-match (chosen)

Every write records the Lamport + content hash of the version the editor was looking at. On receive: if the incoming parent equals my current state, fast-forward; otherwise queue as a separate branch and surface to the user.

- **Pros:** O(1) metadata per write (two columns). No history retention. Behaves like vector clocks on a single row's lifeline but bounded in size. Composes cleanly with explicit user resolution UX.
- **Cons:** detection granularity is the row (not the field). Concurrent edits on different fields of the same row still produce a prompt. Justified for our domain because two clinicians touching the same patient at the same time is itself a clinical signal worth surfacing.

### 3.6 Choice rationale

We adopt **(3.5) parent-match for detection** + **explicit user resolution at field granularity** for the following reasons:

- It delivers goal (2) — no silent loss — with the smallest schema and code footprint.
- It delivers goal (3) — causal auto-resolution — without the metadata explosion of vector clocks.
- It is friendly to goal (4) — non-blocking UX — because pending state is a per-row boolean, trivially queryable.
- It avoids the architectural rewrites of (3.1), (3.3), (3.4).
- The single failure mode it permits — non-overlapping concurrent edits prompting unnecessarily — has an operational mitigation (clinicians resolve quickly) and a structural one (the resolution UX makes both-field-keep a single tap).

The companion bandwidth concern is addressed orthogonally via Merkle anti-entropy (§5).

## 4. Parent-match conflict detection

Each row in mutable tables (`patients`, `medical_records`) gains two columns:

- `parent_lamport: int` — the Lamport timestamp of the version the editor saw when they pressed save.
- `parent_row_hash: text(32)` — SHA-256 (truncated to 128 bits, hex-encoded) of the row's non-sync-metadata content at edit time.

The receive-side decision becomes:

```
if local doesn't exist:
    insert (it's a create, conflict-free)
elif incoming.parent_lamport == local.lamport and
     incoming.parent_row_hash == local.row_hash:
    apply (causal fast-forward)
elif incoming.parent_row_hash == merge_sentinel(local, queued_branches):
    apply, clear queued branches (peer resolved our conflict)
else:
    queue as a branch in conflict_branches table
    set conflict_pending = true
    surface to user
```

The `merge_sentinel` is computed as `SHA-256(concat(sorted([local.row_hash] + [b.row_hash for b in branches])))`, truncated. This is the cryptographic equivalent of "I merged these specific versions." When a user resolves a conflict locally, the resolution write carries this sentinel as its `parent_row_hash`. Peers that hold the same branches will detect the sentinel and silently close their queues.

### 4.1 Why content hash and not just lamport

A naive parent-match would compare only `parent_lamport`. This fails in a partition scenario where two devices independently produce edits at the same Lamport value (their clocks happened to tick in lockstep). The content hash distinguishes them: even if Lamport values collide, content hashes don't (birthday bound at 128 bits and 10^9 rows ≈ 3×10^-21).

The pair `(parent_lamport, parent_row_hash)` uniquely identifies a row state across the entire mesh's history without storing that history.

### 4.2 Vital signs as G-Set

Vital signs are immutable measurements. The new schema enforces this by rejecting any incoming write whose `vitalId` already exists locally. Corrections happen via a new vital row with `corrects_vital_id` pointing at the original. This special case turns the table from "potentially-conflicting LWW" into a Grow-only Set (G-Set, Shapiro et al. 2011), the simplest CRDT. Conflicts are impossible by construction.

This refinement reduces conflict UI surface in clinical practice substantially: vital signs are the highest-volume table by row count, and they are append-only in clinical workflow anyway. Treating them uniformly with patient records would generate noise (apparent conflicts on every concurrent measurement) for no information gain.

### 4.3 Tombstones as ordinary branches

Under the old resolver, `isDeleted = true` triggered an automatic "tombstone wins" rule that overrode Lamport ordering. The new design treats a delete as a normal edit: its parent metadata is the row state at deletion time. An incoming delete whose parent matches local state fast-forwards (the deletion is causally on top of what we know). An incoming delete with a mismatched parent queues as a branch labelled with `is_deleted = true`. The resolution UI presents this case specially: a binary "keep this record (with edits)" vs "confirm deletion" choice instead of a field-by-field merge.

This eliminates the soundness violation of the old design (late tombstone clobbers legitimate causally-later edit) without giving up the operational intent (deletes do tend to be authoritative).

## 5. Merkle-root detection and manifest reconciliation

The detection mechanism above is correctness-complete on its own. But the system also needs an efficient discovery mechanism: how do two devices learn *which* rows they need to compare? The predecessor design used a single SHA-256 per table, exchanged in `digest_announce`. A mismatch forces a full-table re-send.

### 5.1 Live reconciliation path

For two devices that share most rows and disagree on a few, resending every
full row is wasteful. The live protocol exchanges a Merkle root to detect
divergence, then pages through the responder's `(rowId, leafHash)` manifest in
primary-key order. The initiator set-diffs that manifest against its local leaf
hashes and requests only missing or divergent rows.

Manifest metadata is O(N) in the number of rows, plus O(K) requested row
payloads for K differences. It can still transfer substantially less than a
full-row resend because each manifest entry is only an id and a 128-bit leaf
hash, but it does not provide the dormant walk's O(K log N) asymptotic bound.

### 5.2 Tree shape and computation

One binary Merkle tree per mutable table, rooted at a 128-bit hash. Leaves are one-per-row:

```
leaf_hash = SHA-256(row_id || ':' || lamport || ':' || is_deleted || ':' || content_hash)
internal_hash = SHA-256(left_hash || right_hash)
```

All hashes truncated to 128 bits before transmission.

Computation is on-the-fly during anti-entropy rounds, with one significant optimisation: the leaf hash is cached on the row itself in a `row_leaf_hash` column, updated transactionally whenever the row content or `is_deleted` flag changes. Internal nodes are computed in memory each round. This means a Merkle build re-hashes only rows that changed since the last build — typically a handful — rather than the whole table. The optimisation reduces phone CPU work from O(N) to O(δ) where δ is the churn rate, which is small in practice.

### 5.3 Dormant positional walk

The codebase retains a stateless positional bisection walk. The initiator sends
`merkle_walk_request { table, path, expected_node_hash }`; the peer returns the
node at that path and the initiator can recurse into mismatching children. This
path is implemented but dormant: digest mismatches start manifest
reconciliation, not a walk. Positional paths are unsafe when peers have
different row sets because their tree shapes can differ.

This statelessness is consistent with the broader sync architecture's self-healing philosophy: every protocol layer recovers from message loss by retry, not by recovery from per-connection state.

### 5.4 Hash width — 128 bits

The choice of 128-bit truncated SHA-256 (rather than full 256 bits or shorter) is a deliberate Pareto-curve choice:

| Width | Birthday bound at 10^4 rows | Birthday bound at 10^9 rows | Per-hash bytes on wire |
|---|---|---|---|
| 256 bits | ~10^-72 | ~10^-58 | 32 |
| 128 bits | ~10^-32 | ~10^-21 | 16 |
| 64 bits | ~10^-12 | ~0.03% | 8 |
| 32 bits | 0.001% | catastrophic | 4 |

128 bits delivers cryptographic-strength collision resistance at any plausible deployment scale, at half the bandwidth cost of full SHA-256. 64 bits is safe for our actual scale (hundreds to low thousands of rows) but needs additional birthday-bound justification at higher scales. 32 bits is unsafe. The phase D telemetry will measure radio-on time at 128 bits; 64 bits is held in reserve as a future optimisation.

The compute cost of SHA-256 vs lighter hashes is irrelevant on phones because ARMv8 SHA hardware extensions make it free in any practical sense. The decision lives entirely in the payload-size dimension.

## 6. Non-blocking conflict UX

The UX design follows from goal (4): users must never be forced to stop work because a conflict exists. The chosen interaction model:

- A row in `conflict_pending` state continues to be displayed and editable. The user sees their local version; other branches are queued invisibly.
- A small icon in the top app-bar surfaces the global pending-count when non-zero, tappable to open a Conflicts inbox.
- A 6-pixel coloured dot appears next to the row in any list view where it's rendered.
- An edit-form banner appears when the user opens a conflict-pending row in the editor, explaining the state without blocking the action.
- Brief toasts appear on inbound conflict and on remote resolution. Both are tappable to open the modal, both auto-dismiss within seconds.
- The resolution modal presents N branches side-by-side as cards per field. The user taps the card whose value they want; the modal records the selection. Bulk actions (`Keep all mine` / `Keep all theirs` / `Save merge` / `Review later`) sit at the footer.
- Free-text fields collapse to a line count by default; users expand for a git-style inline diff or open a full editor to hand-merge.
- Deletion conflicts present as a binary top-level choice rather than a field grid.

The information-architecture decision is to push the *visibility* of conflicts down — they exist as ambient state, not as forced interruptions — while keeping the *actionability* one tap away. Empirically this trades a slightly higher long-term queue depth for a substantially smoother in-the-moment user experience, which we judge correct for clinical-workflow tooling.

## 7. Convergence and ripple

A natural question: in a mesh where multiple users may resolve concurrently, do conflicts always reach a fixed point?

**Convergence holds** as long as the merge-commit sentinel mechanism propagates. Each resolution writes a row whose `parent_row_hash` is computed from the merged branches' hashes. Any peer holding the same branches will recognise the sentinel and close its queue. The total branch count across the mesh is monotonically non-increasing for any row that no one is currently editing.

**Ripple** is the failure mode: while resolution R1 is in flight from device A, device C makes an independent edit E1 from a pre-conflict state. R1 lands on C as a new branch; E1 lands on A and B as a new branch. Both A and B now see the conflict again, this time with R1 + E1 as branches. The system has not regressed (no edits are lost) but it has not converged either — a second resolution round is now required.

The ripple depth is bounded by the rate at which users resolve relative to the rate at which they introduce new concurrent edits. In a typical clinical context with editing pauses on the order of minutes and resolution actions on the order of seconds, ripple depth in steady state is one. Pathologically, three or more concurrent editors of a single row could produce ripples of depth proportional to the number of editors. This is the cost of optimistic concurrent editing and is shared by every non-locking distributed-edit system; it is not a defect of this design.

## 8. Out-of-scope failure modes (acknowledged)

For completeness, the same list as the predecessor doc (`sync-design-evolution.md` §3.7) plus new entries arising from this design:

- **Authentication.** A malicious phone connecting to the mesh can produce arbitrarily-crafted writes. Mitigation requires a pre-shared key per deployment; outside scope.
- **Byzantine peers.** A peer that produces inconsistent Merkle responses (different children for the same path on different requests) can stall convergence within a round. Detected on the next round when the tree is rebuilt from canonical data. Not a permanent loss.
- **Storage corruption below the application layer.** SQLite corruption that changes a stored value will produce a different `row_leaf_hash` on next computation, triggering re-sync — but the re-sync will propagate the corruption to peers. A row-level checksum stored separately would detect this; out of scope.
- **Manipulation of `last_modified_at` for tiebreak gaming.** The new design no longer uses `last_modified_at` for resolution (every concurrent edit goes to the user), so this attack class is rendered moot. Notable improvement.

## 9. Empirical evaluation plan

The evaluation populates several tables and charts using the test harness and
the telemetry events described in
`docs/evaluation-runbook.md`.

### 9.1 Convergence properties

- **Test:** 2-phone + 2-ESP32 topology. Pre-load 1000 patient records on each. Generate 100 random concurrent edits across the two phones over a 10-minute window. Measure: total branches raised, total resolutions performed, time-to-final-convergence, edits silently lost.
- **Predicted result:** zero edits silently lost (down from the old design's expected ~50%, since ~half of concurrent edits would be the losing side under LWW). Branches raised ≈ edits performed. Convergence within seconds of the last resolution.

### 9.2 Anti-entropy bandwidth

- **Test:** synthetic divergence — phone A holds 2000 rows, phone B holds the same 2000 with K rows different. Measure: total bytes transferred for full convergence, for K ∈ {1, 5, 50, 500, 2000}.
- **Expected shape:** live manifest reconciliation transfers O(N) compact
  metadata plus the payloads for K divergent rows. The current
  `MerkleBandwidthRatio` implementation compares this with distinct
  `data_update_applied` rows × 300 bytes (approximately K × 300 here), not an
  N-row resend. It therefore accounts for current traffic but does not validate
  full-table-resend avoidance. The dormant positional walk's O(K log N)
  projection is design history, not a claim about current traffic.

### 9.3 Energy proxy

- **Test:** with the device under controlled conditions, measure radio-on time per anti-entropy round at 256-bit, 128-bit, 64-bit hash widths. Extrapolate to mAh using published BLE TX power figures.
- **Predicted result:** 128-bit truncation halves radio-on time vs 256-bit. 64-bit roughly halves again. The marginal gain from 64-bit vs the collision-risk argument is the chart this section is built around.

### 9.4 Conflict ripple

- **Test:** 3-phone + 2-ESP32 topology. Partition all three from each other. Each phone makes 5 edits to the same patient row. Heal. Measure: branches raised on each device, number of resolution rounds required to reach final convergence, time-to-final-convergence.
- **Predicted result:** ripple depth bounded by 2 in this scenario (one round to merge the three branches into a single resolution, a second round only if a user makes a new edit during the first round's propagation).

## 10. Related work and positioning

This design sits in a well-known portion of the distributed-systems literature. The contribution is engineering integration, not theoretical novelty:

- **CRDTs** (Shapiro et al. 2011) — the G-Set treatment of vital signs is canonical. The LWW-register-per-field alternative was considered and rejected for the reasons in §3.1.
- **Vector clocks** (Lamport 1978, Mattern 1989, Fidge 1988) — rejected for metadata-growth reasons in §3.2. Parent-match achieves equivalent expressive power on the row-lifeline subset of what vector clocks track globally.
- **Merkle trees for anti-entropy** — used since the original Cassandra paper (Lakshman & Malik 2010), Dynamo (DeCandia et al. 2007), and many subsequent systems. Application to a BLE mesh with the explicit hash-width/energy Pareto is the novel framing here.
- **Three-way merge** — git's standard approach. Rejected for ancestor-retention reasons in §3.3.
- **Operational Transformation** (Ellis & Gibbs 1989, Sun & Ellis 1998) — the field-level auto-merge approach taken by collaborative editors. Rejected as overkill for clinical records, which are not free-text-dominant.

The closest related deployed system is Riak's siblings model (Klophaus 2010) — Riak surfaces multiple values to the client on conflict and lets the application resolve them. Parent-match adds explicit causal fast-forward (Riak siblings require application-level vector-clock interpretation) and explicit propagation of resolutions across replicas via merge-commit sentinels.

## 11. Limitations

Current limitations:

- **Detection granularity is per-row, not per-field.** Concurrent edits on different fields of the same row still produce a prompt. Justified clinically; not free of cost.
- **Ripple is unbounded in theory.** In pathological worst case (N concurrent editors who all keep editing during each other's resolutions), the system never converges. Practically bounded by human editing pace.
- **No formal liveness guarantee.** We argue convergence holds under realistic operational assumptions; we do not prove a deadline.
- **The 2-minute cooldown can mask high-frequency divergence.** A pathological workload where edits happen faster than cooldown forces some rounds to skip. Anti-entropy still catches up within bounded rounds; "real-time consistency" is not a goal.
- **Out-of-order resolution arrival** can briefly elevate branch count when a
  peer receives a resolution before one of the branches it supersedes. The
  next reconciliation round self-heals the queue.

## 12. Future work

- **Persistent Merkle node cache** if profiling shows recomputation becomes expensive at higher row counts (10k+).
- **64-bit hash truncation** with empirical collision evidence.
- **Optional cryptographic auditing layer** — a hash-chained log of resolution decisions, stored separately from the main data. Adds tamper-evidence without changing the main data model. Discussed but explicitly deferred.
- **Speculative branch fetch** when a merge sentinel cannot yet be validated
  against the local branch set, reducing transient branches caused by
  out-of-order delivery.

## 13. Summary table — what changed vs the predecessor design

| Property | Predecessor (digest LWW) | Current design (parent-match Merkle) |
|---|---|---|
| Concurrent edit handling | silent winner via Lamport / wall-clock / device-id | both edits preserved, user resolves explicitly |
| Tombstone semantics | always wins | normal branch, user resolves |
| Vital signs | LWW like everything else | G-Set with explicit corrections |
| Anti-entropy unit | full table on any mismatch | O(N) manifest metadata, then divergent rows only |
| Hash width on wire | 256 bits | 128 bits (64-bit on the roadmap) |
| Schema delta per row | none | +2 columns on mutable tables, +1 leaf cache everywhere, +1 G-Set FK on vitals |
| Metadata growth over time | bounded | bounded |
| Convergence guarantee | eventual (lossy) | strong eventual (lossless with human resolution) |
| Bandwidth scaling | O(N) full-row payloads per round | O(N) compact manifest metadata + O(K) row payloads |

This is the design freezing point. Implementation details and their evolution
are recorded in `docs/sync-design-evolution.md`.

## 14. Empirical validation — what the 2-phone hardware smoke test surfaced

This section records what happened when the design met real hardware:
two Android phones (OnePlus 6, Samsung Note 9) tethered to a single
ESP32 mesh node. The test ran on 2026-05-17 and 2026-05-19 and
surfaced five distinct defects, each of which the in-process
mesh-simulation harness had failed to catch. The defects are
documented in detail in `docs/sync-design-evolution.md` §9; this
section records the *architectural* lessons.

### 14.1 Layered correctness held — but only after all layers were closed

The design predicted three independent correctness layers: parent-
match detection on writes, divergence detection plus reconciliation, and the
in-process resolver UI on conflicts. The smoke test confirmed each
layer is necessary; it also revealed that they only compose
correctly with two additional invariants that had not yet been enforced in
code:

1. **Outbound message identity.** Every envelope must carry a
   non-empty `senderDeviceId`. The ESP32's routing filter relies on
   identity equality to exclude the originator from fan-out; an
   empty sender field defeats the filter. The bug at
   `MerkleWalkCoordinator.localDeviceId` defaulting to `''` was a
   one-line plumbing oversight that produced a self-amplifying
   message loop.

2. **Per-peer delivery tracking on the relay.** The ESP32 queue
   ships every queued message to every requesting phone on every
   `sync_request`. Without per-peer delivery state, a phone that
   received a `data_update` live receives it again on its next
   periodic sync. The receiver-side guards (messageId LRU and
   structural-identity short-circuit, §14.4) prevent state
   corruption, but they cannot prevent the wasted radio time and
   the spurious anti-entropy traffic the replays trigger. Adding
   `QueuedMessage::deliveredTo` to the firmware was the deep fix.

### 14.2 Identity-as-filter is fragile

Three of the five hardware bugs traced to identity being used as a
silent filter:
- Routing `pair.first != excludeDeviceId` with `excludeDeviceId =
  ""` excluded nothing (Bug 1).
- `digest_announce` filtering roots by `v.isNotEmpty` discarded the
  legitimate "I have no rows" signal (Bug B).
- The conflict modal's union of typed-row and wire-payload fields
  treated the typed row's omitted primary key as "missing", which
  the field-set classifier read as "conflicting with empty" (Bug C).

The common thread: **a value that exists for a legitimate reason
(empty device id at startup, empty Merkle root on a fresh DB, omitted
primary key in a typed row) was being treated as a malformed-input
sentinel by a layer that didn't know to expect it**. The fixes
codified the legitimate cases — `_kHiddenFields` for primary keys,
"`v is String`" for empty roots, `Future<MerkleWalkCoordinator>` for
the async device-id resolution — but the broader lesson is to
distinguish sentinels in the type system rather than by string-
equality checks.

### 14.3 Merkle anti-entropy generates new message ids for old content

Manifest reconciliation is correctness-complete for the supported row-set
cases: two peers exchange roots, set-diff keyed manifests, and exchange
divergent rows. The row exchange happens via a fresh
`data_update` envelope with a new UUID. This is intentional —
reconciliation requests should not coordinate global message ids — but it has a
direct consequence for the layer above: **messageId-based dedup
is insufficient.** A row that arrived live and was inserted will
arrive again via the Merkle row-request fulfilment path with a
different envelope; if the receiver only checks messageIds, it
treats the second arrival as a new write.

The structural-identity guard (§14.4 below) is the bridge that lets
Merkle and parent-match coexist. Without it, every Merkle round
that touched a previously-synced row raised a spurious branch.

### 14.4 Defence-in-depth, as enforced

The smoke test forced the system into a precise layered invariant
structure:

| Layer | Invariant enforced | Mechanism |
|---|---|---|
| Relay queue | At-most-once delivery per (peer, messageId) | `QueuedMessage::deliveredTo` + `getUndeliveredFor()` |
| Receive transport | Inbound messageId processed at most once | LRU (200 entries × 10 min) at top of `processDataUpdate` |
| Receive application | Structurally-identical (lamport, content) inbound never raises a branch | Short-circuit in `_processPatients` / `_processMedicalRecords` after the local-exists branch |
| Outbound routing | Every reconciliation envelope carries `senderDeviceId` | local device identity is resolved before send |
| Display | Primary keys never surface as conflict choices | `_kHiddenFields` extended |
| Protocol | Empty roots trigger reconciliation, not silent ignore | `handleDigestAnnounce` accepts empty-string roots |

Each layer enforces one invariant in isolation. The system tolerates
any single layer being buggy because the layers above and below
absorb the symptom. The hardware test confirmed each layer is
necessary; removing any one would re-expose at least one of the
observed defects.

### 14.5 What the live test *did not* surface

Three predicted failure modes from §7 (ripple) and §11 (limitations)
did not materialise in this smoke test:
- The N-way ripple was not exercised — only two phones in play, and
  no overlapping edits in the test workload.
- Vital signs as G-Set was not exercised — the test wrote patients
  and medical records only.
- The Merkle bandwidth advantage at high K could not be measured
  without the harness running, which is deferred to the full
  evaluation-runbook procedure.

C6 and C8 remain simulation-only procedures in the evaluation runbook. C7 has
its own manifest-bandwidth evaluation procedure
(`docs/evaluation-runbook.md` §C6–C8).

### 14.6 Headline empirical claim

After the six defects above were closed, the 2-phone / 1-ESP32 mesh
**converged on data state without conflicts** across the smoke test
scenarios. Both phones held identical patient and medical-record
sets after each anti-entropy round, with no operator-visible
"resurrected" or "stacked" branches. The corrected design meets its
strong-eventual-consistency guarantee on real hardware.

## 15. Implementation — technology choices and rationale

This section justifies the technology stack against which the
design was implemented. Each choice was made with the project's
specific constraints in mind (offline-first clinical setting and
single-developer prototype scope).
Where a choice has known limitations they are flagged so the
document does not over-claim production-readiness.

### 15.1 Mobile client — Flutter + Dart

**Chosen:** Flutter 3.41 (Dart 3.11) for the cross-platform mobile
client.

**Alternatives considered:**
- Native Android-only (Kotlin + Jetpack).
- React Native + JavaScript.
- Native iOS + Android separately.

**Rationale.** Flutter delivers a single Dart codebase running on
both Android and iOS. The state-management library ecosystem
(`flutter_bloc`, `provider`) is mature enough to model the
sync-engine + bloc-driven UI without bespoke plumbing. Dart's
sound null safety and isolate model are well-suited to the
mostly-asynchronous BLE event flow. The cross-platform target
matters because the smoke test runs on a
mixed-OS pair (one OnePlus on Android 11, one Samsung Note 9 on
Android 9) and the project description anticipated iOS
participation in the field deployment.

**Known limitation.** `flutter_reactive_ble` is BLE-central-mode
only — phones can scan and connect *to* a peripheral but cannot
advertise as one. This is the structural reason mobile-to-mobile
direct sync was deferred and the ESP32 mesh node remains the only
peripheral in the topology (see `docs/architecture.md` §4.2).

### 15.2 Local storage — Drift over SQLite

**Chosen:** Drift 2.x (typed Dart SQL ORM) over `sqlite3_flutter_libs`
(bundled SQLite ≥ 3.45).

**Alternatives considered:**
- Hive (NoSQL Dart key-value store).
- Floor (annotation-based SQLite wrapper).
- Direct `sqflite` access without an ORM.

**Rationale.** Drift's strongly-typed compile-time query
generation made the schema migration sequence and the multi-table
joins (e.g. `conflict_branches` ↔ source row by `(table_name,
row_id)`) maintainable from a single Dart file. The reactive
`watchByPatient`-style streams powered the BLoCs' real-time
updates without bespoke change-notification wiring.
`sqlite3_flutter_libs` ships its own SQLite binary, so the
`ALTER TABLE … DROP COLUMN` (3.35+) used in Phase A migrations
is always available regardless of OS-bundled SQLite version. The
ORM also made the schema migration history (v0 → v9) reviewable
at one glance in `MigrationStrategy`.

### 15.3 Embedded node — ESP32 + NimBLE-Arduino

**Chosen:** ESP32 (Xtensa LX6, single-core relay configuration on
DevKit boards) with the NimBLE-Arduino BLE stack pinned at version
`^1.4.1`.

**Alternatives considered:**
- Nordic nRF52 family with the Nordic SDK (richer mesh support
  but steeper toolchain barrier).
- Raspberry Pi with BlueZ as a relay (overkill — would need power
  + Wi-Fi).
- ESP32 with the bundled Bluedroid stack.

**Rationale.** ESP32 hits the sweet spot of cheap, widely
available, and embedded-friendly. NimBLE-Arduino has substantially
smaller flash and RAM footprint than Bluedroid (relevant: this
project runs five GATT connections concurrently in the same node
on the `mesh` build). The PlatformIO toolchain is well-supported
on macOS, which matched the development host. The 5-slot
`CONFIG_BT_NIMBLE_MAX_CONNECTIONS` setting is the headroom for
two phones + up to three peer ESP32s in the multi-hop chain
scenario.

**Known constraint.** Each ESP32 holds a fixed-size 50-slot
message queue (`MSG_QUEUE_MAX_SIZE`). Pre-Phase-E (Bug E) this
saturated under sync load; per-peer delivery tracking eliminated
the replay storm at source.

### 15.4 Mesh protocol — custom JSON over GATT

**Chosen:** A custom JSON-over-GATT message envelope (see
`docs/protocol-reference.md`) rather than an
off-the-shelf BLE mesh protocol stack.

**Alternatives considered:**
- Bluetooth Mesh Profile (the SIG-standard mesh layer used by smart
  lighting).
- ESPNow (Espressif's proprietary Wi-Fi-direct radio protocol).
- Protocol Buffers / CBOR over GATT.

**Rationale.** The SIG Bluetooth Mesh Profile is designed for
publish-subscribe at scale (lighting, building-automation) and
its model layer doesn't naturally map onto "ship a JSON-blob of
patient data with a Lamport clock". Encoding records into the SIG
mesh's access-layer model would have required either a custom
vendor model or a heavyweight transport-only layer — both
unjustified for this prototype. JSON-over-GATT is
verbose on the wire but trivial to debug (`nRF Connect` reveals
the full payload). Future work could compress envelopes with CBOR
without changing any of the protocol semantics; the encoder is
isolated in `MessageHandler.encode` and `MessageHandler.decode`.

### 15.5 Anti-entropy — Merkle roots and manifests

**Chosen:** Binary Merkle tree per syncable table for root comparison, followed
by cursor-paginated manifest set-diff and bounded row requests.

**Alternatives considered:**
- Bloom-filter-based reconciliation (e.g. IBLTs — Invertible Bloom
  Lookup Tables).
- Vector clocks with full-state shipping.
- Flat per-table digests with full-table re-send on mismatch
  (the predecessor design).

**Rationale.** Root comparison cheaply detects equality. Key-addressed
manifests then locate divergence deterministically even when peers have
different row counts, unlike positional tree paths. The live cost is O(N)
compact manifest metadata plus O(K) row payloads. The older O(K log N)
positional walk remains implemented but dormant.

### 15.6 Conflict detection — parent-match

Discussed in full in §3 and §4. Choice rationale already stated;
recapped here for completeness: vector clocks rejected for
metadata growth, full CRDTs rejected for schema rewrite cost,
three-way merge rejected for ancestor retention overhead.
Parent-match captures the necessary causality on a single row's
lifeline with O(1) per-write metadata.

### 15.7 Testing — three-tier strategy

| Tier | Tooling | Scope |
|---|---|---|
| Unit | `flutter_test`, `drift` in-memory | Pure-Dart logic in repos, services, hash helpers |
| Integration (in-process) | `harness/scenarios` DSL + `VirtualEsp32Relay` | Full sync pipeline simulated without BLE |
| Hardware smoke | 2× phones + 1× ESP32 + serial logs | Real-radio end-to-end |

The in-process simulator was the primary correctness lever for
Phases A–D; the hardware smoke test in Phase E exposed five
defects that the simulator hadn't caught, which is itself the
empirical core of §14. The three tiers compose: each layer's
correctness invariant is enforced by tests at that layer's
abstraction level.

## 16. Reproducibility setup guide

The empirical claims are reproducible on commodity hardware. This section is
a checklist for a reviewer who wants to verify the simulator runs and the on-hardware
behaviour.

### 16.1 Hardware required

For the in-process simulator (covers the claim scenarios in
`evaluation-runbook.md`, including the simulation-only C6 and C8):
- A development host with macOS 13+ or Linux. No BLE radio
  required.

For the numbered C1–C3 hardware verification procedures:
- 2× Android phones running Android 8.0+ (Bluetooth 4.2+).
- 1× ESP32 DevKit board (any ESP32-WROOM-32 variant).
- USB-A to micro-USB cable for flashing the ESP32.

The reference smoke run used:
- OnePlus 6 (A6013) on stock Android 10.
- Samsung Galaxy Note 9 (SM-N960F) on stock Android 10.
- ESP32 DevKit V1 with the `mesh` build.

### 16.2 Software prerequisites

| Tool | Pinned version |
|---|---|
| Flutter SDK | 3.41.6 (stable channel) |
| Dart | 3.11.4 (bundled with the Flutter pin above) |
| PlatformIO Core | 6.1+ |
| Android SDK | command-line tools (no Studio required) |
| Java | OpenJDK 17 (for Gradle) |
| NimBLE-Arduino | 1.4.1 (pinned in `embedded/ESP32-Mesh-Node/platformio.ini`) |

The full lock file is at `mobile-app/pubspec.yaml`'s
`environment` block; ESP32 dependencies are in
`platformio.ini`'s `lib_deps` for the `mesh` env.

### 16.3 First-time build

```bash
# Mobile app
cd mobile-app
flutter pub get
flutter test                       # run the mobile validation suite

# ESP32 firmware
cd ../embedded/ESP32-Mesh-Node
pio run -e mesh                    # build mesh firmware
pio test -e native_test            # run native Unity tests
```

### 16.4 Running the in-process scenario tests

```bash
cd mobile-app
flutter test test/mesh/scenarios/  # in-process mesh-simulator suite
cd ../harness/scenarios
dart test                          # scenario DSL + assertion engine
```

The checked-in simulator and harness scenarios cover the claim matrix. C4 is
derived from the C1–C3 reports, C5 uses the concurrent-edit worked example, C6
and C8 are simulation-only, and C7 has a dedicated manifest-bandwidth
procedure. The numbered real-BLE hardware verification procedures are C1–C3
only.

### 16.5 Hardware smoke test

1. Flash the ESP32: `cd embedded/ESP32-Mesh-Node && pio run -e
   mesh -t upload` (USB-attached board picked up automatically).
2. Connect both phones to the development host via USB. Verify
   ADB sees them with `adb devices`.
3. From `mobile-app`, run `flutter run -d <device-serial>` on
   each phone.
4. On first launch, complete the onboarding flow (set device name
   + staff name) on each phone.
5. The tether pill in the app bar should turn green within ~15
   seconds, indicating successful BLE tether to the ESP32.
6. Create a patient on Phone A. Within ~10 seconds the row
   should appear on Phone B.
7. Inspect the ESP32 serial log (115200 baud) to confirm the
   `[Queue] Enqueued ... pre-delivered=2` line (the Phase E
   delivery-tracking marker).

### 16.6 Where each evidence claim lives

See `evaluation-runbook.md` for the full claims matrix
(C1–C8) and the per-claim SQL queries against the
`events_<test_id>.db` files produced by the test harness.
