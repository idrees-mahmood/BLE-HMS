# Evaluation runbook

This document is the reproducible procedure behind every empirical
claim made by this project. Each section names a claim, the
scenario that produces the evidence, the exact `test_id` convention,
the SQL queries / report sections that feed each table or figure,
and the operator actions required.

The text maps each scenario directly to its captured evidence so a reviewer can
cross-reference claims, runs, and outputs in one pass.

For the field-deployment mechanics (flashing, configuring, starting
the director, etc.) see
[`harness/runs/README.md`](../harness/runs/README.md). For the
table layouts populated from those runs see
[`docs/results-template.md`](./results-template.md).

---

## Cross-reference: claims, scenarios, runs

| Claim # | Evaluated claim | Scenario | `test_id` convention | Hardware verification item |
|---------|--------------------|----------|----------------------|------------------------|
| C1 | Two-site convergence within 30s with no faults. | 01-baseline-convergence | `baseline-convergence-<YYYYMMDD>-<NN>` | hardware verification (1) |
| C2 | Anti-entropy reconciles a 60s partition without data loss. | 02-partition-heal | `partition-heal-<YYYYMMDD>-<NN>` | hardware verification (2) |
| C3 | Multi-hop forwarding via a chain-middle relay. | 03-three-site-chain | `three-site-chain-<YYYYMMDD>-<NN>` | hardware verification (3) |
| C4 | Bounded message volume per scenario. | All three | (as above) | implied by C1-C3 |
| C5 | Deterministic conflict resolution under concurrent edit. | (Phase 6 worked example) | `concurrent-edit-and-add-<YYYYMMDD>-<NN>` | inherited from conflict worked example step 4 |
| C6 | Lossless conflict detection: zero silently-dropped edits under concurrent writes. | 04-conflict-detection | `conflict-detection-<YYYYMMDD>-<NN>` | (in-sim only) |
| C7 | Manifest-path byte accounting against the implemented applied-row estimate. | 05-merkle-efficiency | `merkle-efficiency-k<K>-<YYYYMMDD>-<NN>` | manifest bandwidth evaluation |
| C8 | Bounded ripple under N-way concurrent edit: depth ≤ 3 in expected workflows. | 06-ripple-bound | `ripple-bound-<YYYYMMDD>-<NN>` | (in-sim only) |

The numbered hardware verification items are executed by the matching C1–C3
procedures below.

---

## C1 — Two-site convergence within 30s

### Scenario
`harness/scenarios/example/01-baseline-convergence.dart` — 2 sites,
1 sim role each, 1 seed write + 1 edit + 1 add. Asserts
`ConvergesWithin(30s)`, `AllRolesAgree(patient)`,
`EndToEndLatencyP99(under: 5s)`, `NoLamportRegressions`.

### Operator actions

1. Two ESP32s, two laptops at sites A and B (hardware verification item 1).
2. Follow `harness/runs/README.md` Steps 1-5 with
   `--scenario /tmp/01-baseline-convergence.scenario.yaml`
   and `TEST_ID=baseline-convergence-<YYYYMMDD>-<NN>`.
3. Wait 60s after `begin` before issuing `end` to give the system
   30s of margin past the assertion deadline.
4. Generate the report (Step 6).
5. Retain `report-$TEST_ID.md` and `events/<TEST_ID>.db` as reproducibility
   artefacts. Time budget: 1 hour.

### Expected report sections

The Markdown report (Phase 5 `ReportRenderer`) must contain:

- **Header**: `PASS` if all four assertions pass.
- **Assertions table**: 4 rows, all `pass`.
- **Per-table convergence**: `patient` row, `divergent_pairs = 0`.
- **Bandwidth**: bytes_total below `MessageCountBelow`'s default
  budget.

### Expected SQL outputs

Run against `events/<TEST_ID>.db`:

