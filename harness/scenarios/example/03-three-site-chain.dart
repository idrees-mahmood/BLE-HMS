/// Phase 7 example scenario 03 — three-site chain.
///
/// Three sites (A, B, C) arranged in a physical chain — A within BLE
/// range of B, B within BLE range of C, A NOT within range of C. The
/// the multi-hop forwarding claim rests on this scenario:
/// updates from A must reach C (and vice versa) only via B's relay,
/// proving the mesh's transitive closure.
///
/// The scenario seeds a patient on role 1, has each role write to a
/// different field/row at T+5s, T+10s, T+15s respectively, then
/// forces a digest round on every role at T+25s. The end-of-test
/// `waitForConvergence` at T+45s gives the chain ample time to
/// reconcile.
///
/// Two extended-primitive assertions are wired in alongside the
/// headline four-pack:
///
///   * `MeshFanOutEfficiency(min: 0.8)` — each unique frame should
///     fan out to ~1 receiver on average (chain topology, no
///     branching). 0.8 is generous for noise tolerance.
///   * `AntiEntropyRoundCount(below: 5)` — at most 4 digest rounds
///     per peer pair. Higher counts indicate digest oscillation,
///     which the evaluation treats as a regression risk.
///
/// Both Phase 6 primitives are constructed directly because
/// `ScenarioBuilder` does not yet sugar them (the worked-example
/// Phase 6 scenario does the same — see comments in
/// `scenario_concurrent_edit_and_add.dart`).
library;

import 'package:harness_scenarios/scenarios.dart';

/// The Phase 7 example scenario 03 — exposed as a getter so tests can
/// reuse it.
Scenario threeSiteChain() => scenario('three-site-chain', (s) {
      // Topology: one sim role per site, sites A-B-C arranged so only
      // adjacent sites are in BLE range. Multi-hop is the whole point.
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2, site: 'B', kind: RoleKind.sim, deviceId: 'sim-B1');
      s.role(3, site: 'C', kind: RoleKind.sim, deviceId: 'sim-C1');

      // Seed (T+0) — a single patient on role 1. Updates from this
      // role must reach role 3 only via role 2's relay.
      s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'Alpha');

      // T+5s — role 1 (chain head) edits the seeded patient.
      s.at(seconds: 5).parallel([
        s.role(1).editPatient('P1', firstName: 'AlphaEdit'),
      ]);

      // T+10s — role 2 (chain middle) creates a fresh patient. This
      // tests that role 2's local writes propagate to both ends of
      // the chain.
      s.at(seconds: 10).parallel([
        s.role(2).createPatient(firstName: 'Beta'),
      ]);

      // T+15s — role 3 (chain tail) creates a fresh patient. The
      // furthest-from-source case: this update has to traverse two
      // hops to reach role 1.
      s.at(seconds: 15).parallel([
        s.role(3).createPatient(firstName: 'Gamma'),
      ]);

      // T+25s — force a digest round on every role. Seeds the
      // anti-entropy events the AntiEntropyRoundCount primitive
      // relies on.
      s.at(seconds: 25).parallel([
        s.role(1).forceDigest(),
        s.role(2).forceDigest(),
        s.role(3).forceDigest(),
      ]);

      // T+45s — final convergence wait, dispatched via role 1.
      s.at(seconds: 45).parallel([
        s.role(1).waitForConvergence(const Duration(seconds: 30)),
      ]);

      // Phase 4 — headline four-pack.
      s.expect(s.convergesWithin(const Duration(seconds: 60)));
      s.expect(s.allRolesAgree(table: 'patient'));
      s.expect(s.endToEndLatencyP99(under: const Duration(seconds: 10)));
      s.expect(s.noLamportRegressions());

      // Phase 6 — multi-hop-relevant extended primitives. Constructed
      // directly because ScenarioBuilder does not yet sugar these.
      s.expect(MeshFanOutEfficiency(min: 0.8));
      s.expect(AntiEntropyRoundCount(below: 5));
    });

/// Convenience entry point for `dart run`.
void main(List<String> args) {
  runScenarioCli(threeSiteChain(), args);
}
