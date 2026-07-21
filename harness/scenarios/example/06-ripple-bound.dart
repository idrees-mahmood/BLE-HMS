/// Phase D example scenario 06 — ripple depth bound.
///
/// Three sites (A, B, C), all editing the same patient (P1)
/// concurrently during a partition, then healing and re-editing in
/// waves so that ripples can compound. The evaluation
/// claim is that conflict-resolution ripples never stack arbitrarily
/// deep — `RippleDepthBound` enforces an inclusive ceiling on the
/// running per-row depth counter (incremented on `conflict_raised`,
/// decremented on `conflict_resolved_local`, floored at zero).
///
/// Authoring notes:
///   * A `resolveConflict(patientId:, mergedFields:)` action does not exist on
///     `RoleHandle` in the current scenario DSL. Adding it would require
///     coordinated changes across `RoleHandle`, `crud_actions.dart`,
///     `RoleRuntime`, and every emitting / recording runtime in the
///     test suite — a non-trivial Phase E follow-up. For the
///     evaluation run this scenario therefore relies on:
///       (a) The scenario runtime auto-resolving local conflicts as
///           part of its normal anti-entropy / digest cycle, OR
///       (b) Human resolution inside the hardware-test harness UI
///           between the scripted edits.
///     The scripted edits below stage the three-way write + heal +
///     re-edit pattern; the wait-for-convergence at the end gives
///     either resolution mechanism time to run. The
///     `RippleDepthBound(bound: 3)` assertion is the testable
///     post-condition either way: if some other mechanism produced
///     unbounded ripples the assertion will catch it.
///
///     A TODO is recorded inline below where the explicit
///     `resolveConflict` step would slot in once the action exists.
///   * `PartitionAction` over all three roles (1 isolated, {2, 3}
///     together) is the closest available primitive to `partitionAll()`; a
///     true three-way partition needs
///     either chained partitions or a richer topology API and is
///     left to the runtime to simulate.
library;

import 'package:harness_scenarios/scenarios.dart';

/// The Phase D example scenario 06 — exposed as a getter so tests
/// can reuse it.
Scenario rippleBound() => scenario('ripple-bound', (s) {
      // Topology: one sim role per site. Three writers on one row is
      // the minimal "many-way conflict" shape.
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2, site: 'B', kind: RoleKind.sim, deviceId: 'sim-B1');
      s.role(3, site: 'C', kind: RoleKind.sim, deviceId: 'sim-C1');

      // Seed (T+0) — a single shared patient. All three roles will
      // fight over P1's first_name in waves.
      s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'Alpha');

      // T+5s — partition. The closest available primitive is a
      // two-group split; isolating role 1 from {2, 3} is enough to
      // generate the divergent-write fan-out at T+10s.
      s.at(seconds: 5).parallel([
        const PartitionAction(
          roleId: 1,
          groupA: <int>[1],
          groupB: <int>[2, 3],
        ),
      ]);

      // T+10s — three concurrent edits to the same field. With the
      // partition above this guarantees three distinct content
      // hashes on the same `(table, row_id)`.
      s.at(seconds: 10).parallel([
        s.role(1).editPatient('P1', firstName: 'A'),
        s.role(2).editPatient('P1', firstName: 'B'),
        s.role(3).editPatient('P1', firstName: 'C'),
      ]);

      // T+30s — heal partition. Anti-entropy must now reconcile the
      // three-way divergence; with Phase D's conflict-aware resolver
      // this surfaces as `conflict_raised` events on each peer.
      s.at(seconds: 30).parallel([
        const HealPartitionAction(roleId: 1),
      ]);

      // T+35s — first digest round across all roles. Triggers
      // surfacing of the three-way conflict.
      s.at(seconds: 35).parallel([
        s.role(1).forceDigest(),
        s.role(2).forceDigest(),
        s.role(3).forceDigest(),
      ]);

      // TODO(Phase E): once `RoleHandle.resolveConflict` exists,
      // schedule an explicit local resolution here (e.g.
      //   s.role(1).resolveConflict('P1',
      //       mergedFields: {'first_name': 'Merged-1'})
      // ) so the `conflict_resolved_local` event drops the running
      // depth deterministically. For now the runtime's auto-resolve
      // (or the hardware-test UI's manual resolve) does the work.

      // T+45s — second wave: role 3 makes a late edit that races
      // any in-flight resolution from the first wave. This is the
      // ripple generator — two open conflicts on the same row at
      // the same time is exactly what `RippleDepthBound` is meant
      // to bound.
      s.at(seconds: 45).parallel([
        s.role(3).editPatient('P1', firstName: 'C2'),
      ]);

      // T+50s — second digest round. Forces the second wave's
      // conflict to surface.
      s.at(seconds: 50).parallel([
        s.role(1).forceDigest(),
        s.role(2).forceDigest(),
        s.role(3).forceDigest(),
      ]);

      // TODO(Phase E): second explicit resolveConflict() here.

      // T+90s — final convergence wait, dispatched via role 1.
      // Generous timeout gives any auto-resolve or manual-resolve
      // path time to drain the conflict queue.
      s.at(seconds: 90).parallel([
        s.role(1).waitForConvergence(const Duration(seconds: 60)),
      ]);

      // Assertions. The Phase D headline is `RippleDepthBound`; we
      // also keep `EditsLostlessness` (no concurrent edit silently
      // disappeared) and the standard guard rails.
      s.expect(s.convergesWithin(const Duration(seconds: 120)));
      s.expect(RippleDepthBound(bound: 3));
      s.expect(EditsLostlessness());
      s.expect(s.allRolesAgree(table: 'patient'));
      s.expect(s.noLamportRegressions());
    });

/// Convenience entry point for `dart run`.
void main(List<String> args) {
  runScenarioCli(rippleBound(), args);
}