```sql
-- Every role wrote at least once.
SELECT device_id, COUNT(*) AS writes
  FROM events
 WHERE test_id = '<TEST_ID>' AND event_type = 'local_write'
 GROUP BY device_id;
-- Expect: 2 rows (sim-A1 with ≥2 writes, sim-B1 with ≥1 write).

-- Every local_write was followed by a data_update_applied on every
-- other role.
SELECT row_id, COUNT(DISTINCT device_id) AS receivers
  FROM (
    SELECT json_extract(payload, '$.row_id') AS row_id, device_id
      FROM events
     WHERE test_id = '<TEST_ID>'
       AND event_type = 'data_update_applied'
  )
 GROUP BY row_id;
-- Expect: each row reaches both devices (count=2).

-- No Lamport regressions.
SELECT device_id, COUNT(*) AS regressions
  FROM events e1
 WHERE test_id = '<TEST_ID>'
   AND EXISTS (
     SELECT 1 FROM events e2
      WHERE e2.test_id = e1.test_id
        AND e2.device_id = e1.device_id
        AND e2.id < e1.id
        AND e2.lamport > e1.lamport
   )
 GROUP BY device_id;
-- Expect: 0 rows.
```

---

## C2 — Anti-entropy reconciles a 60s partition

### Scenario
`harness/scenarios/example/02-partition-heal.dart` — 2 sites,
partition `{1}` vs `{2}` for T+5s..T+65s. Both sides write blind.
After heal, asserts `ConvergesWithin(95s)`, `AllRolesAgree(patient)`,
`EndToEndLatencyP99(under: 90s)`, `NoLamportRegressions`,
`NoDataLoss`.

### Operator actions

1. Use the C1 hardware setup for verification item 2.
2. Follow `harness/runs/README.md` Steps 1-5 with
   `--scenario /tmp/02-partition-heal.scenario.yaml` and
   `TEST_ID=partition-heal-<YYYYMMDD>-<NN>`.
3. Manually disconnect site-B's laptop's wifi at T+5s (after
   `begin`). The partition action in the scenario is a logical
   partition routed via the cross-role inspector; for hardware we
   *additionally* sever the WS so the director sees real
   disconnection. The WS reconnects automatically after the heal.
4. Wait 120s after `begin` before issuing `end`.
5. Generate the report.
6. Time budget: 1 hour.

### Expected report sections

- **Header**: `PASS` if all five assertions pass.
- **Assertions table**: 5 rows, all `pass`. Pay special attention
  to `no_data_loss` — its detail field should contain
  `tombstone-overrides=0` and `recovered_after_heal>=2`.
- **Per-table convergence**: divergent pairs = 0 by end of run.
- **Anti-entropy summary**: at least one digest round per peer
  pair fired *after* the heal moment.

### Expected SQL outputs

```sql
-- Both sides wrote during the partition window.
SELECT device_id, COUNT(*) AS writes_during_partition
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type = 'local_write'
   AND wall_time_ms BETWEEN <T+5000> AND <T+65000>
 GROUP BY device_id;
-- Expect: 2 rows, each with ≥1 write.

-- Anti-entropy round fired after the heal moment.
SELECT COUNT(*) AS post_heal_digests
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type = 'digest_announced'
   AND wall_time_ms > <T+65000>;
-- Expect: ≥ 2.

-- Every row written during partition was eventually applied on the
-- other side.
WITH writes AS (
  SELECT json_extract(payload, '$.row_id') AS row_id,
         device_id AS author
    FROM events
   WHERE test_id = '<TEST_ID>' AND event_type = 'local_write'
)
SELECT w.row_id, w.author, COUNT(DISTINCT a.device_id) AS appliers
  FROM writes w
  LEFT JOIN events a
    ON a.test_id = '<TEST_ID>'
   AND a.event_type = 'data_update_applied'
   AND json_extract(a.payload, '$.row_id') = w.row_id
   AND a.device_id <> w.author
 GROUP BY w.row_id;
-- Expect: every w.row_id has appliers ≥ 1 by end of run.
```

---

## C3 — Multi-hop forwarding via a chain-middle relay

### Scenario
`harness/scenarios/example/03-three-site-chain.dart` — 3 sites
(A-B-C), only adjacent pairs in BLE range. Asserts the headline
four-pack plus `MeshFanOutEfficiency(min: 0.8)` and
`AntiEntropyRoundCount(below: 5)`.

### Operator actions

1. Three ESP32s in a physical chain (~10m between adjacent nodes,
   A NOT in range of C — verify with `nrfconnect`). This is hardware
   verification item 3.
