# Sync Subsystem — Design Evolution and Engineering Decisions

> **Purpose.** This document records the iterative redesign of the
> mobile-app ↔ ESP32 ↔ mobile-app synchronisation subsystem during the
> April–May 2026 testing phase. It captures the protocol as originally
> designed, the three classes of bug observed in real two-phone testing,
> the diagnostic methodology used to find each, the engineering
> decisions that followed, and the rationale for replacing the
> incremental delivery-watermark protocol with a digest-driven
> anti-entropy round.
>
> **Audience.** Reviewers and future maintainers who
> wants to understand *why* the sync layer looks the way it does, not
> just what it does. The architecture-as-shipped is described in
> `docs/architecture.md`; this is the *design history*.
>
> **Scope.** Sync only. The Drift schema, the BLoC presentation layer,
> and the BLE preflight/tether state machine are referenced where
> relevant but not re-derived here.

---

## 0. System recap (one-screen version)

The application is an offline-first hospital information system for
humanitarian field sites with no internet connectivity. Each Flutter
mobile-app instance stores the full patient/vitals/medical-records
dataset in a local SQLite database (Drift 2.32) and reaches other
phones via ESP32 store-and-forward relays running NimBLE-Arduino. There
is no central server, no cloud, no backend at any layer. Conflict
resolution is **parent-match detection with manual field-level merge**
(Phase A replaced the original Lamport last-writer-wins — see §8.2;
the LWW design is described in §1 for the evolution narrative). Every
row carries `(lamportTimestamp, parentLamport, parentRowHash,
isDeleted)`; an inbound write that does not descend from the local
version (a git-style single-parent mismatch) is raised as a conflict
*branch* for a clinician to merge field-by-field, rather than being
silently overwritten. Vitals are the exception — a grow-only set, with a
delete-tombstone correction (§8.3). Concurrent peers converge by
**digest-driven anti-entropy**: per-table Merkle roots detect divergence,
which is then reconciled by **manifest set-diff** (Phase G made the positional
Merkle bisection walk dormant — §11), pulling exactly the divergent rows.

The transport is JSON-over-BLE-notify, MTU 512, written in 500-byte
chunks, each message wrapped in an 8-byte length + CRC frame (magic,
version, flags, uint16 length, CRC-16) so the receiver reads exactly one
message and resyncs past a lost chunk rather than desyncing (§12 — Phase H
replaced the original brace-depth / try-parse boundary detection).

---

## 1. The protocol as originally designed

The "always-on tether" design committed to before this debugging phase
specified a simple incremental delta protocol:

1. **Tether.** `TetherSession` continuously scans, connects to the
   strongest-signal ESP32, negotiates MTU, and emits a `Tethered` state
   on its `statusStream`. Hysteresis prevents flapping when two ESP32s
   are visible.

