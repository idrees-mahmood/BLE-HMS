/// Worked-example scenario — concurrent-edit worked example.
///
/// This is the complete worked example for the scenario-authoring API and is
/// intended to be the *single file* a reviewer can
/// read to understand the complete scenario-authoring API. Every action
/// and every assertion shipped through Phase 6 is exercised at least
/// once; the comments below explain *why* each one is here.
///
/// Three sim roles ((1, 2) on site A, 3 on site B) and one phone role
/// (4 on site C) are declared. The scenario:
///
///   * seeds a single shared patient (P-shared) on role 1 at T+0;
///   * at T+5s, three roles concurrently edit / add patients,
///     simultaneously creating a vital and a record on role 4;
///   * at T+8s, role 2 injects a 30 % message drop scoped to BLE-A→B
///     for 20s, while role 3 partitions itself off from {1,2} and role
///     1 nudges its lamport-clock notion of time forward by 1s;
///   * at T+30s, the partition heals and every role waits for the
///     cluster's per-table digests to converge;
///   * after the scenario ends, 18 assertions evaluate against the
///     event database (the assertions themselves are not run by this
///     example — see the test for verification semantics).
///
/// Running this example "for real" (i.e. evaluating the assertions
/// against a populated SQLite) requires Phase 5's home-PC orchestrator;
/// here the file is a `Scenario` value that the in-process
/// `ScenarioRunner` can iterate over with mock runtimes.
library;

import 'package:harness_scenarios/scenarios.dart';
// Fault and time-control action classes are instantiated directly
// below — the `RoleHandle` ergonomic surface doesn't yet sugar them
// (a future Phase 6 follow-up may add `s.role(N).injectDrop(...)` and
// friends, at which point the worked example will switch to those).
// Both action classes are re-exported by the public barrel above.