2. Follow `harness/runs/README.md` Steps 1-5 with
   `--scenario /tmp/03-three-site-chain.scenario.yaml` and
   `TEST_ID=three-site-chain-<YYYYMMDD>-<NN>`.
3. Wait 90s after `begin`.
4. Generate the report.
5. Time budget: 2 hours (BLE-range characterisation often forces
   one or two physical re-positionings).

### Expected report sections

- **Header**: `PASS` if all six assertions pass.
- **Assertions table**: 6 rows. Watch
  `mesh_fan_out_efficiency`'s detail line — for a chain it is
  expected to be ~1.0; below 0.8 indicates an isolated relay.
- **Anti-entropy summary**: round count below 5 per peer pair.

### Expected SQL outputs

```sql
-- Multi-hop: confirm site C received site A's writes.
SELECT COUNT(*) AS a_to_c_propagations
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type = 'data_update_applied'
   AND device_id = 'sim-C1'
   AND json_extract(payload, '$.sender_device_id') = 'sim-A1';
-- Expect: ≥ 1.

-- Mesh fan-out: each unique mesh_forward message_id reached at
-- least 1 receiver.
SELECT json_extract(payload, '$.message_id') AS mid,
       MAX(CAST(json_extract(payload, '$.fan_out') AS INTEGER)) AS max_fan_out
  FROM events
 WHERE test_id = '<TEST_ID>' AND event_type = 'mesh_forward'
 GROUP BY mid
 ORDER BY max_fan_out;
-- Expect: every mid has max_fan_out ≥ 1.

-- Anti-entropy round count per peer pair.
SELECT json_extract(payload, '$.peer_a_device') || '↔' ||
       json_extract(payload, '$.peer_b_device') AS pair,
       COUNT(*) AS rounds
  FROM events
 WHERE test_id = '<TEST_ID>' AND event_type = 'digest_compared'
 GROUP BY pair;
-- Expect: every pair has rounds < 5.
```

---

## C4 — Bounded message volume

`MessageCountBelow(10000)` is included as a guard rail in the
worked example and could be added to the Phase 7 example scenarios
if an explicit volume-bound figure is needed. The C1-C3 reports back this
claim; if any single run exceeds 10k messages the operator must record the
deviation with the captured run.

### Expected SQL output (per run)

```sql
SELECT COUNT(*) AS message_count
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type IN ('data_update_sent', 'digest_announced',
                      'mesh_forward');
-- Expect: < 10000 for any of C1, C2, C3.
```

---

## C5 — Deterministic conflict resolution

The Phase 6 worked example
(`harness/scenarios/example/scenario_concurrent_edit_and_add.dart`)
already exercises this. Operator runs it once on real hardware
(piggy-backing on the C1 setup) and captures
`report-concurrent-edit-and-add-<DATE>-01.md`. The
`ConflictResolutionDeterminism` primitive's pass-detail field
backs the claim.

---

## Hardware-verification runs (hardware verification)

The hardware evidence set requires three real-BLE runs, reproduced
here as the operator's checklist:

1. **Two-site real-BLE smoke test.** Scenario 01. Maps to claim C1.
   Report file: `report-baseline-convergence-<DATE>-01.md`.
2. **Partition heal real-BLE.** Scenario 02. Maps to claim C2.
   Report file: `report-partition-heal-<DATE>-01.md`.
3. **Three-site chain real-BLE.** Scenario 03. Maps to claim C3.
   Report file: `report-three-site-chain-<DATE>-01.md`.

Retain each captured report with the corresponding event database. Total
real-hardware time: ~4 hours.

---

## Appendix mapping

| Appendix item | Source |
|---------------|--------|
| Field-deployment runbook | `harness/runs/README.md` |
| Site config templates | `harness/runs/config.example/site-{A,B,C}.yaml` |
| Scenario source code | `harness/scenarios/example/0[1-3]-*.dart` |
| Per-run report files | (operator-captured per Step 6 above) |
| Per-run SQLite databases | (operator-captured from `events/`) |
| Results table | `docs/results-template.md` |

---

## Phase C: manifest anti-entropy validation on real hardware