2. **`sync_request`.** On Tethered, the phone sends a `sync_request`
   message to the ESP32. The ESP32 registers the phone's `deviceId →
   conn_handle` in a routing table and replies by *flushing every
   non-expired message in its FIFO queue* to the requesting phone,
   followed by an ack carrying its `_highestLamportSeen` watermark.

3. **Inbound application.** Each queued `data_update` the phone
   receives is parsed, the embedded rows are passed through
   `ConflictResolver.remoteWins`, and any winners are written to the
   local database. The phone sends a small ack per `data_update` it
   processes.

4. **Outbound delta.** The phone calls `_sendLocalDelta(peer)`. It
   reads `lastAckedLamport[peer]` from `device_metadata`, queries each
   table for `lamportTimestamp > lastAcked`, batches the results into
   `data_update` messages, and sends them over the same characteristic.

5. **Ack handling.** When a `data_update` is acked, the phone reads
   `payload.highestLamportSeen` from the ack and writes it as the new
   `lastAckedLamport[peer]`.

6. **Auto-sync triggers.** Two: `AutoSyncScheduler` watches Drift's
   `tableUpdates` stream and flushes 3 s after any local write
   (debounced); the same scheduler runs a 120 s safety-net periodic
   flush.

7. **ESP32 fan-out.** When a `data_update` arrives at the ESP32, it is
   broadcast to every other registered phone over the same notify
   characteristic and enqueued for any offline phones to pick up later.
   `MSG_QUEUE_TTL_MS = 300000` (5 min) controls eviction.

The design is deliberately simple. It assumes:

- Acks correctly identify "what *this phone* has delivered."
- Inbound BLE notifications are reliably parsed into discrete messages.
- The bloc that handles BLE events is alive whenever events fire.

Each of those three assumptions held in unit tests and held in
single-phone testing. None of them held in multi-phone field testing.
The rest of this document is the story of finding that out.

---

## 2. Three classes of bug, in the order they were uncovered

The phrase "in the order they were uncovered" matters: each bug
masked the next. Fixing bug A revealed bug B, fixing bug B revealed
bug C. We could not have reasoned our way to the watermark issue
while the JSON pipeline was silently dropping every inbound message.

### 2.1 Bug A — `SyncBloc` lazy initialisation: BLE events going to a dead listener

**Symptom (observed).** With both phones tethered to the same ESP32,
acks were being decoded by `BLEManager` (visible in logs as `[BLE] →
decoded ack (id=…)`) but `lastAckedLamport[peer]` never advanced.
Phone B re-sent the same `vital_signs` row at lamport 423 every two
minutes for the duration of the session. Inbound `data_update`s from
the ESP32's queue were similarly decoded but never applied to the
local database — so even when ESP32 broadcasts *did* reach a phone,
the rows never landed in SQLite.

**Diagnostic process.** This is where the systematic-debugging
discipline paid back its overhead. Rather than guess at a fix, we
added a five-line evidence harness:

1. `_sendLocalDelta` logs `lastAcked`, `localClock`, per-table row
   counts and `maxRowLamport` immediately before any send.
2. `processDataUpdate` logs `clockBefore → clockAfter` for every
   inbound `data_update`.
3. The ack handler logs `lastAcked $prev → $next`.
4. Each bloc create/update path logs its assigned lamport.
5. The ESP32 router logs `highestLamportSeen prev → new` on every
   `data_update` it receives.

A second reproduction with this in place revealed something
unambiguous: my own log lines for `processDataUpdate` and the ack
handler **did not appear once** in the entire phone log, while
`_sendLocalDelta` logs *did*. Same Dart file, both sets of edits
deployed in the same hot reload — proof the new code was loaded.

This narrowed the failure mode to "inbound BLE events are not
reaching the bloc handler at all." A third probe (`debugPrint` at the
very top of `_onBleEvent`) confirmed it: `_onBleEvent` itself never
ran for the tested session. Looking up the call site, `BlocProvider`
in `main.dart` is **lazy by default in `flutter_bloc`** — the bloc is
only built when something calls `context.read<SyncBloc>()`. The
session under test had navigated directly to a patient detail screen,
which has no `BlocListener<SyncBloc>`, so `SyncBloc.constructor` —
and therefore `_bleManager.events.listen(...)` — never executed.
`BLEManager._eventController` is a *broadcast* `StreamController`, so
events emitted with no current listener are silently dropped on the
floor.

**Engineering decision.** Two fixes were considered:

1. *Surgical:* Add `lazy: false` to the `BlocProvider`. One-line
   change, restores prior behaviour. Keeps the architectural mistake
   in place: critical sync wiring is gated behind a UI bloc that may
   or may not exist.
2. *Architectural:* Extract the BLE-event subscription into a
   long-lived non-bloc service constructed eagerly in `main.dart`.

Option 2 was chosen. The reasoning recorded at the time:

> Putting critical sync wiring behind a UI bloc is the underlying
> problem. Sync should run whenever the app process is alive,
> regardless of which screen is mounted. The cleanest fix is to
> extract message routing (ack handling + processDataUpdate dispatch)
> into a non-bloc service instantiated in main.dart, with the bloc
> only owning UI state.

The new class is `SyncCoordinator` (`lib/features/sync/sync_coordinator.dart`).
Its single responsibility is to subscribe to `BLEManager.events` for
the lifetime of the app process and dispatch `messageReceived` events
to the right collaborator: `data_update`s go to
`SyncEngine.processDataUpdate`, `ack`s update the watermark via
`SyncRepository`. Connection-lifecycle events stay on the
`TetherSession.statusStream` listener wired in `main.dart`. The bloc
is now strictly a UI bloc and was simplified accordingly: its
constructor lost two parameters (`autoSyncScheduler`, `syncRepo`), its
`_onBleEvent` lost the message-routing branches, and its tests gained
five focused coordinator tests in
`test/features/sync/sync_coordinator_test.dart`.

**Methodological lesson.** "Critical pipeline behind lazy DI" is a
class of bug — not a one-off — and the symptom (no behaviour at all)
is hard to reason about because the absence of evidence looks like
the absence of need. The fix is structural: anything whose
correctness depends on receiving a stream of events must own that
subscription itself, not borrow it from a downstream consumer.

---

### 2.2 Bug B — JSON object boundary detector cannot recover from misalignment

**Symptom (observed).** With `SyncCoordinator` in place, `ack` and
`data_update` events should now have been routed correctly. They
weren't. The next reproduction showed the rx buffer growing
monotonically — `total=12076B`, `12412B`, … `15332B` — with **zero**
`→ decoded` lines between chunks. `BLEManager`'s notify handler was
running (the `chunk=NNNB total=NNNB` lines fired) but
`_findJsonObjectEnd` was returning `-1` every time, so no
`messageReceived` event was ever emitted. The 16 KB safety-net would
trip, the buffer would reset, and the cycle would resume.

**Diagnostic process.** The relevant function is `static int
_findJsonObjectEnd(List<int> bytes)` (formerly in `ble_manager.dart`).
Tracing the algorithm by hand against a hypothetical misaligned
buffer `}{"a":1}` revealed:

```
i=0  '}'  → depth=-1, started=false. Check: false.        no return
i=1  '{'  → depth=0,  started=true.
…    string handling …
i=7  '}'  → depth=-1, started=true. Check depth==0? false. no return
end   → return -1
```

The parser uses `depth==0 && started` as its terminator, which means
**any stray `}` byte before the first `{` permanently shifts the
depth counter by -1** for the entire remainder of that buffer. Every
following well-formed `{...}` ends with depth at -1 instead of 0 and
is silently swallowed. The buffer accumulates until the 16 KB safety
net trims it, *which itself recreates the failure condition* — the
trim happens on a byte boundary that is almost certainly mid-message,
and the next chunk that arrives carries the rest of that message
(ending in `}`) into the now-empty buffer. The state is self-perpetuating.

The reason this didn't surface in unit testing is that
`_findJsonObjectEnd` had never been unit tested directly — it was
private (`_`-prefixed) and only exercised end-to-end via integration
flows that always started with aligned input.

**Engineering decision.** Two options:

1. Add a length-prefix to every BLE message at the framing layer
   (Flutter and ESP32). Eliminates the need for any boundary
   detection. Heaviest change: protocol breakage, mutual upgrade
   required.
2. Rewrite the boundary detector to be self-resyncing: skip every
   byte before the first `{`, count depth from there, and tell the
   caller the *start* offset so any pre-`{` garbage is dropped from
   the buffer.

Option 2 was chosen because the BLE notify pipeline is bidirectional
across firmware and app and a length-prefix change requires a
synchronised flash of all devices, which is operationally heavy in a
live test. The new function is in
`lib/features/sync/json_framing.dart` as `findFirstJsonObject(bytes) →
JsonObjectFrame?`. Critically, it returns both `start` and `end`
offsets, and the `BLEManager` caller now does:

```dart
if (frame.start > 0) {
  debugPrint('[BLE]   → discarding ${frame.start}B of pre-message '
             'garbage from $deviceId rx buffer');
}
final messageBytes = buf.sublist(frame.start, frame.end);
buf.removeRange(0, frame.end);
```

so any pre-`{` garbage is *explicitly logged and dropped* rather than
fed to `jsonDecode` (which would have thrown and required a separate
recovery path).

This was the first piece of code in this debugging phase that was
written with a full unit-test suite *before* being wired in. The
suite covers the basic balanced object, nested objects, embedded
braces in strings, backslash escapes, multiple objects in a buffer,
incomplete tail, and explicitly the regression scenario `}}garbage{"a":1}`.
The test naming the regression is annotated with the failure mode
description so future maintainers do not accidentally re-introduce it.

**Methodological lesson.** Length-less framing is fragile. Any
recovery path needs a *resync token* — here, the byte `{` interpreted
as "object start." A protocol that lacks a resync token (this one
does, narrowly) needs explicit re-alignment logic; a protocol that
has no clean resync token (e.g. stream-of-floats) needs length
prefixes or out-of-band framing.

---

### 2.3 Bug C — outbound watermark overshoots local delivery

**Symptom (observed).** With the parser fixed, propagation between
phones partially worked: rows created *during* a connected session
flowed both ways. But rows that already existed on a phone *before*
the session started — including all the test data accumulated during
the prior debugging rounds — would never be sent again, even on
reconnect. Phone A would announce `_sendLocalDelta peer=… lastAcked=433
localClock=1229 patients=0 vitals=2 records=1` despite obviously
having patients in its database.

**Diagnostic process.** Follow the watermark backwards through the
code:

- `sync_engine.dart:519` reads `lastAcked` and uses it in
  `getModifiedAfterLamport(lastAcked)`.
- The DAO query is `lamportTimestamp.isBiggerThanValue(lamport)` —
  strictly greater than.
- `lastAcked[peer]` is written in `sync_coordinator.dart:65` from
  `msg.payload['highestLamportSeen']`.
- `MessageRouter.cpp:56-58` shows the ESP32 setting that field to its
  own `_highestLamportSeen`, which is bumped on **every incoming
  `data_update.senderLamportClock` from any phone**.

So the moment Phone B sent a row at lamport 600, the ESP32's
`_highestLamportSeen` jumped to 600 and the next ack to *Phone A*
carried `highestLamportSeen=600`. Phone A wrote `lastAcked[esp32]=600`.
Every Phone-A row at lamport ≤ 600 — including all rows it had ever
created locally before that moment — failed the strict-`>` filter and
became permanently invisible to outbound sync.

The ESP32's `_highestLamportSeen` is a *global* watermark across all
peers. The phone's `lastAcked[peer]` is being used as if it were a
*per-sender delivery cursor*. The two semantics are incompatible. The
phone-side variable was always going to overshoot.

**Engineering decision.** Three candidate fixes were laid out in
order of increasing scope:

1. **Per-message ack tracking.** Phone keeps a
   `Map<messageId, int> _pendingSendLamport` recording the maximum
   row lamport in each outbound `data_update`. When an ack arrives,
   look the messageId up and advance `lastAcked` to that value
   instead of `highestLamportSeen`. Discard `highestLamportSeen`
   entirely. ~50 lines of code + a one-time reset of existing
   watermarks for already-trapped data.

2. **Per-row delivery flags.** Add a `row_deliveries(peer, table,
   row, lamport)` table; replace `getModifiedAfterLamport` with
   `getRowsNewerThanDelivery(peer)`. Schema change, but precisely
   correct.

3. **Anti-entropy via digest comparison.** Replace the watermark
   semantics with a periodic correctness check: each phone
   summarises its data as a deterministic hash, the phones exchange
   hashes, and on mismatch the relevant table is fully re-sent.
   Larger upfront diff but self-healing against any class of drift,
   not just this one.

The decision: **(3), with the understanding that we have already
encountered and fixed two unrelated bugs (A and B) in the same
debugging window where the incremental sync path silently dropped
data.** The pattern across all three bugs is that incremental sync
relies on a chain of preserved-state assumptions, any single broken
link of which causes silent data loss. A correctness check that
periodically reasserts "both sides agree on every row's lamport" is
robust to the entire class.

The reasoning recorded at the time:

> "Self-healing on every reconnect" is a stronger story than "we
> found and fixed the watermark math," especially because we have
> already burned a session debugging incremental-sync bugs that this
> safety net would have masked.

The remainder of this document specifies the digest protocol and records how
the implementation evolved.

---

## 3. The chosen approach: digest-driven anti-entropy

### 3.1 Theoretical foundation

Anti-entropy is a standard distributed-systems pattern for forcing
eventual consistency between replicas without relying on every
incremental update being delivered exactly once. The canonical
references are:

- **Demers et al., 1987**, *Epidemic algorithms for replicated
  database maintenance* — original anti-entropy formulation;
  introduces "rumor mongering" and "anti-entropy" as complementary
  modes.
- **Cassandra read repair** — column-level digest comparison on read,
  with full-content fetch on mismatch.
- **DynamoDB Merkle trees** — hierarchical hash tree for efficiently
  locating divergent key ranges between replicas.
- **IPFS / Git** — content-addressed storage with hash-tree
  comparisons for set reconciliation.

The common thread: peers periodically exchange a small *digest* of
their state. If digests agree, no further work; if they disagree, a
narrower-scope reconciliation is triggered. This is a **safety net
layered on top of** an existing eventually-consistent protocol, not a
replacement for it. The incremental delta path remains the primary
mechanism for low-latency propagation; the digest round catches
anything the delta path missed.

For this project's scale and transport, a single-level per-table
digest is sufficient. There are at most three tables (patients,
vital_signs, medical_records) and the total dataset is bounded by a
field site's ward size — hundreds to a few thousand rows at the upper
end. A 32-byte SHA-256 per table fits comfortably in a single BLE
notify chunk and computing it is sub-millisecond. Merkle trees would
be over-engineered for the scale.

### 3.2 What goes into the digest

The digest must answer one question: **do the two phones agree on the
canonical winning version of every row?** It must *not* ask "do the
two phones agree on byte-for-byte content," because under LWW the two
sides are allowed to disagree on content during the propagation
window of a single write — what matters is that they converge, and
convergence is exactly defined by the lamport-ordered tuple
`(rowId, lamportTimestamp, isDeleted)`.

The digest is therefore:

```
digest(table) := sha256( for each row in table sorted by rowId asc:
                          rowId || ":" || lamportTimestamp || ":" || (isDeleted ? "1" : "0") || "\n" )
```

The reasoning per field:

- **`rowId`** — primary key, identifies the row.
- **`lamportTimestamp`** — version. Two phones agreeing on the
  lamport value of a given row are guaranteed (by `ConflictResolver`'s
  total order) to also agree on its content once propagation
  completes; any divergence in content reduces to "one side has a
  stale version" and is detected by lamport comparison.
- **`isDeleted`** — tombstones must participate in the digest because
  a deleted row is part of the convergent state. A tombstone with
  `isDeleted=true, lamport=N` is materially different from "row
  doesn't exist."

The sort order matters: `sha256` is deterministic only if the input
order is fixed. Sorting by `rowId` (a UUID string) is stable across
languages and storage engines. The trailing `\n` per row is for
readability and safety against any future field that might end in
digits (no current field does).

The digest expressly **excludes**:

- `lastModifiedDeviceId` — relevant for tiebreaks but a tiebreak only
  fires when lamports are equal, and equal lamports already make the
  digest agree on this row.
- `lastModifiedAt` — same reasoning; secondary tiebreak only.
- `version` — derived counter, not authoritative.
- All other content fields — under LWW, content is determined by the
  winning lamport, so two phones with matching lamport tuples will
  converge on identical content.

This makes the digest ~32 bytes per table irrespective of dataset
size on the wire, and bounded only by row count (not row width) for
computation.

### 3.3 Protocol shape

A new pair of message types extends the existing protocol:

- **`digest_announce`** — broadcast from a phone, carries
  `{patients: <hex>, vital_signs: <hex>, medical_records: <hex>}`.
- **`digest_request`** — directed reply from a peer that detected a
  mismatch, carries `{tables: [<list of table names with mismatched
  digests>]}`.
- (no new message for the response — the responding phone simply
  triggers a one-shot full re-send of the requested tables, gated by a
  per-peer `_forceFullSync` flag).

ESP32 changes are intentionally minimal: `digest_announce` and
`digest_request` are routed through the same fan-out path as
`data_update` (broadcast to all other connected phones, queue for
offline phones with the same TTL). The ESP32 does **not** parse the
digest payload — it is a transparent relay.

### 3.4 Triggers

Two cadences:

1. **Reconnect-edge trigger.** Every transition into `Tethered` fires
   exactly one `digest_announce` after the existing initial
   `_sendLocalDelta` completes. Rationale: this is the highest-value
   moment to verify convergence, because it is the moment a previously
   offline phone could have missed events. The cost is bounded —
   one digest round per reconnect, which under realistic field
   conditions is at most a few times per hour.

2. **Periodic trigger.** Every Nth tick of `AutoSyncScheduler`'s
   safety-net periodic flush (initial value: every 5th tick, i.e. ~10
   minutes given the 120 s base period). Catches steady-state drift
   during a long stable connection.

The periodic trigger is configurable via `AppConstants` so it can be
tuned during testing without touching call sites.

### 3.5 Mismatch handling — the full re-send round

When phone B receives `digest_announce` from phone A and at least one
table digest disagrees with B's local digest for the same table:

1. Phone B sends `digest_request(tables=[mismatched])` to phone A
   (relayed by ESP32).
2. Phone A receives `digest_request`. For each requested table, set
   `_forceFullSyncTables[peer].add(table)`. Trigger an immediate
   `_flush` via `AutoSyncScheduler`.
3. Inside `_sendLocalDelta`, when iterating over a table that is in
   `_forceFullSyncTables[peer]`, **bypass the `lastAcked` filter** —
   query *all* non-deleted-or-tombstoned rows instead of
   `getModifiedAfterLamport(lastAcked)`. Send them in normal-sized
   batches, normal `data_update` semantics.
4. After the last batch for that table is sent, clear
   `_forceFullSyncTables[peer].remove(table)`. Future syncs revert to
   incremental.
5. Phone B receives the rows via the existing `processDataUpdate`
   path. `ConflictResolver` resolves any conflicts; rows already
   known to B are no-ops (same lamport ⇒ no change), missing rows are
   inserts, stale rows on B are upserts.
6. After processing, phone B's table digest now matches phone A's
   for that table.
7. *Optional self-check:* phone B re-emits its own `digest_announce`
   on the next reconnect-edge trigger. If they still disagree —
   indicating a bug or an extreme edge case — log loudly so it is
   visible in field testing.

### 3.6 Edge cases — exhaustive enumeration

These are the cases that must be handled correctly. Each is named so
that the test suite can pin its behaviour explicitly.

#### 3.6.1 Concurrent local writes during digest computation

*Scenario.* Phone A is computing its digest. Mid-computation, the user
adds a new vital. Phone A's announced digest reflects state at time
T₀; phone B's digest reflects T₀+δ; the local DB is now at T₀+δ.

*Resolution.* Tolerate the inconsistency. The digest is a snapshot,
not a transaction guard. If A and B happen to disagree because of the
δ window, B will request a full re-send, A will send the row that was
just added (which would have gone out via the incremental path on
the next periodic flush anyway), and convergence is reached one round
later. **The digest must be computed from a single Drift transaction
read** to ensure internal consistency of the snapshot, so that no row
is double-counted or skipped during the read itself; the *external*
consistency between phones is handled by the request-response round.

#### 3.6.2 Concurrent inbound `data_update` during digest computation

*Scenario.* Phone B is computing its digest while phone A's
just-arrived `data_update` is being applied by `processDataUpdate`.
Same δ window risk as 3.6.1.

*Resolution.* Same as 3.6.1 — tolerate, single-transaction read,
re-converge on next round. No additional locking needed.

#### 3.6.3 Mismatch oscillation

*Scenario.* Phone A and phone B compute digests at slightly different
moments. A sees `Patients:H1`, sends `digest_announce(H1)`. B's
digest at the moment of receipt is `H2 ≠ H1`. B sends
`digest_request`. A starts a full re-send. Meanwhile A's view of
B has changed (a new write came in from B), so A computes a new
digest, announces `H3 ≠ H1`. The cycle repeats forever if every
announce triggers a fresh recomputation that disagrees with the last.

*Resolution.* Two-pronged.

1. **Cooldown.** A peer that has just *responded* to a
   `digest_request` (i.e. just finished a full re-send round) does
   not announce a fresh digest for at least one
   `AutoSyncScheduler.periodicInterval` afterwards.
2. **Convergence proof.** A peer that has just *issued* a
   `digest_request` and received the response does not re-issue
   another `digest_request` for the same table for at least one
   periodic interval, even if its newly computed digest still
   disagrees. This bounds reconciliation work to one round per
   period regardless of write activity.

This guarantees forward progress: even under continuous bilateral
writes, the protocol does at most one full re-send per peer per
period. The incremental path is doing its normal job in parallel and
catching new writes promptly.

#### 3.6.4 Network drop mid-full-resend

*Scenario.* Phone A is part-way through a full re-send of `patients`
(50 of 100 rows sent). The BLE link drops.

*Resolution.* The `_forceFullSyncTables[peer]` flag *persists across
disconnect/reconnect* — it is held in the `SyncEngine` instance, not
the transient transport. On reconnect, `_sendLocalDelta` will see the
flag still set and resume sending all rows for that table. The
already-sent rows are upserts on the receiver, idempotent. The flag
is cleared only after the *last batch* of the table is fully
acknowledged.

To make idempotency safe, the receiving phone's `processDataUpdate`
already applies LWW per-row, so a re-receipt of an already-applied
row is a no-op. No additional bookkeeping is needed.

#### 3.6.5 Phone-process death mid-full-resend

*Scenario.* Phone A is part-way through a full re-send and the OS
kills the process.

*Resolution.* The flag is in-memory and is lost. On next launch, the
phone will not re-send the partially-finished table on its own. The
*next* `digest_announce` round will detect the still-present
divergence and trigger a fresh `digest_request`. This is acceptable
because:

- Worst-case latency to recovery: one periodic interval (~10 min) or
  next reconnect, whichever is first.
- Persisting the flag would complicate the schema and offer little
  benefit at the project's scale and update frequency.

If field testing later shows process death is common enough to make
this latency unacceptable, persisting `_forceFullSyncTables` to
`device_metadata` is a one-column migration.

#### 3.6.6 Three-phone topology: A→ESP32→B and A→ESP32→C

*Scenario.* Phone A announces a digest. Both B and C compute their
local digests; B agrees, C disagrees. C requests a re-send. ESP32
broadcasts A's response to both B and C (because broadcast is the
default fan-out behaviour).

*Resolution.* B's `processDataUpdate` for already-known rows is a
no-op (same lamport ⇒ LWW says no change). Mild bandwidth waste; no
correctness issue. If the optimisation matters later, the
`digest_request` could carry `requesterDeviceId` and ESP32 could
unicast the response, but the simple broadcast is correct and
operationally simpler.

#### 3.6.7 Tombstone "resurrection" race

*Scenario.* Phone A has a tombstone for `patient_42` at lamport 100.
Phone B has the same `patient_42` *not yet tombstoned* at lamport 80.
Phone A's digest covers the tombstone (`isDeleted=true`); phone B's
digest covers the non-tombstoned version. Digests disagree.

*Resolution.* Standard tombstone-wins LWW. After the digest mismatch
is detected and A's tombstoned row is re-sent, B's
`ConflictResolver.remoteWins` returns true (remote `isDeleted &&
!local.isDeleted`), B applies the tombstone, B's digest now matches.
This is exactly the scenario the digest is designed to catch — a
tombstone that was created on one device and never reached the other.

#### 3.6.8 Empty database

*Scenario.* A phone freshly installed with no data computes
`digest(table)` over zero rows.

*Resolution.* `sha256()` of the empty input is a well-defined
constant. Two empty databases produce identical digests, no mismatch
is reported, no full re-send is triggered. Correct behaviour: there
is nothing to reconcile.

#### 3.6.9 Large dataset

*Scenario.* A field site accumulates several thousand rows across
the three tables. A full re-send round needs to ship ~3,000 × ~800
bytes ≈ 2.4 MB. At realistic BLE effective throughput of ~1.5 KB/s,
that is ~25 minutes of continuous transfer.

*Resolution.* Acknowledged tradeoff. The mitigation is the
periodic-trigger configuration: `AppConstants.digestPeriodicEvery`
should be set high enough that the steady-state cost is dominated by
incremental sync, not full re-sends. Reconnect-edge triggers are
bounded by reconnect frequency. If sub-tree Merkle becomes necessary
later, the digest can be split into N row-id-prefix buckets without
breaking the wire protocol — we just announce N digests instead of
one and request only the mismatched buckets. This is an explicit
upgrade path documented in §4.

#### 3.6.10 Schema migration without data change

*Scenario.* A schema migration adds a new column to `patients` with
a default value. The lamport timestamps of existing rows do not
change — but now the column is present, and previous logic that
serialised the row would have produced different bytes.

*Resolution.* Because the digest is over `(rowId, lamportTimestamp,
isDeleted)` only, schema changes that do not bump lamport do not
affect the digest. Two phones that have applied the same migration
or are about to apply it produce the same digest as long as the row's
lamport is unchanged. If a future migration *does* bump lamports,
that is by definition a write and propagates via the normal path.

#### 3.6.11 Clock skew

*Scenario.* Two phones have different wall clocks (one is ahead by
hours). Lamport clocks advance independently of wall clock.

*Resolution.* Lamport clocks are logical — they advance on every
local write and on every received message via `_clock.update()`. They
are immune to wall-clock skew. The digest is over lamports, not
timestamps, so wall-clock skew does not affect convergence.
`lastModifiedAt` is used only as a tiebreaker for equal lamports,
which by definition is rare and self-correcting.

#### 3.6.12 Concurrent digest exchange (both phones announce simultaneously)

*Scenario.* Both phones compute and announce digests at almost the
same instant. A receives B's announce; B receives A's announce. Both
detect mismatch (perhaps); both send `digest_request`. Both attempt a
full re-send simultaneously.

*Resolution.* Both full re-sends proceed independently. Each phone
absorbs the other's data via LWW. The outcome is the same as if they
had run serially. Bandwidth is doubled momentarily; correctness is
preserved. The cooldown rule (3.6.3) prevents this from repeating
each tick.

#### 3.6.13 Hash collision

*Scenario.* Two genuinely-different datasets happen to produce the
same SHA-256 digest.

*Resolution.* Collision probability for SHA-256 is ~2⁻¹²⁸ per
comparison. At one comparison per minute for the lifetime of the
universe, the probability of a single collision occurring is
indistinguishable from zero. No defensive code is justified. If a
future cryptanalysis result forces a hash change, replacing
`sha256` with `sha3` or BLAKE2 is a one-line change.

#### 3.6.14 ESP32 routing table eviction during full re-send

*Scenario.* ESP32 maintains the phone-deviceId → conn_handle mapping
on every `sync_request`. If the entry is evicted (currently it is
not — but defensively…), broadcast fan-out misses the requesting
phone.

*Resolution.* Existing behaviour: the ESP32 routing table has no
explicit eviction policy beyond `onDisconnect`. So this scenario
does not apply unless an ESP32-side bug evicts a still-connected
phone. The digest protocol relies on the same fan-out path as
`data_update`; any bug in ESP32 routing would break both.

#### 3.6.15 Roaming between ESP32 nodes

*Scenario.* Phone A is tethered to ESP32-X, then roams to ESP32-Y
(different routing table on each node).

*Resolution.* `lastAckedLamport[peer]` is keyed by phone-deviceId
*not* ESP32-deviceId in the new design — wait, actually it is keyed
by ESP32 MAC address currently (see `getLastAckedLamport(peerDeviceId)`
where `peerDeviceId` is the ESP32's BLE address). When the phone
roams to ESP32-Y, `lastAcked[ESP32-Y]` is unset → defaults to 0 → on
the first sync, all rows go out. Independent of the digest layer.
Combined with digest, the digest round will run on the new
`Tethered(ESP32-Y)` event and confirm convergence. Correct behaviour.

### 3.7 Failure modes that the digest layer does *not* solve

For completeness, the digest layer is **not** a substitute for:

- **Authentication.** A malicious phone that successfully connects
  to an ESP32 can poison either side. Out of scope for this project
  (no auth was specified); a future iteration would add a
  pre-shared key per deployment.
- **Byzantine peers.** A phone that announces a digest matching
  a state it does not actually hold could cause a real divergence
  to be missed for one round. Detected on the next round when the
  actual data is re-summarised. Not a permanent loss.
- **Storage corruption below the application layer.** SQLite
  corruption that silently changes a stored lamport would cause the
  digest to differ on its next computation, which would correctly
  trigger a re-send. So actually this *is* caught — but the
  re-send would propagate the corruption, since the corrupt phone
  thinks it is correct. A separate row-level checksum would be
  needed to detect that.

These are out of scope and called out so that future design
discussions do not mistake the digest layer for solving them.

---

## 4. Implementation plan (sequence)

Documented before any code is written. Each step is independently
testable; each must complete before the next begins.

1. **DAO layer — digest computation.** Add `Future<String> digest()`
   to `PatientsDao`, `VitalSignsDao`, `MedicalRecordsDao`. Each
   reads in a single transaction, sorts by primary key, hashes
   `(id || ":" || lamport || ":" || isDeleted || "\n")`. Unit
   tests: empty table; single row; many rows; tombstoned row;
   determinism across two computations on the same data.

2. **Protocol layer.** Extend `BleConstants` with
   `messageTypeDigestAnnounce` and `messageTypeDigestRequest`. Extend
   `MessageParser` (Flutter side) to recognise the new types in
   `BleMessage.fromJson`. Mirror in ESP32's `MessageParser.h` —
   `digest_announce` and `digest_request` are recognised types so
   they pass through dedup but are otherwise treated as opaque
   broadcast payloads. Routing in `MessageRouter::handleDataUpdate`
   becomes a switch on messageType: data_update → existing logic;
   digest_announce / digest_request → fan-out + queue + ack, no
   `_highestLamportSeen` mutation. Tests for the parser and ESP32
   relay path.

3. **Coordinator integration — receive side.** Add
   `_handleDigestAnnounce` and `_handleDigestRequest` to
   `SyncCoordinator`. The first compares the announced digest to the
   local digest and emits a `digest_request` if any table differs.
   The second sets a `_forceFullSyncTables[peer]` flag on
   `SyncEngine`. Tests: matching digest → no request; mismatching
   patients → request `[patients]`; mismatching all three → request
   all three; cooldown (3.6.3) → repeated mismatches within cooldown
   window do not re-issue.

4. **Engine integration — send side.** Add the
   `_forceFullSyncTables[peer]` flag to `SyncEngine`. Modify
   `_sendLocalDelta` to consult it: for any table in the set, query
   *all* rows instead of `getModifiedAfterLamport(lastAcked)`. Clear
   the entry once that table's last batch is sent. Tests: with flag
   set, full set is sent regardless of watermark; without flag, only
   delta is sent; flag cleared after send.

5. **Trigger wiring.** On `Tethered` transition (existing listener
   in `main.dart`), schedule a digest announce after the initial
   `performSync`. On `AutoSyncScheduler` periodic tick (every Nth),
   announce a digest. `AppConstants.digestPeriodicEvery = 5`
   initially. Tests: tether transition triggers exactly one announce
   per transition; periodic announces fire at the configured cadence.

6. **End-to-end mesh-simulation test.** Reuse the existing
   virtual-mesh harness in `test/mesh/`. Scenario: two phones, one
   ESP32, divergent initial state (each has rows the other does not
   know about), trigger a digest round, assert convergence within
   one round.

7. **Backstop: remove the `highestLamportSeen` watermark write.**
   Once the digest layer is stable and end-to-end tested, remove
   `lastAcked` advancement from the ack handler. The watermark
   becomes purely a hint for incremental performance, not a
   correctness gate. Optionally rename the column to
   `lastSentHintLamportPerPeer` to make the change in semantics
   explicit.

8. **Documentation update.** Update `docs/architecture.md` with the
   final protocol shape and `docs/protocol-reference.md` with the
   canonical wire protocol.

Each step ships independently with passing tests before the next
begins, so the codebase remains shippable at every commit.

---

## 5. Methodology — what was learned about debugging

A few diagnostic-method notes worth retaining
section.

### 5.1 The discipline of evidence-before-fix

All three bugs in §2 share a structural property: the symptom (data
not propagating) was the same; the root cause was different in each
case; and the wrong fix in each case would have masked the bug below
it. Bug A's surgical fix (`lazy: false`) would have looked like it
worked for the duration of one screen-flow, then re-failed. Bug B's
quick fix (a length-prefix or tighter overflow) would not have
addressed the misalignment-resync issue. Bug C's quick fix (clear
`lastAcked` once) would have re-failed as soon as the receiving phone
sent its first high-lamport row. The discipline of writing down a
hypothesis and instrumenting before changing code is the only thing
that prevents this kind of layered failure from becoming a multi-week
debugging slog.

The single most useful instrumentation pattern: at every component
boundary, log the input, log the output, and log the local state
that mediates between them. For sync this meant five log lines:
`_sendLocalDelta` (boundary: sync engine ↔ DAO), `processDataUpdate`
(boundary: coordinator ↔ engine), the ack handler (boundary:
coordinator ↔ repo), the bloc (boundary: bloc ↔ engine), and the
ESP32 router (boundary: phone ↔ phone via firmware). With those five
lines in place, each subsequent reproduction unambiguously identified
the next failing layer.

### 5.2 Architectural smells as bug indicators

Bug A in particular is a bug whose fix is *primarily* architectural,
not behavioural. The lazy `BlocProvider` is doing exactly what the
documentation says it does. The mistake is structural: putting
critical pipeline behaviour in a UI bloc creates a coupling between
"sync is alive" and "user has visited a particular screen." That
coupling is what failed.

An architectural smell that should have been caught at design time:
"long-lived stateful service is created lazily on UI mount." Any
critical-path service that meets that description should be eagerly
constructed, period. The pattern repeats across many Flutter
applications — anywhere a Bloc owns a Stream subscription and is
created via `BlocProvider(create: ...)` rather than `BlocProvider.value(...)`.
Worth recording as a project-level convention.

### 5.3 Length-less protocols and resync tokens

Bug B is a classic bug class. Any framing protocol that lacks an
explicit length prefix or out-of-band synchronisation needs a
*resync token* — a byte sequence whose appearance unambiguously means
"a new message starts here." JSON has one (`{`); CBOR does not;
length-prefixed framing avoids the question entirely. The resync
token must be honoured: any pre-token bytes are treated as garbage
and discarded, not interpreted.

The fact that this bug took two reproductions to find — even though
the failure was deterministic and reproducible — is itself a lesson
in how byte-level protocol bugs hide. Hex-dumping the rx buffer at
the moment of failure would have shown the misaligned `}` prefix
immediately. Adding a "dump rx buffer when growing past 4 KB"
diagnostic earlier would have shaved hours off the discovery time.

### 5.4 When to choose self-healing over correctness-by-construction

Bug C is the most subtle. There exists a "correct" fix that addresses
the watermark semantics precisely (per-message ack tracking). It is
~50 lines of code. It works. The reason we chose anti-entropy
*anyway* is that the codebase had now demonstrated *two prior
classes of bug* (A and B) where incremental sync silently dropped
data, and there was no reason to believe we had enumerated all such
classes. The anti-entropy layer is correctness-by-recovery: rather
than guarantee that no class of bug ever causes silent loss, it
guarantees that any silent loss is detected and repaired within a
bounded time window.

This is a tradeoff specific to systems built with a long tail of
unknown failure modes — distributed systems, embedded firmware,
heterogeneous platforms. For systems with smaller failure surfaces
(a single-process unit-tested module), correctness-by-construction
remains the right choice. The principle: **prefer construction when
the failure surface is small and well-enumerated; prefer recovery
when the failure surface is broad and partially unknown.**

---

## 6. Outstanding work (as of writing)

- §4 implementation steps 1–8.
- Sub-tree Merkle (§3.6.9) if measured throughput on a large
  dataset proves prohibitive. Currently a deferred upgrade path.
- Authentication (§3.7) — outside the prototype scope
  but must be addressed before any real-world deployment.
- Per-row content checksums (§3.7) — would catch silent SQLite-level
  corruption. Currently not justified; revisit if any field-test
  evidence of corruption appears.

---

## 7. References

- Demers, A. et al. *Epidemic algorithms for replicated database
  maintenance*. PODC '87.
- Lamport, L. *Time, clocks, and the ordering of events in a
  distributed system*. CACM 1978.
- DeCandia, G. et al. *Dynamo: Amazon's highly available key-value
  store*. SOSP '07.
- Lakshman, A. & Malik, P. *Cassandra — A decentralized structured
  storage system*. LADIS '09.
- Internal: `docs/architecture.md` (system overview) and
  `docs/development-guide.md` (test harness and mesh-simulation tools).

---

## 8. Phase A — conflict resilience layer landed

The earlier sections of this document close out the gossip-and-LWW
era of the sync stack: §4 leaves the question of "what happens when
two phones edit the same row" deliberately unanswered beyond "the
higher Lamport timestamp wins, deterministically." Phase A replaces
that single sentence with a structured *detection* layer that surfaces every
genuinely concurrent edit, preserves the loser as inspectable
evidence, and stops the data layer from silently discarding a
clinician's intent.

This section records what landed and why, in the order a reader
encountering the live codebase should understand it. Phase B (the
clinician-facing modal, inbox, toasts, top-bar dot indicator, and
the resolution-write flow) sits on top of this scaffolding and is
explicitly out of scope for the changes described below.

### 8.1 Schema bumps v3 → v7

Four contiguous migrations were added, each gated by an idempotency
guard so that re-running against a partially-migrated database is
safe (the guard catches SQLite's "duplicate column" error message
text rather than relying on exception type, since the underlying
driver throws a generic `SqliteException` for many reasons):

- **v3 → v4 (`patients`).** Drops `version INTEGER`. Adds
  `parent_lamport INTEGER`, `parent_row_hash TEXT`, `row_leaf_hash
  TEXT`, and `conflict_pending INTEGER DEFAULT 0`. The first two
  are the *parent-match* pointers (see §8.2); the third is the
  truncated 128-bit row digest used to detect concurrent edits;
  the fourth is the reconciler's "this row has unresolved branches"
  bit, denormalised so the edit-form banner can be queried without a
  join.

- **v4 → v5 (`medical_records`).** Same column delta as patients —
  records and patients share the parent-match path because they are
  both single-row LWW-style entities under the legacy model.

- **v5 → v6 (`vital_signs`).** Drops `version`. Adds `row_leaf_hash`
  and `corrects_vital_id TEXT NULL`. Crucially, vitals do *not* get
  `parent_lamport` / `parent_row_hash`: vitals are a *G-Set* in
  Phase A's model (see §8.3). The `corrects_vital_id` column is the
  G-Set's correction pointer — a row whose `corrects_vital_id` is
  non-null supersedes the referenced row in the UI but both rows
  remain physically present.

- **v6 → v7 (new `conflict_branches` table).** Receives every loser
  branch produced by the parent-match detector. Indexed on
  `(table_name, row_id)` so the reconciler and the resolution
  modal can fetch all branches for a given record in O(log N).

The idempotency guard for ADD COLUMN migrations matches the *message
text* of the SQLite "duplicate column" error rather than the
exception class, which earlier turned out to be too coarse: the guard had
swallowed unrelated schema errors.

### 8.2 Parent-match adopted for patients and medical_records

The legacy LWW resolver (`ConflictResolver`, removed when parent-match conflict handling shipped) treated every incoming row as "is your Lamport greater than
mine? if so, overwrite." Under parent-match the receiver instead
asks "did you fork from the same parent I'm currently on?" formalised
as:

1. Both peers compute a 128-bit `row_leaf_hash` from the row's
   convergence-relevant columns. Each DAO's `_contentHashFor` helper
   defines the exact per-table field set; parent pointers,
   `row_leaf_hash`, and `conflict_pending` are excluded.
2. Every edit writes the *previous* row's leaf hash into
   `parent_row_hash` and the previous row's Lamport timestamp into
   `parent_lamport`.
3. An inbound row whose `(parent_lamport, parent_row_hash)` matches
   the local row's *current* `(lamport, row_leaf_hash)` is a
   fast-forward and gets applied. Anything else is a *branch* — the
   inbound row's payload is written verbatim into
   `conflict_branches`, the local row's `conflict_pending` bit is
   set to 1, and the local row itself is left alone.

Two corner cases are handled explicitly in the implementation:

- The **sentinel hash** (`sentinelHash`) — the leaf hash of a row
  that has just been deleted. A delete that arrives with a mismatched
  parent now creates a *delete branch* rather than silently winning,
  which is what the legacy LWW path did.
- The **null-parent row** — every row migrated forward from schema
  v3 has `parent_lamport = NULL`. The detector treats NULL as an
  unmatchable parent so the first edit after migration always
  produces a branch; this is conservative but correct, and the
  reconciler clears it as soon as the user resolves.

### 8.3 Vitals as a G-Set

Vitals never overwrite. The receive path in `SyncEngine` calls
`VitalSignsDao.insertIfAbsent` (the G-Set receive-path method): if
the primary key is already present the inbound row is dropped on the
floor and no conflict is raised. The historical concern — "what if
someone takes a measurement and then realises five seconds later
they read the wrong number off the cuff" — is handled by
`corrects_vital_id`: the corrected row is a *new* row whose
`corrects_vital_id` points at the mis-measured one. Both rows
remain in the database; the UI displays the corrected reading and
shows the original as a strikethrough in the audit trail. Medical
sign-off requires the rejected reading to remain
inspectable, and LWW-overwriting it is a compliance hazard.

The local-write path (the in-app form when a clinician enters a new
vital) still goes through `VitalSignsDao.upsert`, which is now
annotated `@Deprecated` and reserved for that path plus test
fixtures. Sync writes go strictly through `insertIfAbsent`.

### 8.4 Conflict queue, reconciler, and the dot widget

Three Phase A artefacts wire the detector layer into the rest of
the app:

- **`ConflictQueueService`**. Read-only API over the
  `conflict_branches` table. Exposes `branchesFor(tableName,
  rowId)` for the resolution modal and `totalPendingCount()` for
  the inbox badge. The service is a thin wrapper today but the
  intent is that Phase D telemetry hooks (`conflict_raised`,
  `conflict_resolved_local`, `conflict_resolved_remote`) all flow
  through it once they're added.

- **The `conflict_pending` reconciler**. A small
  background task that, on app start and after every sync round,
  walks the `conflict_branches` table and ensures the `conflict_pending`
  bit on each parent row agrees with the actual branch count. This
  is the recovery path for any case where the bit got out of sync —
  typically because a peer's resolution arrived between the branch
  write and the bit update, or because the device crashed between
  the two writes. The reconciler is deliberately idempotent: it
  computes the truth from `conflict_branches` and overwrites the
  bit; it does not try to be clever.

- **The dot widget**. A tiny per-row UI
  primitive that reads `conflict_pending` and renders a small
  amber circle in the relevant table row. Lives in
  `lib/features/sync/widgets/conflict_row_dot.dart` and has a
  golden test for both states. The widget is the *only* Phase A
  UI artefact — the modal, inbox, and edit-form banner are all
  Phase B work.

### 8.5 Test inventory

Phase A added coverage spanning DAO, service, mesh-simulation, and widget
layers; the existing mesh suite was preserved with updated assertions
(LWW-winner expectations replaced by branch-count expectations). One scale
test is currently skipped: the 20-phone × 50-patient scale scenario in
`test/mesh/scenarios/scale_test.dart`. Investigation of the legacy scale skip confirmed
that the *correctness* concern flagged when it was first skipped is gone (fresh
UUIDs ⇒ pure G-Set ⇒ no parent-mismatch possible). What remains is a
*performance* ceiling: the in-process bus + digest layer cannot work through
20 × 50 = 1000 rows × ~5 anti-entropy rounds in any reasonable budget. The
skip annotation now records this explicitly and points at Phase D, where the
digest sweep will get real instrumentation and either be batched or the
scenario rewritten against a smaller N.
- The legacy `'version': 1` wire pin on patient / medical_record /
  vital sync payloads was dropped once compatibility analysis confirmed
  no consumer reads the field. `SyncMeta` no longer carries
  `version` at all. Backward compatibility with v3 – v5 peers is
  therefore not preserved — Phase A's full landing makes this
  acceptable, since every deployed device is on schema v7 once it
  has migrated.

The detector layer is now the contract Phase B's UI sits on top of:
every concurrent edit becomes a row in `conflict_branches`, every
branched row carries a settable `conflict_pending` bit, and every
read path can ask "are there pending conflicts here?" without
joining across tables.


## 9. Phase E — hardware-smoke-test findings (2-phone, 1-ESP32)

The protocol layer that Phases A–D delivered passed every simulator
scenario. Running it against two physical phones tethered to a single
ESP32 mesh node surfaced five distinct production defects, none of
which the in-process harness had caught. Each is described below
because the failures are themselves useful evaluation evidence: the digest
layer, parent-match detection, and Merkle anti-entropy each made
defensible design choices that turned out to *leak* additional
correctness obligations onto layers above and below.

The order is the order of discovery; the labels (Bug 1, A, B, C, D, E)
match the commit history.

### 9.1 Bug 1 — empty `senderDeviceId` defeats ESP32 routing exclusion

**Observed.** The ESP32 serial log showed `[Router] Forwarding ... to
2 phones` for every `merkle_walk_request` and `row_request`, even
though there were only two phones connected. The same messages were
landing on their own originator. The 50-slot queue cycled to "Full —
dropping oldest" within seconds; legitimate `data_update` and
`conflict_resolution` writes were evicted; conflicts appeared to
"resurrect" on every re-sync.

**Root cause.** `MerkleWalkCoordinator.localDeviceId` defaulted to
`''` and `SyncEngine._coordinatorFor(peerId)` never plumbed the real
device id through. Every walk-family envelope therefore left with
`senderDeviceId = ''`. The ESP32 `RoutingTable::getPhoneHandles`
filter relies on `pair.first != excludeDeviceId`; empty string never
equals any real device id, so the message fanned out to every phone
including the originator.

**Fix.** Make `_coordinatorFor` async, await `_requireLocalDeviceId()`
from device metadata, pass into the coordinator. The walk-message
emission code already passed `localDeviceId` into the envelope; it
just had nothing to pass before.

**Lesson.** Default-empty identity fields are a footgun in any
routing layer that filters by identity equality. The DAO already had
a non-null assertion on device metadata; the coordinator constructor
should have inherited it. A second review pass caught one
related coverage gap (no test asserted `senderDeviceId` on outbound
`row_request` envelopes), now fixed.

### 9.2 Bug A — receive-side duplicate-`data_update` storm

**Observed.** Even after Bug 1, the conflict modal showed `36/37
versions of the same thing` on a single patient. The Lamport clock
kept ticking past the last legitimate write. Each anti-entropy round
produced more branches without any user action.

**Root cause.** The ESP32 re-flushes its entire 50-slot queue to a
phone on every inbound `sync_request`. The same `data_update` arrives
with the **same** messageId on every flush. `processDataUpdate` had no
dedup; each replay (a) advanced the Lamport clock and (b) failed the
parent-match check (incoming.parent_lamport never changed; local had
since advanced), raising a branch.

**Fix.** A bounded LRU on the phone (200 entries × 10-min TTL) keyed
by inbound `messageId`. Short-circuits at the top of
`processDataUpdate` before any clock work, DAO lookup, or branch
write.

**Lesson.** Application-layer dedup must complement transport-layer
dedup. The ESP32's per-message-id dedup prevents loops *within* the
mesh forwarding logic; it does nothing to stop replays driven by the
flush-on-sync_request semantics. Defence-in-depth: the phone protects
its own invariants regardless of what the network layer does.

### 9.3 Bug B — digest_announce with empty roots is silently ignored

**Observed.** A freshly-wiped phone (`pm clear`) could not pull rows
from a peer that had data. The peer's `digest_announce` arrived on
the wire — `[BLE] → decoded digest_announce` — but the receiver
emitted `[SYNC_ENGINE] digest_announce ... carried no recognised
tables — ignoring` and no walk fired.

**Root cause.** `handleDigestAnnounce` filtered the `roots` payload
with `v is String && v.isNotEmpty`. A fresh-DB phone's Merkle tree is
empty, so `MerkleTreeBuilder.buildForPatients()` etc. return root
`''`. The receiver discarded the envelope as malformed.

**Fix.** Accept `v is String` (including `''`) as a valid root. An
empty-string root is a legitimate "peer has nothing for this table"
signal; the mismatch check below correctly fires a walk that pushes
the local rows.

**Lesson.** Sentinel values must be designed into the protocol, not
treated as malformed input. The same pattern caught us once before
(schema-v4 metadata migration: `row_leaf_hash` was made nullable explicitly so
"not yet computed" could be expressed). The digest layer's docstring
now codifies the empty-root convention.

### 9.4 Bug C — primary keys rendered as "(empty)" in the conflict modal

**Observed.** The conflict resolution modal listed `patientId` as a
conflicting field with the local card reading "(empty)" and the
remote card carrying a UUID. Same for `recordId` on medical records.
Operators were being asked to "choose" between an empty primary key
and a valid one — meaningless, since primary keys are immutable.

**Root cause.** `conflict_resolution_screen.dart::_patientToEntry`
builds the local `BranchEntry.fields` map from the typed `Patient`
data class, *omitting* `patientId` (since it's the row identity, not
a "field"). The remote `_branchToEntry` decodes `payload_json` from
`conflict_branches` directly, which **does** carry `patientId` (it's
the wire format from `_patientToJson`). `computeFieldSet` unioned the
keys and saw `patientId` only on the remote side, classifying it as
"conflicted" with local = null → rendered as "(empty)".

**Fix.** Add `patientId`, `recordId`, `vitalId` to
`_kHiddenFields`. Primary keys are immutable by definition; never
surface them as a choice. Golden snapshots regenerated.

**Lesson.** Display-layer set unions over differently-shaped
in-memory and on-wire representations need explicit reconciliation.
The wire format and the typed-row representation are both correct
for their respective purposes; the bug is in the assumption that the
union of their fields is a meaningful set.

### 9.5 Bug D — Merkle row-request fulfilment defeats messageId dedup

**Observed.** After Bug A's dedup was in place, conflicts still
stacked at a slower rate. The user's modal said "12 versions" rather
than "37", but the bug class was the same — the same patient
re-arriving repeatedly as a branch.

**Root cause.** The Merkle bisection walk emits `row_request` for a
divergent leaf. The peer fulfils with a **fresh-UUID** `data_update`
envelope carrying identical row content. messageId dedup misses
(different uuid). Parent-match then fails: `incoming.parent_lamport`
is null (it's the original create's metadata, faithfully reflected
by the peer), `local.lamport` is the inserted lamport (e.g. 12), so
`null != 12` raises a branch.

**Fix.** A structural-identity short-circuit at the top of
`_processPatients` and `_processMedicalRecords`. If local already has
a row at the same lamport with the same content hash and the same
`is_deleted`, skip silently. No upsert, no branch, no clock work
beyond the messageId-dedup tick that already happened.

**Lesson.** Merkle anti-entropy and parent-match conflict detection
are independent layers with no shared notion of message identity.
The row-request fulfilment path generates a "new" message by every
measure the system tracks, even though it carries previously-known
content. The structural-identity guard is the bridge: it asks
"do we already know this exact row state?" rather than "have we seen
this messageId?".

DateTime drift was suspected but ruled out — patient leaf hashing's
UTC-second normalisation is still in place end-to-end on both DAOs
and `sync_engine.dart`.

### 9.6 Bug E — ESP32 queue lacks per-peer delivery tracking (root cause)

**Observed.** Even with Bugs A and D fixed, the ESP32 serial log
showed sustained `merkle_walk_*` traffic between sync rounds, the
phones' UI was sluggish under sync load, and the queue churned
through messages it didn't need to.

**Root cause.** `MessageQueue::getAll()` returned every non-expired
queued entry. `MessageRouter::handleSyncRequest` blindly flushed all
of them to the requesting phone. There was no record of who had
already received what. A phone that had just gotten a `data_update`
via live fan-out would receive it *again* on its next periodic
`sync_request`. The receiver-side dedup (Bug A) and structural-
identity guard (Bug D) prevented the replays from corrupting state,
but the radio time and the merkle-walk traffic they triggered were
both real costs.

**Fix.** Per-message delivery tracking on the ESP32:
- `QueuedMessage::deliveredTo` (vector of device ids) per entry.
- `enqueue(messageId, json, liveRecipients)` accepts the set of
  phones that got the live fan-out, pre-marking them.
- `getUndeliveredFor(deviceId)` replaces `getAll()` — returns only
  entries not yet delivered to that phone, marks them delivered
  atomically.
- `handleSyncRequest` consumes the filtered list.
- `handleDataUpdate` and `handleDigestRelay` capture the live
  recipients via `_routing.getDeviceId(handle)` and pass them on
  enqueue.

Mirrored in `mobile-app/lib/testing/virtual_esp32_relay.dart` so the
in-process harness models firmware behaviour. The Dart mirror marks
delivered *before* the await on the route call (caught in an independent
review pass) so a cancelled or thrown send leaves the entry treated as
delivered, matching firmware's synchronous semantics.

**Lesson.** Bugs A and D were defensive — receiver-side guards that
made the system tolerate misbehaving traffic. Bug E was the actual
correctness invariant the network layer should have been
maintaining all along. The patches stay because defence-in-depth is
the right architecture (the receiver should never raise a spurious
conflict regardless of what the queue does), but the server-side
fix is what closes the loop.

### 9.7 Defence-in-depth, in summary

The Phase E debugging session locked in a layered correctness
contract:

| Layer | Invariant | Mechanism |
|---|---|---|
| ESP32 queue | A given (peer, messageId) pair is delivered exactly once. | Per-message `deliveredTo` vector + `getUndeliveredFor()`. |
| Phone transport | Inbound `messageId` is processed exactly once. | LRU dedup (200 entries × 10 min). |
| Phone application | Structurally-identical row content does not raise spurious conflicts. | Content-hash + lamport + is_deleted short-circuit in `_processPatients` / `_processMedicalRecords`. |
| Phone routing | Outbound walk/row envelopes carry `senderDeviceId`. | `localDeviceId` plumbed through `_coordinatorFor`. |
| Phone display | Primary keys never appear as conflict choices. | `_kHiddenFields` includes `patientId`, `recordId`, `vitalId`. |
| Protocol | Empty-root digests trigger walks, not silent ignore. | `handleDigestAnnounce` accepts `v is String`. |

Each layer holds its own invariant. Together they make the
2-phone / 1-ESP32 smoke test stable enough for repeatable evaluation.

### 9.8 What the live test confirmed about the predecessor design

- The digest-driven anti-entropy from `§3` works in principle and
  scales to real BLE timing, but only once the ESP32 queue is aware
  of per-peer delivery (§9.6). Pre-fix, every digest round triggered
  enough Merkle traffic to overload the 50-slot queue.
- Parent-match conflict detection (`conflict-resilience-design.md` §4)
  is correct *and* needs the structural-identity guard from §9.5 to
  cover the Merkle row-request fulfilment case. The two together are
  the production-ready conflict gate.
- The G-Set treatment of vital signs (`conflict-resilience-design.md` §4.2)
  was not exercised in this smoke test; deferred to a
  follow-up scenario.

---

## 10. Phase F — ESP↔ESP per-hop reliable transport (2026-06-01)

Phase E stabilised the **1-ESP32 / 2-phone** topology. The moment the
mesh was extended to **2-ESP32 / 1-phone** — a message originating on a
phone, relayed ESP→ESP, then fanned out — *nothing crossed the second
hop intact*. Phase F is the diagnosis and redesign of the inter-relay
transport. It is the clearest "empirical failure drives architecture"
story in the project, so the debugging sequence is preserved in full.

### 10.1 The four bugs, in the order the hardware surfaced them

Each requirement of the final design traces to a specific observed
failure. The diagnosis used the systematic-debugging discipline:
instrument the boundary, gather evidence, eliminate hypotheses, only
then fix.

| # | Symptom on the wire | Root cause |
|---|---|---|
| 1 | A node **rebooted** (`entry 0x400805e4`) the instant a >509 B `data_update` was hop-forwarded. | The peer write used `dataChar->writeValue(json, len, false)` **unchunked**. For `len > MTU-3`, NimBLE takes its *blocking* long-write path (`ble_gattc_write_long` → `ulTaskNotifyTake(portMAX_DELAY)`). That send ran inside the NimBLE host-task callback, so the host task blocked waiting for a write-completion only it could deliver → **self-deadlock → task-watchdog reset**. Sub-509 B messages survived because they take the non-blocking `ble_gattc_write_no_rsp_flat` fast path — which is exactly why `peer_hello`/acks always worked and only the bulk forward crashed. |
| 2 | Receiver got **3 of 4 chunks** (the `off=1000` chunk missing); `notify()` return value ignored. | Host-side **enqueue failures are silently dropped**. Under burst, the controller mbuf pool fills, `notify()` fails, and the code never checked. (Crucially: a BLE *connection* already has link-layer ACK+retransmit — the loss was at the host, not the radio.) |
| 3 | One dropped chunk left a message incomplete **forever**; every subsequent message piled in behind it; buffer climbed to overflow. | Reassembly was "concatenate per-peer, parse until the buffer is valid JSON." With no framing, a single lost chunk poisons the buffer and all following messages. |
| 4 | A message bounced dfea→2b8a→dfea (hop 0→1→2), amplifying traffic. | Flood-forward with no split-horizon. Dedup *would* break the loop — but only on a message that parses, which (3) prevented. |

A false trail worth recording for the diagnostic history: the first
two hypotheses were **heap-exhaustion truncation** and **serialisation
corruption** (a `"success"`→`"succe"`+heap-pointer artefact). Targeted
byte-level diagnostics (`measureJson` vs `serializeJson` written bytes,
`freeHeap`/`maxAlloc`, per-chunk tail hex on both send and receive)
**eliminated both** — the builders were byte-perfect with ~180 KB free.
The discipline of *instrument-then-eliminate* prevented fixing a
non-bug.

### 10.2 Why the 1-ESP / 2-phone topology never showed this

The decisive question. Four properties made Phase E dodge every
failure mode that Phase F hits at once:

1. **The lossy hop only exists ESP→ESP.** Phone→ESP is a *write*
   (flow-controlled, ordered). ESP→central is *notify* (unconfirmed).
   In the phone topology the only notifies are small single-chunk
   acks; bulk data always travels inbound via reliable writes.
2. **Per-handle isolation vs. one shared peer buffer.** Phone messages
   reassemble in a buffer keyed by `connHandle`; the peer path lumped
   every message from a peer into one buffer.
3. **Phones are request/response; ESPs burst.** A relay mid-forward
   fires a burst of notifies — the condition that overruns the
   controller.
4. **No routing loop with one ESP.**

The phone receiver also already self-heals (`findFirstJsonObject`
skips garbage before the first `{`); the ESP32 `MsgBuf` never got the
same treatment.

### 10.3 The design decision: per-hop reliability, not end-to-end

Off-the-shelf **BLE Mesh** (managed flooding over connectionless ADV)
was the original intention but was rejected as too heavy for a
connection-oriented relay. The literature pointed the way regardless:
**production meshes put reliability at each link (hop-by-hop)** —
802.15.4 / Thread MAC ACK every unicast frame; BLE Mesh adds segmented
block-ACK; IP mesh leans on TCP only for what link-layer ACK misses. A
router forwards over reliable *links* and does not track end-to-end
delivery.

The key reframing: a BLE *connection* already provides link-layer
ACK+retransmit, so "notify is lossy" was imprecise — the loss was a
host-side flow-control bug. What was missing was a deterministic
per-hop **handshake** so a relay *knows* the next hop received a
message. The resulting design was:

> Per-hop **stop-and-wait ARQ** (per-message ACK, ≤3 retransmits,
> give-up→reconnect-replay) on a **dedicated** `PEER_RELAY_CHAR` GATT
> characteristic, framed with a 7-byte binary header `{type, targetNode,
> seq, chunkIdx, chunkCount}`. Per-peer FreeRTOS TX task + FreeRTOS
> queues for cross-core hand-off. Managed flooding kept (TTL + messageId
> dedup + split-horizon). Phone↔ESP path unchanged.

Alternatives considered and rejected: best-effort + lean on Merkle
anti-entropy (**circular** — anti-entropy rides the same transport, so
if the hop delivers nothing, nothing reconciles); length-prefix framing
on the *shared* characteristic (forces a Flutter change); BLE
indications (depends on NimBLE's confirm-wait, the same blocking trap
that just deadlocked us). A **dedicated** characteristic isolates the
framed/ACKed peer traffic from phones entirely — the cleanest answer to
NimBLE-Arduino 1.4.3 exposing only *broadcast* notify.

### 10.4 Implementation shape

The design separates a portable, dependency-free **core** (unit-tested
on the host) from a thin Arduino/NimBLE **glue** layer:

| Unit | Responsibility | Tested |
|---|---|---|
| `peer/PeerFrame.h` | 7-byte big-endian header codec | native (3) |
| `peer/PeerReassembler.h` | per-peer reassembly + completed-seq idempotency (re-ACK a retransmit without re-dispatching) | native (6) |
| `peer/PeerArq.h` | stop-and-wait state machine (IDLE→SENDING→AWAIT_ACK, retransmit, give-up), mock-sink driven | native (5) |
| `PeerTransport.{h,cpp}` | per-peer FreeRTOS TX task + queues; bridges the core to BLE write/notify; deferred teardown | hardware |
| router / discovery / GATT wiring | dedicated char + `onSubscribe` guard; `handlePeerInbound`; split-horizon; ACK-gated `markDelivered` | hardware |

This improves on Phase E's *mirror-class* native tests (which test a
copy of the logic): the core is Arduino-free **by design**, so the
native suite (now 44 tests) exercises the *real* production headers.

The constraint that shaped everything: **no blocking BLE op or
`delay()` inside a NimBLE host-task callback** (that was bug #1).
Callbacks parse + enqueue only; a dedicated TX task does the
send/wait/retransmit, where blocking is safe. Delivery is recorded
only on the per-hop ACK (`getUndeliveredFor` became a pure read), so a
give-up or mid-transfer disconnect leaves a message queued for
reconnect replay — never silently lost.

### 10.5 Two-pass adversarial review (methodology)

The design and the implementation were each put through an independent
reviewer before hardware. This caught defects that *compile + unit
tests cannot see* and is itself a methodology data-point:

- **Design red-team** (pre-implementation): forced the cross-core
  primitive choice (FreeRTOS queues over a core-local `portMUX`),
  ACK-gated delivery tracking, transport-level retransmit idempotency,
  and the `onSubscribe` peer guard.
- **Implementation review** (post-implementation): found three
  hardware-only defects — (a) `delete PeerTransport` blocking the
  NimBLE **host task** ~200 ms on disconnect; (b) a teardown
  timeout→use-after-free time-bomb; (c) a `MessageQueue` data race
  introduced by the new TX task writing a non-thread-safe `std::deque`
  concurrently with the host/loop tasks. All fixed (deferred-delete off
  the host task; `portMAX_DELAY` teardown; a FreeRTOS mutex on the
  queue).
- **Broad firmware audit**: surfaced a latent signed/unsigned
  watermark-poisoning bug (`senderLamportClock` as `int` vs a `uint32`
  watermark — a negative value pins it to ~4 × 10⁹ and silences every
  phone), a `std::set` racy read, and several robustness gaps, all
  fixed. A residual **concurrency-hardening** set (host-task fan-out
  `delay()`, cross-core map access, blocking connect on the loop task)
  was deferred as out-of-scope for the 2-node topology.

### 10.6 Status

Implemented with native transport coverage. The 2-ESP / 2-phone topology was
hardware-validated on 2026-06-04 (§13): forwarding and reassembly worked in
both directions, reconnect replay recovered loss, and fresh-device backfill
converged. That run also surfaced the MSYS single-block RX ceiling that the
single-relay topology could not expose.

## 11. Phase G — manifest reconciliation and reliable phone delivery (2026-06-03)

Phase F made the ESP↔ESP hop reliable. With that in place, attention
returned to the original blocker on the **2-phone / 1-ESP32** topology:
a fresh, empty phone could not pull historical `medical_records` from an
established peer, and even steady-state convergence stalled. Phase G is
the diagnosis and redesign of two layers at once — the anti-entropy
*reconciliation* (the Merkle walk) and the phone-delivery *transport* —
followed by a full critical evaluation of the protocol stack (§11.5).

### 11.1 The failure cascade, in the order it surfaced

| # | Symptom on the wire | Root cause |
|---|---|---|
| 1 | A fresh empty phone never received historical `medical_records`; two established phones showed persistent root divergence the walk never closed. | The Merkle **bisection walk** addresses subtrees by tree *path*, but the tree is rank-balanced over random UUID leaves, so the same logical row sits at a different path on two phones whose datasets differ in size. Path-vs-key drift made the walk recurse without ever converging on the divergent rows. |
| 2 | The Samsung phone received all but the **last chunk** of multi-chunk messages; the relay's `notify()` self-echoed to every subscriber. | NimBLE-Arduino 1.4.3's `NimBLECharacteristic::notify()` is a **broadcast** to all subscribers that returns `void`. Per-connection delivery was impossible, and host mbuf-pool exhaustion (12-block default) silently dropped the tail chunk with no error reaching the app. |
| 3 | A 9-record (~4.5 KB) `data_update` was **discarded mid-relay**; `batch_row_done` reported it sent but the rows never arrived. | The ESP reassembly buffer was capped at 4096 B; an oversized message overran it and the whole buffer was dropped. The phone batched by row *count* (`syncBatchSize`), which is byte-blind. |

### 11.2 Reconciliation: from Merkle walk to manifest exchange

The walk's fragility is **structural, not a bug**. A Merkle tree gives an
O(log n) *digest*, but its internal *paths* are an artefact of insertion
order and tree shape, not of the key space. Two phones with different row
counts build differently-shaped trees over the same UUIDs, so "the
subtree at path 0-1-1" denotes different rows on each side; bisection
chases moving targets.

The replacement keeps the Merkle **root** as the cheap divergence
*detector* but reconciles by **manifest exchange**. The divergent table's
`(rowId, leafHash)` pairs are streamed in cursor-paginated
`manifest_page`s — guarded by a `baseRoot` so a mid-pull dataset change
restarts the pull cleanly — the initiator **set-diffs** the assembled
manifest against its own leaf hashes, and pulls exactly the divergent
rowIds in bounded `batch_row_request`s. Set-diff is key-addressed, so it
is immune to tree-shape drift. The cost is **O(n) manifest bytes per
divergent table** instead of O(log n) walk round-trips — a deliberate
trade, defensible at clinical dataset sizes and revisited in §11.5. The
Merkle walk envelopes remain in the codebase (relayed but dormant);
the manifest path is the live reconciliation for divergent tables.

### 11.3 Transport: per-connection notify and byte-bounded delivery

Per-connection delivery replaced the broadcast notify by dropping to the
NimBLE host API: `ble_gatts_notify_custom(connHandle, attHandle, om)`
sends to one connection, and `om == nullptr` from
`ble_hs_mbuf_from_flat` is the *only* back-pressure signal — a non-zero
`rc` is **structural** (a closed or bad handle), not transient.
`notifyChunk()` retries on pool exhaustion (bounded, ~240 ms worst case)
and **aborts the message** on a structural error rather than emitting
chunks the reassembler cannot resync. The host mbuf pool was enlarged
(`CONFIG_BT_NIMBLE_MSYS1_BLOCK_COUNT=32`) so back-pressure *blocks* the
sender instead of dropping.

On the phone, `byteBoundedBatches` replaced count-based batching: each
`data_update` is held to ~3 KB so a handful of large rows cannot overrun
the relay buffer, which was itself raised to 8192 B (defense-in-depth —
a single unsplittable row can still exceed 3.7 KB). An oversized row
ships alone, forcing any in-progress batch to flush first so it is never
merged onto a partial batch.

### 11.4 Correctness hardening from the protocol evaluation

A full critical evaluation of the stack was then conducted and reconciled
with an independent adversarial review (§11.5). Three
correctness items were found and fixed:

- **Manifest livelock.** A peer written-to continuously during a pull
  returns a fresh `baseRoot` on every page, restarting the pull from
  page 0 without bound — it never settles, so the per-peer cooldown never
  applies and the single shared relay is monopolised. A restart budget
  (default 5) aborts the session past the budget, deferring to the next
  digest round once writes quiesce (`ManifestSyncCoordinator` restart budget).
- **Lamport clock durability.** The device clock could regress across a
  crash, letting a later local write reuse a Lamport already emitted on
  the wire: the persist was deferred past the network send on several
  paths, and the metadata write was a plain overwrite vulnerable to
  interleaved async persists. Closed by (a) a **MAX-write** metadata
  update (monotonic under interleaving), (b) a **self-healing `init()`**
  that seeds from `max(stored, highest row lamport)`, (c)
  **persist-before-send** on fresh control ticks, and (d) using
  `_clock.current` rather than a new tick for re-shipped rows (which also
  removed ~3-per-flush clock inflation). Conflict-resolution merge
  merge writes now persist the clock they advance.
- **Queue delivery semantics.** The relay marks a queued message
  "delivered" to a phone optimistically, without a per-message ACK
  (unlike the ARQ-gated peer hop). This was confirmed **defensible by
  design**, not a bug: the marking exists to suppress Bug-E replay
  (§9.6), and *anti-entropy*, not the queue, is the delivery guarantee —
  a dropped chunk is re-detected and re-pulled on the next digest round,
  exactly as observed on the bench. The residual
  store-and-forward-to-offline-phone eviction edge is recorded as a known
  limitation, deliberately **not** closed by ACK-gating, which would risk
  a Bug-E regression for a loss anti-entropy already heals.

### 11.5 Methodology: two independent reviews, reconciled

The evaluation was run as **two independent passes** — a layer-by-layer
critique and an independent adversarial review of the same source — then
reconciled. Agreement was high: both ranked **length-prefixed framing**
the top latent risk (the brace-depth reassembler cannot resync after a
lost chunk; §10.1 bug 3 is the same failure on the peer path), and both
flagged the **O(n) manifest trade-off** and the **documentation lag** as
the highest-risk areas. The second pass sharpened three open
questions into concrete findings — out-of-order delivery creating *false*
conflicts (a causally-later edit arriving first fails parent-match); the
sentinel **resolution ripple** when two peers hold different branch sets;
and vitals being a G-Set *with a delete-tombstone exception* (§8.3), not
a pure G-Set — and, on the implementation-review pass, caught a missed
clock-persist in the conflict-resolution path that the design pass had
not covered. This is the same two-pass adversarial discipline as Phase F
(§10.5), and it again caught defects that compilation and unit tests
could not.

### 11.6 Status

**Hardware-verified** on 2 phones / 1 ESP32: `medical_records` converge,
including the empty-phone backfill that motivated the phase. The implementation
is in `MessageQueue`, `ManifestSyncCoordinator`, `byteBoundedBatches`, and
`LamportClockService`. Length-prefixed framing is described in §12, and the
subsequent 2-ESP multi-hop validation is recorded in §13.

## 12. Phase H — phone↔ESP length-prefixed framing (2026-06-03)

§10.1 bug 3 and §11.1 trace to one root: the phone↔ESP path *guessed*
message boundaries (brace-depth on the phone, try-parse-the-buffer on the
ESP), so a single lost or duplicated chunk desynced the stream until a
coincidental valid parse. Byte-bounding (§11.3) made drops rare; it did not
fix the framing. Phase H replaces boundary-guessing with an explicit
length + CRC frame.

### 12.1 The frame

An 8-byte big-endian header — magic `0xF15C`, version, flags, uint16
length, CRC-16/CCITT-FALSE — then the UTF-8 JSON payload, on
`DATA_TRANSFER_CHAR`, **both directions** (phone writes, ESP notifies, and
the ESP↔ESP `peer_hello` that rides the same characteristic). The receiver
reads the header, accumulates *exactly* `length` bytes, validates the CRC,
and emits — no brace-counting. A dropped chunk costs one message + a
resync, not the stream.

### 12.2 Resync and the phantom-length guard

On a bad magic/version/flags/length/CRC the reader scans forward to the
next magic. The subtle case is a **truncated** frame whose declared length
the following bytes never satisfy: a naive reader head-of-line-blocks
forever. The guard scans the buffered bytes for the next frame's magic
while a frame is incomplete; because **`0xF15C` cannot occur in valid
UTF-8** (`0xF1` is a 4-byte lead byte, `0x5C` is not a continuation byte),
the magic is a reliable frame-start marker — the truncated frame is detected
the moment the next frame's header arrives, so recovery is bounded by
next-frame arrival.

### 12.3 Shared codec, hard flag-day

A dependency-free codec on each side (`frame_codec.dart` / `FrameCodec.h`,
natively unit-tested like `PeerFrame`) plus a resync reassembler, pinned to
**byte-identical Dart↔C++ behaviour** by canonical CRC vectors
(`123456789` → `0x29B1`). Hard flag-day: the brace-depth and try-parse
paths are deleted; all four devices flash together. The harness rides the
production path (`SimPhoneNode` builds the production `BLEManager` /
`BleTransport`); the standalone `hardware-test` / `MacBleTransport` app is a
documented casualty.

### 12.4 Two-pass adversarial review (methodology)

Same discipline as §10.5 / §11.5. The independent adversarial review
rejected the initial design, catching two P1 blockers it would have
shipped: the head-of-line wedge (fixed by the phantom-length guard) and
`peer_hello` bypassing the framing on `DATA_TRANSFER_CHAR`. A re-review
confirmed the revised design; a second review pass found **no Critical/High**
in the code, plus minor items (a hot-path
per-chunk diagnostic inflating the stall window; a `String`-construction
allocation; a defensive `peer_hello` length guard). Two deferred MEDIUM
findings — a known-failed notify still suppressing queue replay, and the
peer path not independently enforcing the 8192 cap — are the same
best-effort-queue / *anti-entropy-is-the-guarantee* design as Bug E (§9.6)
and the §11.4 queue decision.

### 12.5 Status

Codec + reassembler unit-tested both sides (native **58/58**; mobile
`frame_codec` **20/20**); both firmware envs build clean; the brace-depth +
try-parse paths are gone.
**Pending coordinated hardware validation** (flash all four;
regress `medical_records` convergence + empty-phone backfill over the framed
wire). **→ hardware-validated 2026-06-04, §13.**

## 13. Phase F + H hardware validation — the 2-ESP mesh and the MSYS RX ceiling (2026-06-04)

Phase F (§10) gave the ESP↔ESP hop a reliable ARQ but was *never run on two
ESPs*; Phase H (§12) framed the phone↔ESP wire but awaited a flag-day flash.
Validating both at once on the **2-phone / 2-ESP** topology — the
the largest open gap at the time — surfaced a third bug that
neither unit tests, two rounds of adversarial review, nor the 1-ESP topology
could have shown, because it lived in a NimBLE host behaviour that only
manifests when an ESP32 is the **central** of a peer pair. The framing (Phase
H) itself was uneventful on the phone path; all the drama was on the peer path,
and the framing is what made the bug *observable*.

### 13.1 The bug the framing exposed

Flashed and paired, the two relays connected, exchanged a framed `peer_hello`,
and began relaying — then every multi-chunk message crossing the peer hop was
rejected by the receiving phone's parser as `IncompleteInput`. The framing
worked (phone↔ESP convergence was clean); the **ESP→ESP** payloads arrived
malformed. Crucially, the symptom was *not* a lost chunk — the ARQ reported
delivery and the reassembler reported `Complete`. The assembled JSON was simply
wrong.

### 13.2 Two wrong theories, and the diagnostic that ended the guessing

The failure was chased through two plausible-but-wrong hypotheses before an
empirical diagnostic settled it — a textbook case of §5's "stop guessing, add
evidence at the component boundary."

| # | Hypothesis | Why it was plausible | How it was falsified |
|---|---|---|---|
| 1 | **Low-MTU truncation:** a notify sent before MTU negotiation completes clips the tail of a chunk. | The peer link negotiates MTU asynchronously; an early frame *could* be clipped. | A 2-byte `payloadLen` field was added to the peer header (`FRAME_HEADER_LEN` 7→9) so the reassembler could **reject** a short chunk (`len != payloadLen → Incomplete → ARQ retransmits`). After flashing, the truncation branch **never fired** — every chunk arrived with `got == declPayload`. The frame was *full length*. |
| 2 | **Embedded NUL:** `_onComplete(String(msg.c_str()))` truncates at the first `0x00`, so a NUL anywhere in the payload clips the dispatched string. | `String(const char*)` does stop at NUL; the assembled `std::string` could legitimately differ from the dispatched `String`. | A canary logged `msg.size()` (the `std::string`) against `String(c_str()).length()`. They *did* differ — but the canary also revealed the real shape, which neither theory predicted. |

The decisive diagnostic logged, per frame, `declPayload` vs `got` and, on
completion, the assembled `std::string` length, the `String` length, and the
last byte. It printed the same boundary on two *different-sized* messages:

```
[PeerRx] COMPLETE msg=401 str=266 lastByte=0x22
[PeerRx] COMPLETE msg=398 str=266 lastByte=0x00
```

A 401-byte and a 398-byte message both collapsing to **exactly 266** usable
bytes is not truncation (which would track the message) and not a NUL at a
content-dependent offset — it is a **fixed ceiling**. That constant is the tell.

### 13.3 The root cause: the ESP-as-central single-block RX ceiling

266 bytes is the usable size of one **NimBLE MSYS mbuf block** (the default
~292-byte block less header overhead). When an ESP32 is the *central* of a peer
pair, an inbound notification larger than one block is delivered with only its
**first block** populated and the tail **zero-padded** — the multi-block mbuf
chain is silently dropped at the host/RX boundary. A 410-byte peer frame
therefore arrived as 266 real bytes plus NUL fill, and the reassembler, seeing a
frame of the *declared* length (the padding made `got == declPayload`), happily
dispatched the corrupt payload. This is why **theory 1's length guard never
fired** — the frame was the right length; only its tail was fiction.

The asymmetry is the key insight, and it explains why no prior topology caught
it: **the phone↔ESP path is immune** because the phone is the central there and
the phone's own stack reassembles its RX; only when an *ESP32* is the central —
which only happens on the ESP↔ESP peer pair, only on a ≥2-ESP topology — is the
single-block delivery limit on the receive side exposed. Phase F's unit tests
exercised the codec and ARQ in `native`, where there is no mbuf layer at all.

### 13.4 The fix: frames under one block, plus the field that made it visible

The fix keeps every whole peer frame within one mbuf block:
`PEER_CHUNK_PAYLOAD` was set to **240** bytes → a 249-byte frame (9-byte header
+ 240), safely under the ~266 ceiling. Messages larger than 240 bytes split
into multiple frames, each individually under the block size, reassembled by the
existing chunk-sequencing path — a 1820-byte `manifest_page` becomes eight
frames (`idx 0/8 … 7/8`), each `got == declPayload`, the last marking `Complete`.

The 2-byte `payloadLen` field from theory 1 was **kept even though its original
truncation theory was wrong**: it is what makes a future clip *detectable* at
all (without it, a short chunk is appended blind), and it is what let the
diagnostic distinguish "full frame, padded tail" (`got == declPayload`, the MSYS
bug) from "genuinely short frame" (`got < declPayload`). The wrong hypothesis
left behind a correct, load-bearing piece of the protocol. The per-connection
`notifyPeerFrame()` (`ble_gatts_notify_custom(connHandle, …)`) from the same
debugging round is retained — it is the correct send-side primitive regardless.

### 13.5 Outcome, cost, and methodology

On the fix, the full reconciliation traverses the two-hop relay both directions:
`digest_announce → manifest_request → manifest_page → batch_row_* →
data_update`, every `[PeerRx] COMPLETE` showing `msg == str` and `lastByte=0x7d`
(`}`), Lamport watermarks advancing, and — the acceptance test — an **uninstalled,
empty phone backfilling the entire dataset** across phone↔ESP↔ESP↔phone. Heap
stayed ~170 KB, no reboots.

The cost is throughput: 240-byte chunks make the peer hop **stop-and-wait per
frame**, so a large message is many ACK-gated round-trips (the empty-phone
backfill is visibly slower than the 1-ESP case). This is a correctness-first
trade; raising `CONFIG_BT_NIMBLE_MSYS1_BLOCK_SIZE` to let the chunk grow back is
the noted throughput optimisation, deliberately deferred until after the
evidence runs so a working mesh is not disturbed.

The methodology data-point is sharper than Phase F/G/H's: here the two-pass
adversarial review was **actively wrong** (theory 1), and the initial
embedded-NUL hypothesis was **partially wrong** (theory 2). What closed it was
neither review nor reasoning but a **byte-level diagnostic at the component boundary** — and the
length-prefixed framing of Phase H is precisely what made that boundary
measurable (declared-vs-received length is only a question you can *ask* once the
wire carries a length). Phase H paid for itself not by preventing this bug but
by making it diagnosable in one log line. The verbose tracer is retained behind
a runtime flag (`gPeerRxDebug`, toggled live with `pdbg1`/`pdbg0` on the serial
console) with the embedded-NUL canary left unconditional, so a regression of any
of the three failure modes is one keystroke — or zero — from visible.

**Status.** 2-phone / 2-ESP multi-hop hardware-validated: steady-state
convergence and empty-phone backfill both traverse the two-hop relay. This
closes the 2-ESP multi-hop validation gap and confirms the phone↔ESP framing
on hardware. The length guards are in
`mobile-app/lib/features/sync/transport/frame_codec.dart` and
`embedded/ESP32-Mesh-Node/src/FrameCodec.h`; the 240-byte peer chunk limit is
`PEER_CHUNK_PAYLOAD` in `config.h`, and the runtime `pdbg` toggle is handled
by the firmware test-mode path.

## 14. The 3-node hardening — from a relay chain to a self-healing mesh (2026-06-04/05)

§13 validated a 2-ESP chain on hardware. But two ESP relays in a line is the
*minimum* multi-hop case, not the system this project set out to build. The root
of the design is a **mesh**: relay nodes that discover one another, form whatever
topology the radio permits, and keep phones in sync across it. A 2-node chain
exercises the mesh's *relay* function; it does not exercise the property that
makes a mesh worth building — **redundancy**. Extending to a third node forced
that question, and surfaced that the firmware was memory-unsafe the moment a node
held more than one peer at a time.

### 14.1 What makes it a mesh, not a relay chain

A chain A–B–C is a **degenerate mesh**: a single path with B as a single point of
failure. The defining properties of a mesh are absent. The system targets, and
(after this work) exhibits, four:

1. **Self-organising.** Nodes pair pairwise under a deterministic rule — the
   higher BLE address dials, the lower accepts — with no coordinator, and each
   node holds a **bounded neighbour set** (≤ 2 peer links) so per-node load is
   fixed regardless of how many nodes are in range.
2. **Multi-path / no single point of failure.** With three or more co-located
   nodes the graph is cyclic; every node has an alternate path.
3. **Self-healing.** A dropped node or link triggers idempotent teardown, the
   surviving graph reconciles by anti-entropy, and a periodic rescan re-forms the
   edge when the node returns — no operator action.
4. **Topology-independent convergence.** Because conflict resolution is
   anti-entropy-driven (§11), it converges over *any* connected graph; the mesh
   layer's only obligation is to keep the graph connected, which it does
   redundantly.

### 14.2 The evaluation: a memory-safety problem, not a routing one

A two-pass resilience evaluation, including an independent adversarial review,
found that the routing math is topology-general and already correct
at three nodes — flood + per-hop TTL + dedup + split-horizon + per-hop ARQ +
anti-entropy do not break. The blocker was **concurrency**. Two `std::map`s of
peer transports — `MessageRouter`'s fan-out map and `NodeDiscovery`'s
central-role maps — are mutated from the **Arduino loop task** (peer connect) and
the **NimBLE host task** (disconnect / inbound callbacks), and one is *iterated
during fan-out* on the host task, all without locks. At two nodes each node held
exactly **one** peer link in **one** role, so the two tasks never collided on the
same entry. The first time a node holds **two** peer links — the middle of a
chain, or *every* node of a triangle — they do, and the unguarded maps corrupt.
Both evaluation passes independently ranked these the top risk.

### 14.3 The design

The fix is memory-safety, structured in three parts:

- **CRITICAL #1 — a thread-safe `PeerRegistry`.** A header-only, dependency-free
  registry (so the *real* class is unit-tested natively, not a mirror) replaces
  the raw fan-out map. Every method takes a lock; `forEachExcept` runs the
  send callback *under* the lock (the callback is a non-blocking `xQueueSend`);
  and `remove(id, expectedPtr)` is **compare-and-erase** so a stale teardown
  cannot erase a freshly-reconnected transport (the ABA hazard).
- **CRITICAL #2 — address-keyed `PeerLink` + idempotent `teardownPeer`.** Each
  central link is a record keyed by the scan address (known before the deviceId
  is read), guarded by a FreeRTOS mutex. Teardown is a single idempotent helper
  that *claims* the link once and is the only path that frees state; the
  disconnect callback and the setup-time `isConnected()` guards both route to it.
  **Client deletion is deferred to the loop task** so a host-task disconnect can
  never free a `NimBLEClient` the loop task is mid-setup on. Publication to the
  fan-out registry happens **atomically under the link mutex**, and only *after*
  a `peer_hello` write-with-response confirms the peer built its receive path.
- **Behavioural layer.** The `peer_hello` reorder closes a black-hole (replaying
  queued frames before the peripheral had a transport to receive them);
  link-aware advertising counts *all* live links and reserves a reconnect slot;
  the connect is one-bounded-attempt-per-loop; the deferred-delete list is
  intrusive (no heap allocation under a spinlock) with an idempotent latch.

### 14.4 Methodology — multi-pass adversarial review

The design-and-review process caught **eight distinct classes of concurrency
and lifetime defect before a single one reached
hardware**, none of which compilation or the 67-test native suite surfaces:

1. a copyable lock-guard that would double-release the semaphore;
2. an unchecked mutex-creation;
3. a double-`scheduleDelete` that turned the intrusive free-list into a
   self-cycle (infinite loop + double-free);
4. a notify callback outliving the transport it captured (RX use-after-free);
5. a teardown re-entering itself and freeing its own callback;
6. an advertising state-cache going stale against NimBLE's auto-stop-on-connect
   (silently undiscoverable) and an unbounded `peer_hello` write stalling the loop;
7. a **fast-reconnect cross-task use-after-free** — a transport published to the
   registry then immediately scheduled for deletion — that *only the final
   whole-implementation review could see*, because it lived in the interaction of
   three separate tasks, not in any one;
8. (registry/key, const-correctness, and sizing refinements rolled in alongside).

Each is a crash or corruption that would have manifested on the bench as an
intermittent reboot — the exact class of bug that is brutal to diagnose on an
embedded target and cheap to prevent in review. This supports the document's
methodology contribution: **adversarial, multi-pass review is the right tool for
embedded concurrency**, and the *holistic* pass (defect 7) catches a category the
per-component passes structurally cannot.

### 14.5 The triangle — evaluated safe, and bounded

With the per-node multi-link case made safe, the **triangle (full 3-node mesh)**
was pulled back into scope and put through the same two-pass evaluation. Verdict:
**safe as-is.**

- **Dual-central works.** `CONFIG_BT_NIMBLE_MAX_CONNECTIONS = 5` is a single
  shared connection pool (no separate central/peripheral caps), so the
  highest-address node opens two client connections while still serving phones —
  the triangle always forms.
- **The flood is bounded by construction.** Because dedup-add precedes forward
  and each re-forward decrements TTL, a message is re-circulated at most ≈ edges ×
  TTL times even if it is evicted from the dedup cache — finite, not a storm.
- **Self-healing** falls out of the teardown + anti-entropy + rescan path: pull a
  node and the other two reconcile over their surviving edge.

Two guardrails were added: `DEDUP_CACHE_SIZE` 100 → 512 (headroom
under a mesh-wide backfill — efficiency, not a correctness need), and a
**`PEER_MAX_LINKS = 2`** per-node cap (a race-free atomic counter,
inc-on-establish / dec-on-teardown, enforced at both admission points) so a node
in a denser-than-intended deployment cannot accumulate links until it exhausts
its TX tasks, heap, or slots. The cap is a no-op at three nodes and a real
mesh property — a bounded neighbour degree — beyond them.

### 14.6 Evidence structure and the honest scaling boundary

The reframe gives the evaluation **two** complementary demonstrations
rather than one: the **chain** (A–B–C, A out of range of C) demonstrates
multi-hop *relay* and is the C3 evidence scenario; the **triangle** demonstrates
*mesh resilience* — its headline figure is a node pulled mid-sync with the two
survivors converging directly over the remaining edge, an outcome a chain cannot
produce. The bring-up sequences accordingly: chain first to de-risk the
concurrency on the simplest topology, then the triangle for the resilience
result.

The boundary is stated honestly: the lock-based design plus flood routing is
sound for a **small mesh (≲ 4 nodes)**. Past that, a single mesh-owner task
(actor model) and a smarter, non-flooding routing scheme would be required.
That scalability redesign is the one substantial deferred item.

### 14.7 Status

The three-node hardening includes native coverage for the concurrency and
transport invariants. Hardware bring-up confirmed dual-role pairing, chain
convergence, fresh-device backfill, and triangle convergence under light
incremental load. Heavy bulk traffic on the redundant triangle edge remains
unvalidated and can exhaust the BLE mbuf pool; watch `freeHeap` and transport
backpressure during any follow-up load run.
