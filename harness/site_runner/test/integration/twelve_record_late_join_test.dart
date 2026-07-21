// Integration smoke for the 12-record late-join scenario, exercising
// real SyncEngine convergence through two `SimRoleRuntime` instances.
//
// What this test does — and what it deliberately doesn't:
//   * It DOES drive 12 `createPatient` calls on role 1's `SimRoleRuntime`,
//     then bring role 2 online and run an anti-entropy round; finally it
//     asserts role 2's `listPatients()` returns 12 rows.
//   * It DOES NOT go through the WebSocket dispatch layer; focused
//     integration tests cover that layer. This file pins the
//     `SimRoleRuntime → VirtualPhone → SyncEngine` convergence path that
//     the WS layer ultimately drives.
//   * It DOES NOT use real BLE. The transport is `TestMesh`'s in-process
//     `MessageBus`, which mirrors the wire shape of `BleMessage`s but
//     never touches `flutter_reactive_ble` (which can't be loaded in the
//     test sandbox).
//
// Late-join modelling: instead of literally sleeping 30 seconds, we
// elide wall-clock time and simulate role 2's late join by NOT
// constructing its `SimRoleRuntime` until after every role-1 write has
// completed. That mirrors what the production runtime sees — a role
// whose SimPhoneNode is spawned later and which therefore only joins
// the anti-entropy mesh once it tethers — without paying the 30s
// real-time tax.
//
// Tag: `@Tags(['integration'])` so the default suite (`flutter test`
// without arguments) doesn't pick this up. Run explicitly with
// `flutter test test/integration/twelve_record_late_join_test.dart`.

@Tags(['integration'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/scenario/sim_role_runtime.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/testing/test_mesh.dart';

void main() {
  group('12-record late-join convergence', () {
    late TestMesh mesh;

    setUp(() async {
      // Direct phone-to-phone delivery — the relay's flooding /
      // store-and-forward dynamics aren't what's under test. Two
      // VirtualPhones, fully wired (DB, clock, repos, conflict queue,
      // SyncEngine), with one call.
      mesh = TestMesh(virtualPhoneCount: 2, useRelay: false);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test('role 2 joins late, anti-entropy drains 12 backlogged rows',
        () async {
      final phoneA = mesh.phone(0);
      final phoneB = mesh.phone(1);

      // Role 1 is online from the start. The `Tethered` provider keeps
      // forceFlush / forceDigest from no-op-ing if the runtime is asked
      // for them later — even though this test drives anti-entropy
      // directly via `announceDigest` to keep the wire path explicit.
      final role1 = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: phoneA.deviceId,
        virtualPhone: phoneA,
        tetherStatusProvider: () => Tethered(
          deviceId: phoneB.deviceId,
          deviceName: phoneB.deviceName,
          rssi: -55,
          lastSyncAt: null,
        ),
      );

      // Drive role 1's 12 creates while role 2 is "offline" — its
      // SimRoleRuntime hasn't been constructed yet. Phone B's transport
      // listener IS live (TestMesh wires it during setup), but the
      // anti-entropy round only runs when something calls
      // `announceDigest`, which we delay until after role 2 is "joined".
      for (var i = 0; i < 12; i++) {
        await role1.createPatient(
          patientId: 'P${i + 1}',
          firstName: 'Patient${i + 1}',
          lastName: 'LateJoin',
        );
      }
      expect((await role1.listPatients()).length, 12,
          reason: 'role 1 must hold all 12 rows locally before role 2 joins');

      // ── Role 2 late-join (simulated T+30s) ────────────────────────────
      //
      // In production the SimPhoneNode for role 2 is spawned at the
      // joinAt offset; here we simply construct its SimRoleRuntime now.
      // Role 2's VirtualPhone has been part of the mesh the whole time
      // (via `TestMesh.setup`), but no sync round has been driven, so
      // its DB is still empty.
      final role2 = SimRoleRuntime.forParts(
        roleId: 2,
        deviceId: phoneB.deviceId,
        virtualPhone: phoneB,
        tetherStatusProvider: () => Tethered(
          deviceId: phoneA.deviceId,
          deviceName: phoneA.deviceName,
          rssi: -55,
          lastSyncAt: null,
        ),
      );
      expect((await role2.listPatients()).length, 0,
          reason: 'role 2 must be empty at the moment it joins');

      // ── Anti-entropy: role 1 announces; role 2 walks the Merkle tree,
      // requests the divergent rows, applies the data_updates. Drain
      // until both sides are quiescent.
      await phoneA.syncEngine.announceDigest(phoneB.deviceId);
      await _drainUntilQuiet(mesh);

      // ── Headline assertion: role 2's listPatients() returns 12 rows.
      // This is the RowCountParity check the scenario expresses; the
      // test pins it against the same query surface (`listPatients`) the
      // scenario engine uses at evaluation time.
      final role2Rows = await role2.listPatients();
      expect(role2Rows.length, 12,
          reason: 'role 2 must have converged on all 12 backlogged rows');

      // Cross-check the ids actually match — guards against the case
      // where role 2 ended up with 12 rows of some other origin.
      final role2Ids = role2Rows
          .map((r) => r['patient_id'] as String)
          .toSet();
      final expectedIds = {for (var i = 0; i < 12; i++) 'P${i + 1}'};
      expect(role2Ids, equals(expectedIds),
          reason: 'every P<N> id created on role 1 must surface on role 2');

      // And digests must agree post-round — the strict Merkle equivalent
      // of "the two roles are converged on the patient table".
      final digA = await phoneA.syncEngine.computeLocalDigests();
      final digB = await phoneB.syncEngine.computeLocalDigests();
      expect(digA, equals(digB),
          reason: 'post-round digests must match across all syncable tables');
    });
  });
}

/// Pump the in-process bus until every phone has zero in-flight
/// handlers. Mirrors `_drainUntilQuiet` in
/// `mobile-app/test/mesh/scenarios/merkle_convergence_test.dart`. 32
/// passes is far above what's empirically needed (4-6) for a single
/// anti-entropy round on a 12-row table, but the loose bound documents
/// the cap.
Future<void> _drainUntilQuiet(TestMesh mesh) async {
  for (var i = 0; i < 32; i++) {
    for (final p in mesh.phones) {
      await p.drainPendingUpdates();
    }
    final anyPending = mesh.phones.any((p) => p.pendingUpdatesCount > 0);
    if (!anyPending) return;
  }
}