The in-simulation convergence checks live in
`mobile-app/test/mesh/scenarios/merkle_convergence_test.dart`. A real-radio run
is also required to determine whether the in-sim bandwidth shape survives the
trip through physical BLE. This section is that procedure.

### Setup

- **Hardware**: 2× ESP32 dev boards running the `mesh` environment and two
  macOS site-runner hosts with Bluetooth. A third host may run the director.
- **Topology**: simulated phone A ↔ ESP32 relay 1 ↔ ESP32 relay 2 ↔ simulated
  phone B. Each simulated phone uses the production sync stack through a real
  CoreBluetooth link.
- **Data state**: scenario
  `harness/scenarios/example/05-merkle-efficiency.dart` creates the identical
  baseline on both roles, edits K rows on role 1, and forces digest exchange.
  Its checked-in defaults are N=200 and K=5.

The separate `hardware-test` macOS utility has only **Scan for ESP32**, **Run
Convergence**, and **Add + Edit Fuzz** controls. It is useful for a physical BLE
smoke test but cannot seed an exact N-row baseline or inject an exact K-row
divergence, so it is not the driver for this controlled measurement.

### Pre-flight compatibility note

The original `NodeDiscovery::PeerCallbacks::onConnect` path on the
ESP32 used a `dataChar->writeValue` overload that mismatched the
pinned NimBLE-Arduino library's arity. This blocked the `env:mesh`
build entirely. The current implementation uses the framed byte buffer and
three-argument `writeValue` call in
`embedded/ESP32-Mesh-Node/src/NodeDiscovery.cpp`:

```cpp
dataChar->writeValue(framed.data(), framed.size(), true);
```

The corrected call is retained here to make the toolchain constraint
reproducible.

### Procedure

1. Follow `harness/runs/README.md` Steps 1–4 to flash the relays, configure two
   site runners with one sim slot each, start the director, and connect both
   sites.
2. Run the default N=200, K=5 scenario using the metadata-generation and
   director commands in C7 below. The scenario itself creates the baseline,
   edits five rows, and calls `forceDigest()` on both roles.
3. Confirm both site runners tether their simulated phone to the intended
   relay and that the two relays form the chain.
4. Start a BLE packet capture or capture both relay UART streams before
   issuing `begin`.
5. After the scenario's convergence wait completes, issue `end` and generate
   the run report.
6. Export the capture and tally bytes per message type
   (`digest_announce`, `manifest_request`, `manifest_page`,
   `batch_row_request`, `batch_row_done`, `data_update`).

For other K values, create explicit scenario entrypoints as described in C7;
the director CLI does not accept runtime scenario parameters.

### Acceptance

The hardware byte counts should cluster within ~25% of the in-sim
figures emitted by `merkle_convergence_test.dart` (the test logs
`mesh.bus.bytesByMessageType` in its failure-reason string; capture
those baseline numbers from a completed simulation run before stepping to
hardware).

A deviation larger than 25% is an evaluation finding rather than a test
failure — it almost certainly maps to
BLE framing overhead, retry storms, or a relay queue-eviction event
not reproduced in-sim, all of which are interesting empirical results
in their own right.

Time budget: ~30 minutes for the default K=5 run; allow the same again for
each explicit variant.

---

## C6 — Lossless conflict detection (Phase D)

### Claim

> Under concurrent edits, zero edits are silently dropped. Every
> `local_write` either appears as a `data_update_applied` on every
> other role or surfaces as a `conflict_raised` event whose resolution
> is itself observable in the event log.

### Scenario

`harness/scenarios/example/04-conflict-detection.dart` — two sites
edit the same `patient` row concurrently. Asserts
`EditsLostlessness`, `ConvergesWithin(30s)`,
`AllRolesAgree(patient)`, and `NoLamportRegressions`.

### Procedure — 100-run aggregate

To back the "zero silent loss" headline we run the scenario 100 times
back-to-back and aggregate the pass/fail counts. The in-sim run is
deterministic up to scheduler jitter; 100 trials surfaces any
nondeterministic loss mode that a single run might miss.

