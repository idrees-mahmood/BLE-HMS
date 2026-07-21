# Evaluation result templates

Empty table layouts populated from captured report files (see
[`evaluation-runbook.md`](./evaluation-runbook.md) for the
reproduction procedure).

For each numbered run, the operator pastes the corresponding row
from `report-<TEST_ID>.md`'s assertion table or transcribes the
SQL output documented in the evidence runbook.

Notation:

- `<TEST_ID>` follows the convention
  `<scenario>-<YYYYMMDD>-<NN>` from the evidence runbook.
- `n/a` is allowed when an assertion is not registered for that
  scenario; explicitly write `n/a` rather than leaving a cell
  blank.
- All durations in milliseconds unless suffixed.

---

## Table 1 — Headline assertion outcomes

One row per Phase 7 hardware run.

| Run | Scenario | `<TEST_ID>` | Date | converges_within | all_roles_agree(patient) | end_to_end_latency_p99 | no_lamport_regressions | no_data_loss | Other extended primitives | Overall |
|-----|----------|-------------|------|------------------|--------------------------|------------------------|------------------------|--------------|---------------------------|---------|
| 1   | 01-baseline-convergence |   |   |   |   |   |   | n/a | n/a | |
| 2   | 02-partition-heal       |   |   |   |   |   |   |   | n/a | |
| 3   | 03-three-site-chain     |   |   |   |   |   |   | n/a | mfe= , aer= | |

Legend:

- `mfe` = `MeshFanOutEfficiency` measured value.
- `aer` = `AntiEntropyRoundCount` measured value (max across all
  peer pairs).
- Each cell is `pass` / `fail` plus the primitive's reported
  detail (the `ReportRenderer` shipping in Phase 5 produces this
  shape).

## Table 2 — End-to-end latency distribution

One row per Phase 7 hardware run, populated from the latency
histogram the report renderer prints.

| Run | Scenario | `<TEST_ID>` | p50 (ms) | p95 (ms) | p99 (ms) | max (ms) | Sample size |
|-----|----------|-------------|----------|----------|----------|----------|-------------|
| 1   | 01-baseline-convergence |   |   |   |   |   |   |
| 2   | 02-partition-heal       |   |   |   |   |   |   |
| 3   | 03-three-site-chain     |   |   |   |   |   |   |

## Table 3 — Mesh efficiency and anti-entropy

Populated from the `mesh_fan_out_efficiency`,
`anti_entropy_round_count`, `bandwidth_budget`, and
`per_table_convergence(patient)` primitives.

| Run | Mesh fan-out (avg) | A-E rounds (max per pair) | Bytes total | Per-table convergence outcome |
|-----|--------------------|-----------------------------|-------------|-------------------------------|
| 1   |                    |                             |             |                               |
| 2   |                    |                             |             |                               |
| 3   |                    |                             |             |                               |

## Table 4 — Conflict resolution determinism (Phase 6 worked example)

One row per replay of the Phase 6 worked example.

| Run | `<TEST_ID>` | Date | Conflicts detected | Determinism check | Tombstone finality |
|-----|-------------|------|--------------------|-------------------|--------------------|
| 1   |             |      |                    |                   |                    |

## Table 5 — Partition recovery timeline

One row per replay of scenario 02.

| Run | `<TEST_ID>` | Partition start (T+s) | Heal (T+s) | First post-heal digest (T+s) | Convergence (T+s) | Data lost? |
|-----|-------------|-----------------------|------------|-------------------------------|-------------------|------------|
| 1   |             |                       |            |                               |                   |            |

## Table 6 — Multi-hop forwarding (scenario 03)

| Run | `<TEST_ID>` | A→C propagations (count) | A→C latency p99 (ms) | C→A propagations (count) | C→A latency p99 (ms) |
|-----|-------------|---------------------------|------------------------|---------------------------|------------------------|
| 1   |             |                           |                        |                           |                        |

---

## Optional — figures

The report renderer also produces inline ASCII histograms for the
end-to-end latency distribution; a graphical version can be rendered offline
from the same SQLite data.
The query that feeds the figure is:

```sql
SELECT (b.wall_time_ms - a.wall_time_ms) AS latency_ms
  FROM events a
  JOIN events b
    ON a.test_id = b.test_id
   AND a.event_type = 'local_write'
   AND b.event_type = 'data_update_applied'
   AND json_extract(a.payload, '$.row_id')
     = json_extract(b.payload, '$.row_id')
   AND a.device_id <> b.device_id
 WHERE a.test_id = '<TEST_ID>';
```

