/// Phase 7 example scenario 02 — partition-heal.
///
/// Two sites (A, B). At T+5s a partition splits the cluster into
/// `{1}` and `{2}`. Both sides keep writing for sixty seconds, then
/// the partition heals at T+65s. The convergence assertion is given
/// thirty seconds *from the heal moment* — i.e. ConvergesWithin must
/// observe convergence by T+95s (the assertion is wall-time-relative
/// to the last `local_write`, not relative to T+0, so a 35s budget is
/// sufficient cover for the post-heal anti-entropy round). The
/// scenario is the smallest exercise of the anti-entropy recovery
/// path — without partition-then-heal there is no way to surface a
/// real digest divergence.
///
/// `PartitionAction` and `HealPartitionAction` are constructed
/// directly here rather than via `ScenarioBuilder` sugar: the builder
/// does not yet expose `s.partition([1], [2])` / `s.healPartition()`
/// helpers (the worked Phase 6 example does the same). This keeps the
/// scenario authoring surface uniform with the cross-role action
/// dispatch pattern (each PartitionAction names a `roleId` that the
/// runner uses to pick a runtime — the work itself is cluster-wide).
///
/// The unit test next door drives the scenario through ScenarioRunner
/// with mock runtimes; assertion outcomes need a populated SQLite from
/// Phase 5 and are therefore not evaluated here.
library;

import 'package:harness_scenarios/scenarios.dart';

/// The Phase 7 example scenario 02 — exposed as a getter so tests can
/// reuse it.
Scenario partitionHeal() => scenario('partition-heal', (s) {
      // Topology: one sim role per site. Same minimal shape as
      // scenario 01.
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2, site: 'B', kind: RoleKind.sim, deviceId: 'sim-B1');

      // Seed (T+0) — shared patient that both sides will edit during
      // the partition.
      s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'Alpha');

      // T+5s — partition the cluster. PartitionAction is dispatched
      // via role 1's runtime (any role would do; the partition is a
      // cluster-wide effect on the shared cross-role inspector).
      s.at(seconds: 5).parallel([
        const PartitionAction(
          roleId: 1,
          groupA: <int>[1],
          groupB: <int>[2],
        ),
      ]);

      // T+10s — both sides keep writing. Each side's edit is invisible
      // to the other while the partition holds; on heal, anti-entropy
      // must reconcile both updates without data loss.
      s.at(seconds: 10).parallel([
        s.role(1).editPatient('P1', firstName: 'AlphaSideA'),
        s.role(2).createPatient(firstName: 'Beta'),
      ]);

      // T+65s — heal. This is the critical moment. ConvergesWithin
      // measures from the last `local_write`, so it has a budget that
      // begins ticking from T+10s; allowing 30 + 60 + 5 = 95s gives
      // the anti-entropy round 25 - 30 seconds to fire and apply the
      // pending updates.
      s.at(seconds: 65).parallel([
        const HealPartitionAction(roleId: 1),
      ]);

      // T+70s — force a digest round on every role so the
      // anti-entropy events fire deterministically rather than
      // depending on the AutoSyncScheduler timer. Helps the assertion
      // primitives (DigestRoundCooldownObserved, AntiEntropyRoundCount)
      // see something predictable.
      s.at(seconds: 70).parallel([
        s.role(1).forceDigest(),
        s.role(2).forceDigest(),
      ]);

      // T+95s — final convergence wait. This sits inside the assertion
      // budget so a passing run lands here cleanly.
      s.at(seconds: 95).parallel([
        s.role(1).waitForConvergence(const Duration(seconds: 30)),
      ]);

      // Assertions: same headline four-pack as scenario 01, plus
      // NoDataLoss (the partition-then-heal scenario is the canonical
      // surface for that primitive). Convergence is given a 95s budget
      // because it begins ticking from the last write at T+10s — the
      // 60s partition window plus 25s of post-heal anti-entropy room.
      s.expect(s.convergesWithin(const Duration(seconds: 95)));
      s.expect(s.allRolesAgree(table: 'patient'));
      s.expect(s.endToEndLatencyP99(under: const Duration(seconds: 90)));
      s.expect(s.noLamportRegressions());
      s.expect(s.noDataLoss());
    });

/// Convenience entry point for `dart run`.
void main(List<String> args) {
  runScenarioCli(partitionHeal(), args);
}