1. Generate the metadata sidecar, then run the director CLI from its package
   directory. `HOME_PC_TOKEN` must match the running director:

   ```bash
   cd harness/scenarios
   dart run example/04-conflict-detection.dart --metadata-only \
     > /tmp/conflict-detection.scenario.yaml
   cd ../director
   mkdir -p events
   export HOME_PC_TOKEN='<same token as the running director>'

   for i in $(seq 1 100); do
     TEST_ID="conflict-detection-$(date +%Y%m%d)-$(printf '%02d' $i)"
     dart run bin/director.dart prepare \
       --scenario /tmp/conflict-detection.scenario.yaml \
       --test-id "$TEST_ID"
     dart run bin/director.dart begin --test-id "$TEST_ID"
     sleep 60
     dart run bin/director.dart end --test-id "$TEST_ID"
     dart run bin/director.dart report --test-id "$TEST_ID" \
       --db-dir ./events --out "events/report-$TEST_ID.md"
   done
   ```

2. Aggregate the `EditsLostlessness` outcomes:

   ```bash
   grep -c 'EditsLostlessness.*pass' events/report-conflict-detection-*.md
   # Expect: 100. Any value < 100 is a regression.
   ```

### SQL — silent-loss audit per run

For each run's `events/<TEST_ID>.db`:

```sql
-- Every local_write must either appear as a data_update_applied on
-- the other device, or trigger a conflict_raised event whose row_id
-- matches.
WITH writes AS (
  SELECT json_extract(payload, '$.row_id') AS row_id,
         device_id AS author,
         id AS write_id
    FROM events
   WHERE test_id = '<TEST_ID>'
     AND event_type = 'local_write'
),
applications AS (
  SELECT json_extract(payload, '$.row_id') AS row_id,
         device_id AS applier
    FROM events
   WHERE test_id = '<TEST_ID>'
     AND event_type = 'data_update_applied'
),
conflicts AS (
  SELECT json_extract(payload, '$.row_id') AS row_id
    FROM events
   WHERE test_id = '<TEST_ID>'
     AND event_type = 'conflict_raised'
)
SELECT w.row_id, w.author,
       (SELECT COUNT(*) FROM applications a
         WHERE a.row_id = w.row_id AND a.applier <> w.author) AS appliers,
       (SELECT COUNT(*) FROM conflicts c
         WHERE c.row_id = w.row_id) AS conflicts_seen
  FROM writes w
 WHERE appliers = 0 AND conflicts_seen = 0;
-- Expect: 0 rows. Any returned row is a silently-lost edit.
```

### Acceptance

- Every run's report contains `EditsLostlessness — pass`.
- Aggregate grep across 100 runs returns count = 100.
- The silent-loss SQL audit returns 0 rows on every per-run DB.

### Expected report-renderer output (one run)

```
## Assertions

| Assertion              | Outcome | Detail                                       |
|------------------------|---------|----------------------------------------------|
| EditsLostlessness      | pass    | 4/4 local_writes accounted for (2 applied,   |
|                        |         | 2 surfaced as conflict_raised)               |
| ConvergesWithin(30s)   | pass    | converged at T+18.4s                         |
| EventTypeCountEquals   | pass    | conflict_raised count = 2 (expected 2)       |
```

---

## C7 — Manifest anti-entropy bandwidth (Phase D)

### Claim

> When K rows diverge out of N, the live protocol transfers O(N) compact
> `(rowId, leafHash)` manifest metadata plus O(K) divergent row payloads. The
> current assertion compares those bytes with an applied-row estimate, not an
> N-row resend: distinct `data_update_applied` rows × 300 bytes. In this
> scenario that row count is approximately K. The positional O(K log N) Merkle
> walk is implemented but dormant.

### Scenario

`harness/scenarios/example/05-merkle-efficiency.dart` defaults to N = 200 and
K = 5. It asserts `MerkleBandwidthRatio`; a successful outcome writes
`actual_bytes`, `baseline_bytes`, and `actual_over_baseline` into its diagnostic
text, while failed outcomes also retain those values as structured metrics.

### Procedure — default N=200, K=5 run

