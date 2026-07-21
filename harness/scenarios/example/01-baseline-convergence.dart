/// Phase 7 example scenario 01 — baseline convergence.
///
/// Two sites (A, B), no faults, no partitions. The scenario seeds a
/// patient on role 1, has role 1 edit it five seconds in, and role 2
/// add a new patient five seconds after that. Within thirty seconds
/// from the last write every role's per-table digests must agree and
/// no Lamport regressions may have occurred.
///
/// This is the simplest "everything works" smoke test. The evaluation
/// uses this scenario as the field-validity baseline: if it doesn't
/// pass on real hardware, none of the harder scenarios will. Time
/// budget on the bench is ~1 hour for setup + run + report capture.
///
/// Like the Phase 6 worked example, the scenario builds with the
/// public DSL only. The unit test that lives next door drives it
/// through `ScenarioRunner` with mock runtimes — the test verifies
/// the static shape and the action-dispatch order, not the assertion
/// outcomes (which need a populated SQLite that only Phase 5's
/// orchestrator produces).
library;

import 'package:harness_scenarios/scenarios.dart';

/// The Phase 7 example scenario 01 — exposed as a getter so tests can
/// reuse it without re-running the top-level builder.
Scenario baselineConvergence() => scenario('baseline-convergence', (s) {
      // Topology: one sim role per site. The simplest possible
      // multi-site shape that still exercises BLE-mediated convergence
      // between sites.
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2, site: 'B', kind: RoleKind.sim, deviceId: 'sim-B1');

      // Seed (T+0) — a single patient on role 1. Gives every later step
      // something to converge on.
      s.seed(role: 1).createPatient(patientId: 'P1', firstName: 'Alpha');

      // T+5s — role 1 edits the seeded patient. With only one writer at
      // this point, this is a clean propagation test, not a conflict
      // test.
      s.at(seconds: 5).parallel([
        s.role(1).editPatient('P1', firstName: 'AlphaEdit'),
      ]);

      // T+10s — role 2 adds a fresh patient. The "add" path complements
      // the edit-only T+5s step and tests that creates from a
      // non-seeding role propagate as cleanly as edits.
      s.at(seconds: 10).parallel([
        s.role(2).createPatient(firstName: 'Beta'),
      ]);

      // Assertions: convergence is evaluation-critical; the remaining
      // assertions are guard rails.
      s.expect(s.convergesWithin(const Duration(seconds: 30)));
      s.expect(s.allRolesAgree(table: 'patient'));
      s.expect(s.endToEndLatencyP99(under: const Duration(seconds: 5)));
      s.expect(s.noLamportRegressions());
    });

/// Convenience entry point so the file can be run via `dart run`. It
/// builds the scenario, prints a one-line summary, and exits — the
/// real-test invocation lives in the integration test alongside this
/// file.
void main(List<String> args) {
  runScenarioCli(baselineConvergence(), args);
}