/// The example scenario — exposed as a getter so tests can reuse it.
Scenario concurrentEditAndAdd() => scenario('concurrent-edit-and-add', (s) {
      // -------------------------------------------------------------------
      // Topology declaration.
      //
      // Roles 1+2 are sims on site A (sharing one ESP32 chain), role 3
      // is a sim on site B, role 4 is a real phone on site C. This mix of
      // simulated and physical roles creates a heterogeneous "real" topology
      // that tends to surface more interesting bugs than an all-sim run.
      // -------------------------------------------------------------------
      s.role(1, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A1');
      s.role(2, site: 'A', kind: RoleKind.sim, deviceId: 'sim-A2');
      s.role(3, site: 'B', kind: RoleKind.sim, deviceId: 'sim-B1');
      s.role(4, site: 'C', kind: RoleKind.phone, deviceId: 'phone-C1');

      // -------------------------------------------------------------------
      // Seed step (T+0): every scenario needs a stable starting point.
      //
      // We create the shared patient that the concurrent-edit step
      // will fight over, plus a baseline vital and record on role 4 so
      // the vital_signs and medical_records tables are non-empty when
      // the assertions run. `seed(role: N).createXxx(...)` records a
      // T+0 step on the recorder automatically.
      // -------------------------------------------------------------------
      s
          .seed(role: 1)
          .createPatient(patientId: 'P-shared', firstName: 'Original');
      s.seed(role: 4).createVital(
            patientId: 'P-shared',
            vitalId: 'V-baseline',
            heartRate: 72,
            temperature: 36.8,
            systolicBp: 120,
            diastolicBp: 80,
          );
      s.seed(role: 4).createRecord(
            patientId: 'P-shared',
            recordType: 'admission',
            recordId: 'R-baseline',
            severity: 'low',
            status: 'open',
          );

      // -------------------------------------------------------------------
      // Concurrent edits (T+5s).
      //
      // Two roles edit the same patient row at the same wall-time —
      // the canonical conflict-resolver test. Role 3 simultaneously
      // creates a fresh patient (testing the "add" path), and role 4
      // edits its baseline vital + record (testing CRUD on the other
      // two row classes).
      // -------------------------------------------------------------------
      s.at(seconds: 5).parallel([
        s.role(1).editPatient('P-shared', firstName: 'A1Edit'),
        s.role(2).editPatient('P-shared', firstName: 'A2Edit'),
        s.role(3).createPatient(firstName: 'NewByThree'),
        s.role(4).editVital('V-baseline', heartRate: 110),
        s.role(4).editRecord('R-baseline', status: 'investigating'),
      ]);

      // -------------------------------------------------------------------
      // Fault injection + time-warp + partition (T+8s).
      //
      // Three things happen in parallel:
      //   * role 2 starts dropping 30 % of outbound `data_update`
      //     messages for 20s — exercises retry / digest paths;
      //   * role 1 injects 50–150ms of latency on the same scope
      //     (uniform random) — exercises ordering primitives;
      //   * role 3 partitions itself off from {1,2}, leaving {3} and
      //     {1,2,4} in separate groups — exercises the partition path.
      //
      // Role 1 also bumps its clock by 1s via AdvanceTime to test
      // that lamport ordering still holds across a virtual time skew.
      // -------------------------------------------------------------------
      s.at(seconds: 8).parallel([
        InjectDropAction(
          roleId: 2,
          rate: 0.30,
          scope: 'BLE-A-to-B',
          duration: const Duration(seconds: 20),
        ),
        InjectLatencyAction(
          roleId: 1,
          rangeMs: (50, 150),
          scope: 'BLE-A-to-B',
          duration: const Duration(seconds: 20),
        ),
        PartitionAction(
          roleId: 1,
          groupA: <int>[3],
          groupB: <int>[1, 2, 4],
        ),
        AdvanceTimeAction(
          roleId: 1,
          delta: const Duration(seconds: 1),
        ),
      ]);

      // -------------------------------------------------------------------
      // Force a digest round on every role at T+15s. This pokes the
      // anti-entropy loop and seeds the `digest_compared` /
      // `digest_announced` events that the Phase 6 primitives query.
      // -------------------------------------------------------------------
      s.at(seconds: 15).parallel([
        s.role(1).forceDigest(),
        s.role(2).forceDigest(),
        s.role(3).forceDigest(),
        s.role(4).forceDigest(),
      ]);

      // -------------------------------------------------------------------
      // Heal partition + delete-then-recreate at T+30s.
      //
      // The delete is interesting because subsequent updates from
      // role 1 / role 4 must lose to the tombstone (TombstoneWins)
      // and never reappear (TombstoneFinality). The brief WaitForAction
      // is a deliberate pause so the heal propagates before the
      // explicit forceFlush.
      // -------------------------------------------------------------------
      s.at(seconds: 30).parallel([
        const HealPartitionAction(roleId: 1),
        s.role(2).deletePatient('P-shared'),
        s.role(3).deleteVital('V-baseline'),
        s.role(4).deleteRecord('R-baseline'),
        const WaitForAction(roleId: 1, duration: Duration(milliseconds: 500)),
      ]);

      // -------------------------------------------------------------------
      // Final convergence wait at T+40s, then a flush on every role.
      //
      // `forceFlush` is dispatched per-role; `waitForConvergence` is
      // cluster-wide but bound to role 1 for dispatch.
      // -------------------------------------------------------------------
      s.at(seconds: 40).parallel([
        s.role(1).forceFlush(),
        s.role(2).forceFlush(),
        s.role(3).forceFlush(),
        s.role(4).forceFlush(),
        s.role(1).waitForConvergence(const Duration(seconds: 30)),
      ]);

      // -------------------------------------------------------------------
      // Assertions (post-test). All 18 primitives are registered:
      //   * 9 from Phase 4 (`primitives.dart`)
      //   * 9 from Phase 6 (`extended_primitives.dart`)
      //
      // The `s.xxx()` sugar is used where it exists; for the Phase 6
      // primitives the constructors are called directly — a follow-up
      // commit can add ergonomic builders to `ScenarioBuilder`.
      // -------------------------------------------------------------------
      // Phase 4 — starter set.
      s.expect(s.convergesWithin(const Duration(seconds: 60)));
      s.expect(s.allRolesAgree(table: 'patient'));
      s.expect(s.rowConverges('P-shared'));
      s.expect(s.noDataLoss());
      s.expect(s.endToEndLatencyP99(under: const Duration(seconds: 5)));
      s.expect(s.noLamportRegressions());
      s.expect(s.messageCountBelow(10000));
      s.expect(s.tombstoneWins());
      s.expect(s.noStuckFullResend(within: const Duration(minutes: 5)));

      // Phase 6 — extended primitives (instantiated directly).
      s.expect(MeshFanOutEfficiency(min: 1.5));
      s.expect(AntiEntropyRoundCount(below: 25));
      s.expect(BandwidthBudget(below: 1024 * 1024)); // 1 MiB.
      s.expect(PerTableConvergence('patient'));
      s.expect(ConflictResolutionDeterminism());
      s.expect(TombstoneFinality());
      s.expect(DigestRoundCooldownObserved(const Duration(seconds: 1)));
      s.expect(DataUpdateOrderingPerSender());
      s.expect(NoBufferOverflow());
    });

/// Convenience entry point so the file can be run via `dart run`. It
/// builds the scenario, prints a one-line summary, and exits — the
/// real-test invocation lives in the integration test alongside this
/// file.
void main(List<String> args) {
  runScenarioCli(concurrentEditAndAdd(), args);
}