```bash
cd harness/scenarios
dart run example/05-merkle-efficiency.dart --metadata-only \
  > /tmp/merkle-efficiency.scenario.yaml
cd ../director
mkdir -p events
export HOME_PC_TOKEN='<same token as the running director>'

TEST_ID="merkle-efficiency-k5-$(date +%Y%m%d)-01"
dart run bin/director.dart prepare \
  --scenario /tmp/merkle-efficiency.scenario.yaml --test-id "$TEST_ID"
dart run bin/director.dart begin --test-id "$TEST_ID"
sleep 90
dart run bin/director.dart end --test-id "$TEST_ID"
dart run bin/director.dart report --test-id "$TEST_ID" \
  --db-dir ./events --out "events/report-$TEST_ID.md"
```

The director CLI has no scenario-parameter flags. To collect other N/K points,
create explicit scenario entrypoints that call
`merkleEfficiency(count: N, divergent: K)`, generate a sidecar from each with
`--metadata-only`, and repeat the commands above.

### SQL — extract bytes-transferred per K

```sql
-- Total bytes transferred by the live manifest exchange for this run.
SELECT SUM(CAST(json_extract(payload, '$.byte_size') AS INTEGER)) AS actual_bytes
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type IN ('manifest_request_received',
                      'manifest_page_sent',
                      'batch_row_request_received',
                      'data_update_sent');

-- Applied-row estimate used by the assertion: unique applied rows × 300 B.
SELECT COUNT(*) * 300 AS baseline_bytes
  FROM (
    SELECT DISTINCT json_extract(payload, '$.table') AS table_name,
                    json_extract(payload, '$.row_id') AS row_id
      FROM events
     WHERE test_id = '<TEST_ID>'
       AND event_type = 'data_update_applied'
       AND json_extract(payload, '$.table') IS NOT NULL
       AND json_extract(payload, '$.row_id') IS NOT NULL
  );

-- Stored assertion outcome. On success, the implementation puts the byte
-- totals and ratio in `diagnostic`; `metrics` is an empty object.
SELECT json_extract(payload, '$.pass') AS passed,
       json_extract(payload, '$.diagnostic') AS diagnostic,
       json_extract(payload, '$.metrics') AS metrics
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type = 'assertion'
   AND json_extract(payload, '$.name') = 'merkle_bandwidth_ratio';
```

Use the first two SQL queries for structured `actual_bytes` and
`baseline_bytes`, then compute `actual_bytes / baseline_bytes`. A successful
`MerkleBandwidthRatio` returns `AssertionResult.pass(diagnostic)`, so its stored
`metrics` object is `{}`; failed outcomes retain the structured metrics map.
Because the N baseline rows are seeded locally on both roles, they do not
produce `data_update_applied` events. For the default five edits,
`baseline_bytes` is therefore approximately `5 × 300 = 1,500` bytes (subject
to the exact distinct rows observed), not `200 × 300 = 60,000` bytes.

### Acceptance

- The assertion passes only when actual manifest-path traffic is less than 50%
  of its applied-row estimate (`distinct applied rows × 300 B`).
- Record manifest metadata and divergent-row bytes separately when comparing
  additional K values.
- Chart: see `results-template.md` "Manifest bandwidth accounting". This
  assertion does not measure avoidance of an N-row/full-table resend.

### Report-renderer output shape (K = 5)

```
## Assertions

| Assertion             | Outcome | Detail                                  |
|-----------------------|---------|-----------------------------------------|
| MerkleBandwidthRatio  | pass/fail | actual=<A>B baseline=<B>B             |
|                       |           | (rows=<R> × 300B) actual/baseline=<Q> |
```

---

## C8 — Bounded ripple under N-way concurrent edit (Phase D)

### Claim

> Even with three concurrent editors of the same row, the resulting
> conflict-resolution ripple stays at depth ≤ 3 in the expected
> workflow. Deeper ripples are rare pathological cases and are
> tracked separately as evaluation findings.

### Scenario

`harness/scenarios/example/06-ripple-bound.dart` — three sites edit
the same `patient` row concurrently. Asserts
`RippleDepthBound(bound: 3)` plus the headline four-pack.

### Procedure — 50-run distribution

