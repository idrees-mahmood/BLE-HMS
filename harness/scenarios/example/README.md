# Phase 7 example scenarios

Three end-to-end scenarios used by the hardware verification
runs and by the public evaluation.

| File | Topology | Faults | Headline assertion | Time budget |
|------|----------|--------|--------------------|-------------|
| `01-baseline-convergence.dart` | 2 sites (A, B) | none | `ConvergesWithin(30s)` | ~1 hour bench |
| `02-partition-heal.dart` | 2 sites (A, B) | partition T+5s..T+65s | `ConvergesWithin(95s)` + `NoDataLoss` | ~1 hour bench |
| `03-three-site-chain.dart` | 3 sites (A-B-C in chain) | none | `ConvergesWithin(60s)` + `MeshFanOutEfficiency(min: 0.8)` + `AntiEntropyRoundCount(below: 5)` | ~2 hours bench |

Each scenario also bundles `AllRolesAgree`, `EndToEndLatencyP99`,
and `NoLamportRegressions` — the headline four-pack.

## How to run (in-simulator)

The scenarios are pure Dart values. The unit tests in
`test/example/scenario_0[1-3]_*_test.dart` drive each scenario
through the in-process `ScenarioRunner` with a mock `RoleRuntime` to
verify that:

- the scenario builds without throwing;
- every role and step is recorded;
- every assertion is registered;
- the actions dispatch in the documented offset order.

To run them all:

```sh
cd harness/scenarios
dart test test/example
```

The unit tests deliberately do **not** evaluate the assertions —
without a populated SQLite event stream the pass/fail outcome is
meaningless. Real assertion evaluation needs Phase 5's home-PC
orchestrator.

## How to run (real hardware)

See [`harness/runs/README.md`](../../runs/README.md) for the
field-deployment runbook (flash, configure, prepare, begin, end,
report) and
[`docs/evaluation-runbook.md`](../../../docs/evaluation-runbook.md)
for the exact reproducibility procedure.

## Authoring conventions

- Sim-only roles for portability — phone/esp32 roles are valid but
  require a hardware execution environment.
- `PartitionAction` / `HealPartitionAction` are constructed directly
  rather than via builder sugar; the cross-role action pattern names
  a `roleId` for runtime dispatch even though the work itself is
  cluster-wide.
- Phase 6 extended primitives (`MeshFanOutEfficiency`, etc.) are
  constructed directly for the same reason.
- Convergence budgets are sized from the **last `local_write`**, not
  from T+0 — which matters in scenario 02 where the partition lasts
  60s.
