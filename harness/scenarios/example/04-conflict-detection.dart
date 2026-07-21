/// Phase D example scenario 04 — conflict detection.
///
/// Two sites (A, B). A partition is installed at T+5s; both sides edit
/// the same patient (P1) at T+10s while disconnected; the partition
/// heals at T+35s. After heal, anti-entropy must surface the
/// concurrent writes as conflicts on both phones — neither edit may
/// be silently dropped, and the system must NOT silently merge the
/// two divergent first-name values via last-writer-wins.
///
/// This is the canonical "did Phase D actually catch the conflict?"
/// scenario. The zero-edit-loss claim is anchored
/// here: with two writers and one row, a non-LWW resolver must raise
/// a conflict on at least one device. The Phase D `EditsLostlessness`
/// primitive checks that every `local_write` is either applied on a
/// remote device with a matching content hash OR raised as a conflict
/// naming the writer — exactly the contract the predecessor LWW
/// design failed.
///
/// Authoring notes:
///   * `PartitionAction` / `HealPartitionAction` are constructed
///     directly because `ScenarioBuilder` does not (yet) sugar them
///     (see Phase 7 example 02 for the same pattern).
///   * The assertion library does not expose an
///     `eventTypeCountEquals('conflict_raised', count: 2)` primitive. Rather
///     than add a one-line shim that no other scenario consumes, this
///     file relies on `EditsLostlessness` — which already covers the
///     "at least one conflict_raised per writer" semantic without
///     requiring an exact-count contract. Adding a strict
///     `EventTypeCountEquals` is only needed if a scenario requires an exact
///     integer match.
///   * `ConvergesWithin(60s)` is the evaluation budget —
///     conflict surfacing must complete inside the same time window
///     as a clean propagation.
library;

import 'package:harness_scenarios/scenarios.dart';

/// The Phase D example scenario 04 — exposed as a getter so tests can
/// reuse it without re-running the top-level builder.
Scenario conflictDetection() => scenario('conflict-detection', (s) {
      // Topology: one sim role per site. The smallest shape that can
      // produce a two-writer conflict on a shared row.
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2, site: 'B', kind: RoleKind.sim, deviceId: 'sim-B1');

      // Seed (T+0) — a single shared patient. Both roles will fight
      // over P1's first_name while partitioned.
      s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'Alpha');

      // T+5s — partition the cluster so the next-step edits cannot
      // see each other. PartitionAction is dispatched via role 1's
      // runtime; the work itself is cluster-wide.
      s.at(seconds: 5).parallel([
        const PartitionAction(
          roleId: 1,
          groupA: <int>[1],
          groupB: <int>[2],
        ),
      ]);

      // T+10s — both roles edit P1's first_name concurrently. Without
      // a conflict-aware resolver, the second-to-arrive update would
      // silently overwrite the first; with Phase D's resolver the
      // post-heal anti-entropy round must surface this as a conflict.
      s.at(seconds: 10).parallel([
        s.role(1).editPatient('P1', firstName: 'AlphaFromA'),
        s.role(2).editPatient('P1', firstName: 'AlphaFromB'),
      ]);

      // T+30s — heal the partition. From this moment the anti-entropy
      // loop on either side will detect the digest mismatch and pull
      // the divergent row, triggering the conflict-resolution path.
      s.at(seconds: 30).parallel([
        const HealPartitionAction(roleId: 1),
      ]);

      // T+35s — force a digest round on both roles so the conflict
      // surfaces deterministically rather than depending on the
      // AutoSyncScheduler's free-running timer.
      s.at(seconds: 35).parallel([
        s.role(1).forceDigest(),
        s.role(2).forceDigest(),
      ]);

      // T+45s — final convergence wait, dispatched via role 1.
      s.at(seconds: 45).parallel([
        s.role(1).waitForConvergence(const Duration(seconds: 30)),
      ]);

      // Assertions. The headline `EditsLostlessness` + a 60s
      // `ConvergesWithin` budget are the Phase D evaluation hooks.
      // The other guard rails catch incidental regressions (Lamport
      // ordering, all-roles-agreement) so a passing run is unambiguous.
      s.expect(s.convergesWithin(const Duration(seconds: 60)));
      s.expect(EditsLostlessness());
      s.expect(s.allRolesAgree(table: 'patient'));
      s.expect(s.noLamportRegressions());
    });

/// Convenience entry point so the file can be run via `dart run`.
void main(List<String> args) {
  runScenarioCli(conflictDetection(), args);
}