---

## Table 7 — Manifest anti-entropy bandwidth (Phase C)

Populated from the Phase C hardware verification procedure in
[`evaluation-runbook.md`](./evaluation-runbook.md#phase-c-manifest-anti-entropy-validation-on-real-hardware).
One row per K ∈ {1, 5, 50} where K is the number of content-divergent
patient rows on a 200-row identical baseline.

The in-simulation reference values come from
`mobile-app/test/mesh/scenarios/merkle_convergence_test.dart` —
capture them by running the test with `-r expanded` and grepping the
`mesh.bus.bytesByMessageType` lines emitted on a clean green run.

| Run | K | Hardware bytes (total) | In-sim bytes (total) | Δ (hw / sim) | `merkle_walk_request` bytes | `merkle_walk_response` bytes | `row_request` bytes | `data_update` bytes |
|-----|---|------------------------|----------------------|--------------|-----------------------------|------------------------------|---------------------|----------------------|
| 1   | 1   |   |   |   |   |   |   |   |
| 2   | 5   |   |   |   |   |   |   |   |
| 3   | 50  |   |   |   |   |   |   |   |

## Table 8 — Merkle convergence latency (Phase C)

Wall-clock time from "phone A's first `digest_announce` after the K
divergent rows are injected" to "both phones' patient digests agree
again", measured by the hardware operator with a stopwatch (or, if
the in-app harness exposes it, from the harness's
`anti_entropy_round_completed` event timestamp).

| Run | K | Convergence latency (s) | Manifest bytes | Divergent-row bytes | Notes |
|-----|---|-------------------------|----------------|---------------------|-------|
| 1   | 1   |   |   |   |       |
| 2   | 5   |   |   |   |       |
| 3   | 50  |   |   |   |       |

The anti-entropy evaluation records live manifest-path traffic. Its implemented
comparison value is distinct `data_update_applied` rows × 300 bytes. Because
the N baseline rows are seeded locally on both roles, this value tracks the
approximately K transferred edits rather than all N rows. It therefore does
not measure avoidance of an N-row/full-table resend.

---

## Filling guidance

1. After a hardware run, retain `report-$TEST_ID.md` beside the captured
   event database and link it from the relevant table cell.
2. Transcribe the cell value (`pass` / `fail` plus the report's
   detail) into Table 1; copy the latency percentiles into Table 2;
   copy the mesh / anti-entropy figures into Table 3; etc.
3. If a run had to be repeated due to operator error or hardware
   fault, retain the failed run's report with the run artefacts and
   annotate Table 1's row with a footnote describing the cause —
   transparency about retries strengthens the field-validity
   claim.

---

## Table 9 — Lossless conflict detection (C6, Phase D)

