/// Phase D example scenario 05 — Merkle anti-entropy efficiency.
///
/// Two sites (A, B). Each role pre-seeds a large set of patients
/// (200 by default) representing the cluster's pre-existing patient
/// universe. Role 1 then edits a small number of specific rows (5 by
/// default), so the divergent set between A and B is tiny compared
/// to the overall universe.
///
/// The evaluation accounts for live manifest-path bytes against the
/// assertion's applied-row estimate. `MerkleBandwidthRatio` is the
/// primitive that operationalises this: it sums byte_size across
/// current manifest-control and divergent-row `data_update_sent` events (plus
/// legacy walk events when reading an archived run), then compares
/// against `distinct data_update_applied rows * perRowEstimateBytes`.
/// Because baseline rows are seeded locally, this count is approximately K,
/// not N. The default ratio bound is 0.5.
///
/// Authoring notes:
///   * `bulkCreatePatients` and `triggerAntiEntropy` actions do not exist in
///     the current `RoleHandle` surface. Rather than introduce two
///     single-use actions to the public DSL, this scenario uses a
///     loop of `createPatient` calls inside `seed(role:)` (the
///     recorder will fold them into per-row T+0 steps) and a pair of
///     `forceDigest` calls in place of `triggerAntiEntropy` — they
///     are the existing public sugar for "kick the anti-entropy
///     loop on this role". Adding richer bulk-seeding sugar is deferred
///     until another scenario needs it.
///   * The default `count` of 200 is large enough to compare manifest-path
///     bandwidth against the implemented applied-row estimate while keeping
///     the scenario
///     runtime under two minutes. The `count` parameter is exposed
///     so the evaluation runbook can sweep K ∈ {1, 5, 50, 500}
///     with a single one-line edit per K.
///   * The Merkle ratio bound here is 0.5; the alternative 0.25 bound
///     is too aggressive for the smaller 200-row universe.
///     Hardware-run runbook authors can tighten this if
///     their measured ratios are consistently lower.
library;

import 'package:harness_scenarios/scenarios.dart';

/// The Phase D example scenario 05 — exposed as a getter so tests can
/// reuse it.
///
/// [count] is the size of the pre-seeded patient universe on each
/// role; [divergent] is the number of rows role 1 will edit
/// post-seed. The defaults (200 / 5) keep the run under ~2 minutes
/// of wall time on the bench while exercising the manifest path
/// meaningfully.
Scenario merkleEfficiency({int count = 200, int divergent = 5}) =>
    scenario('merkle-efficiency-n$count-k$divergent', (s) {
      // Topology: one sim role per site. Reconciliation is pairwise;
      // a two-role topology is the minimal case.
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2, site: 'B', kind: RoleKind.sim, deviceId: 'sim-B1');

      // Seed (T+0) — identical patient sets on both roles. The
      // shared prefix means that after the first digest exchange the
      // roots will agree on all `count` rows until role 1 mutates the
      // `divergent` rows at T+5s.
      //
      // Using a loop of `createPatient` here rather than a synthetic
      // `bulkCreatePatients` action keeps the public action surface
      // small. Each call records a fresh T+0 ScenarioStep.
      for (var i = 0; i < count; i++) {
        final id = 'P${i.toString().padLeft(4, '0')}';
        s.seed(role: 1).createPatient(patientId: id, firstName: 'Base$i');
        s.seed(role: 2).createPatient(patientId: id, firstName: 'Base$i');
      }

      // T+5s — role 1 edits `divergent` specific rows. This is the
      // only data divergence in the scenario; everything else is
      // identical on both sides.
      final edits = <RoleAction>[
        for (var i = 0; i < divergent; i++)
          s.role(1).editPatient('P${i.toString().padLeft(4, '0')}',
              firstName: 'Edited$i'),
      ];
      s.at(seconds: 5).parallel(edits);

      // T+10s — force a digest round on both roles to kick the
      // anti-entropy loop deterministically. Stands in for the
      // sketched `triggerAntiEntropy` action.
      s.at(seconds: 10).parallel([
        s.role(1).forceDigest(),
        s.role(2).forceDigest(),
      ]);

      // T+30s — final convergence wait, dispatched via role 1.
      s.at(seconds: 30).parallel([
        s.role(1).waitForConvergence(const Duration(seconds: 60)),
      ]);

      // Assertions. The Phase D headline primitive is
      // `MerkleBandwidthRatio`; the rest are the standard safety net.
      s.expect(s.convergesWithin(const Duration(seconds: 60)));
      s.expect(MerkleBandwidthRatio(ratio: 0.5));
      s.expect(s.allRolesAgree(table: 'patient'));
      s.expect(s.noLamportRegressions());
    });

/// Convenience entry point for `dart run`.
void main(List<String> args) {
  runScenarioCli(merkleEfficiency(), args);
}