```bash
cd harness/scenarios
dart run example/06-ripple-bound.dart --metadata-only \
  > /tmp/ripple-bound.scenario.yaml
cd ../director
mkdir -p events
export HOME_PC_TOKEN='<same token as the running director>'

for i in $(seq 1 50); do
  TEST_ID="ripple-bound-$(date +%Y%m%d)-$(printf '%02d' $i)"
  dart run bin/director.dart prepare \
    --scenario /tmp/ripple-bound.scenario.yaml \
    --test-id "$TEST_ID"
  dart run bin/director.dart begin --test-id "$TEST_ID"
  sleep 120
  dart run bin/director.dart end --test-id "$TEST_ID"
  dart run bin/director.dart report --test-id "$TEST_ID" \
    --db-dir ./events --out "events/report-$TEST_ID.md"
done
```

### SQL — extract ripple depth per run

```sql
-- The deepest chain of conflict_raised → conflict_resolved_* →
-- data_update_applied → conflict_raised … sequences for this run.
-- The assertion records the computed depth in its diagnostic text.
SELECT json_extract(payload, '$.diagnostic') AS ripple_depth_result
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type = 'assertion'
   AND json_extract(payload, '$.name') = 'ripple_depth_bound';

-- Alternatively, count raised conflicts per row to gauge depth from
-- raw events:
SELECT json_extract(payload, '$.row_id') AS row_id,
       COUNT(*) AS conflict_chain_length
  FROM events
 WHERE test_id = '<TEST_ID>'
   AND event_type = 'conflict_raised'
 GROUP BY row_id
 ORDER BY conflict_chain_length DESC
 LIMIT 1;
```

### Acceptance

- `RippleDepthBound(bound: 3)` passes on ≥ 95% of the 50 runs
  (i.e. at most 2 failures across the batch).
- Failures are recorded with their observed depth in
  `results-template.md` "Ripple depth distribution" — they are
  findings, not regressions, under the documented limitations.
- Aggregate:

  ```bash
  PASSES=$(grep -c 'RippleDepthBound.*pass' \
            events/report-ripple-bound-*.md)
  echo "Passes: $PASSES / 50 (acceptance threshold: 48)"
  ```

### Expected report-renderer output (one passing run)

```
## Assertions

| Assertion              | Outcome | Detail                                  |
|------------------------|---------|-----------------------------------------|
| RippleDepthBound(b=3)  | pass    | observed depth = 2 (≤ bound 3)          |
| ConvergesWithin(30s)   | pass    | converged at T+22.1s                    |
| AllRolesAgree(patient) | pass    | 3/3 roles agree on final value          |
| NoLamportRegressions   | pass    | 0 regressions across 3 devices          |
```

---

## Live test status (2026-05-19)

The 2-phone / 1-ESP32 smoke run completed cleanly after six defects
surfaced and were closed. Per-defect detail lives in
`docs/sync-design-evolution.md` §9 and the empirical-validation
section of `docs/conflict-resilience-design.md` §14.
Headline:

- **Convergence without conflicts** on a 1-relay topology with two
  phones. Both phones see identical state after each anti-entropy
  round.
- **Per-peer queue tracking on the ESP32** (`QueuedMessage::deliveredTo` and
  `MessageQueue::getUndeliveredFor`) eliminated the message-replay storm that was
  driving spurious branches.
- **Receiver-side defence-in-depth**: messageId LRU
  (`processDataUpdate`) + structural-identity short-circuit
  (`_processPatients` / `_processMedicalRecords`) ensure the phone
  is robust even if the network layer misbehaves.
- **Cosmetic fix**: primary keys (`patientId`, `recordId`,
  `vitalId`) are now hidden from the conflict modal's field grid.

Outstanding evaluation work:
- C6 (lossless conflict detection) and C8 (ripple bound) require their
  simulation-only harness runs. C7 requires the separate physical
  manifest-bandwidth procedure and measurement documented above. Code shipped;
  data not yet captured.
- Heavy bulk convergence on the three-relay triangle remains unvalidated;
  two-relay bidirectional sync and light-load triangle convergence are
  hardware-validated.
- Startup main-thread jank observed on cold launch in debug mode
  (`Choreographer: Skipped N frames`). Not a correctness issue;
  outside the correctness evaluation. If revisited, track it as production
  polish rather than conflict-resilience evidence.