Populated from the 100-run aggregate of
`harness/scenarios/example/04-conflict-detection.dart`
(see [`evaluation-runbook.md` §C6](./evaluation-runbook.md#c6--lossless-conflict-detection-phase-d)).

One row per scenario run. The `edits silently lost` column MUST be
0 for every row — any nonzero value is a regression and is escalated
as an evaluation finding.

| Run | `<TEST_ID>` | Date | Total local_writes | data_update_applied matches | conflict_raised matches | Edits silently lost | EditsLostlessness outcome |
|-----|-------------|------|--------------------|------------------------------|--------------------------|---------------------|---------------------------|
| 1   | conflict-detection-\<DATE\>-01 |  |  |  |  | 0 |  |
| 2   | conflict-detection-\<DATE\>-02 |  |  |  |  | 0 |  |
| 3   | conflict-detection-\<DATE\>-03 |  |  |  |  | 0 |  |
| ... | ...                            |  |  |  |  | 0 |  |
| 100 | conflict-detection-\<DATE\>-100|  |  |  |  | 0 |  |

Summary row (transcribed to
[§9.1, "Convergence properties"](conflict-resilience-design.md#91-convergence-properties)):

| Total runs | Runs with `EditsLostlessness — pass` | Aggregate silent-loss count |
|------------|--------------------------------------|------------------------------|
| 100        |                                      | 0                            |

Filled by:

```bash
grep -c 'EditsLostlessness.*pass' \
  events/report-conflict-detection-*.md
```

---

## Figure 1 — Manifest bandwidth accounting (C7, Phase D)

Generated from the K-sweep of
`harness/scenarios/example/05-merkle-efficiency.dart` at N = 2000
(see [`evaluation-runbook.md` §C7](./evaluation-runbook.md#c7--manifest-anti-entropy-bandwidth-phase-d)).

Plot specification:

- **X axis** — K, the number of divergent rows. Log scale.
  Tick marks at K ∈ {1, 5, 50, 500, 2000}.
- **Y axis** — bytes transferred during anti-entropy. Log scale.
- **Series 1 — Manifest path (measured)**. One point per K, calculated from the
  raw anti-entropy event `byte_size` values.
- **Series 2 — Applied-row estimate**. Distinct `data_update_applied` rows ×
  300 bytes; this varies with the observed transferred rows and is not an
  N-row baseline.
- **Annotations**: identify the assertion threshold of 0.5 and label the O(N)
  manifest-metadata floor.

Source data table (the figure is rendered from this):

| K | actual_bytes | applied_row_estimate_bytes | ratio (actual / estimate) |
|---|---|---|---|
| 1    |  |  |  |
| 5    |  |  | (default target: < 0.5) |
| 50   |  |  |  |
| 500  |  |  |  |
| 2000 |  |  |  |

Commentary: separate the O(N) manifest-page bytes from the O(K) requested-row
bytes. Do not infer full-table-resend avoidance from this assertion.

---

## Table 10 — Hash-width traffic and energy inputs (Phase D)

The tested relay target is an ESP32-WROOM-32 development board using the
PlatformIO `esp32dev` environment. Its module datasheet does not provide a
board-level BLE-transmit supply-current figure, so energy is unavailable unless
voltage and current are measured inline during the same run. With those traces,
calculate energy as `E = ∫ V(t) I(t) dt`; otherwise enter `not measured` and do
not infer energy from radio-on time alone.

| Hash width | Bytes per hash | Radio-on time per A-E round (ms) | Measured energy (mJ) | Evidence |
|------------|----------------|-----------------------------------|----------------------|----------|
| 128-bit    | 16             | (fill only if captured)           | not measured         | implemented width |
| 64-bit     | 8              | not measured                      | not measured         | exact byte-width comparison only |
| 32-bit     | 4              | not measured                      | not measured         | exact byte-width comparison only |

The 64-bit and 32-bit byte counts are exact width comparisons; their timing and
energy cells make no projected performance claim. Replace `not measured` only
when a run at that width captures synchronized inline voltage and current
measurements from the actual board.

Birthday-bound footnote for collision risk at the three widths
(reproduced from
[§5.4, "Hash width — 128 bits"](conflict-resilience-design.md#54-hash-width--128-bits)):

| Hash width | Birthday bound at 10⁴ rows | Birthday bound at 10⁹ rows |
|------------|----------------------------|----------------------------|
| 128-bit    | ~10⁻³²                     | ~10⁻²¹                     |
| 64-bit     | ~10⁻¹²                     | ~3 × 10⁻⁴                  |
| 32-bit     | ~2 × 10⁻⁴                  | ~1.0 (collision certain)   |

---

## Figure 2 — Ripple depth distribution (C8, Phase D)

Histogram generated from the 50-run batch of
`harness/scenarios/example/06-ripple-bound.dart`
(see [`evaluation-runbook.md` §C8](./evaluation-runbook.md#c8--bounded-ripple-under-n-way-concurrent-edit-phase-d)).

Plot specification:

- **X axis** — observed ripple depth (integer bins: 1, 2, 3, 4, 5+).
- **Y axis** — count of runs that exhibited that depth.
- **Bar colouring**:
  - Depths 1-3: pass colour (bound = 3 satisfied).
  - Depths 4-5+: fail colour (finding worth documenting).
- **Annotation** — horizontal guide line at the 95% acceptance
  threshold: ≥ 48 of 50 runs must have depth ≤ 3.

Source data table:

| Observed depth | Count of runs | Cumulative count |
|----------------|---------------|-------------------|
| 1              |               |                   |
| 2              |               |                   |
| 3              |               |                   |
| 4              |               |                   |
| 5+             |               |                   |
| **Total**      | **50**        | **50**            |

Summary cell for the headline evaluation figure:

| Total runs | Runs with depth ≤ 3 | Runs with depth ≥ 4 | Acceptance (≥ 48 / 50) |
|------------|---------------------|---------------------|------------------------|
| 50         |                     |                     |                        |

Filled by:

```bash
PASSES=$(grep -c 'RippleDepthBound.*pass' \
          events/report-ripple-bound-*.md)
echo "Passes: $PASSES / 50"
```

Any run with depth ≥ 4 is retained with the full event timeline so the
evaluation can attribute the
pathological case to a specific scheduler interleaving.
