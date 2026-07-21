// Tests for `RoleLifecycle` — joinAt scheduling, spawn-success emission,
// spawn-failure emission, and abort cancellation.
//
// Design choice: `RoleLifecycle` takes `spawnPeer` returning a `RolePeer`.
// Tests inject a `_FakeRolePeer` that wraps a pre-built `SimRoleRuntime`
// so tests can sidestep the real BLE stack (`flutter_reactive_ble` fails
// in the sandbox) AND the heavy `SimRoleRuntime.forNode` path that reads
// `node.virtualPhone`. The fake peer's `runtime` getter returns the
// pre-built runtime; no BLE/VirtualPhone allocation is needed.
//
// Timing tests use `fake_async` to elapse virtual time; the lifecycle's
// `nowMs` is injected to read `FakeAsync.elapsed`, so Timer fires line
// up with the lifecycle's notion of "now".

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/dispatch/runtime_facade.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';
import 'package:harness_site_runner/src/scenario/role_lifecycle.dart';
import 'package:harness_site_runner/src/scenario/role_peer.dart';
import 'package:harness_site_runner/src/scenario/sim_role_runtime.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

class _NullTransport implements SyncTransport {
  final _events = StreamController<TransportEvent>.broadcast();
  @override
  Stream<TransportEvent> get events => _events.stream;
  @override
  Future<void> sendMessage(String peerDeviceId, BleMessage message) async {}
  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerDeviceId) async =>
      const PeerDeviceInfo(
        deviceId: '',
        deviceName: '',
        deviceType: 'esp32_relay',
        lamportClock: 0,
      );
  @override
  dynamic startScan() => null;
  @override
  Future<void> connectToPeer(String peerId) async {}
  @override
  Future<void> disconnect(String peerId) async {}
  @override
  Future<void> dispose() async => _events.close();
}

Future<SimRoleRuntime> _buildRuntime(int roleId, String deviceId) async {
  final phone = VirtualPhone(
    deviceId: deviceId,
    deviceName: deviceId,
    transport: _NullTransport(),
  );
  await phone.setup();
  return SimRoleRuntime.forParts(
    roleId: roleId,
    deviceId: deviceId,
    virtualPhone: phone,
    tetherStatusProvider: () => const Idle(),
  );
}

/// A lightweight [RolePeer] fake for testing RoleLifecycle in isolation.
/// Wraps a pre-built [SimRoleRuntime]; never starts a BLE stack.
class _FakeRolePeer implements RolePeer {
  _FakeRolePeer({
    required this.deviceId,
    required this.roleId,
    required SimRoleRuntime runtime,
  }) : _runtime = runtime;

  @override
  final String deviceId;
  @override
  final int roleId;

  final SimRoleRuntime _runtime;

  @override
  RuntimeFacade get runtime => _runtime;

  @override
  Stream<TetherStatusEvent> get tetherEvents => const Stream.empty();

  @override
  Stream<Map<String, Object?>> get eventStream => const Stream.empty();

  /// Records how many times [stop] was called — useful for abort/end tests.
  int stopCount = 0;

  @override
  Future<void> beginTether() async {}

  @override
  Future<void> stop() async {
    stopCount++;
  }
}

void main() {
  group('RoleLifecycle', () {
    test('beginAll spawns roles with joinAtMs == 0 immediately', () async {
      final outbound = <WsMessage>[];
      final ready = <int>[];
      final preBuilt = {
        1: await _buildRuntime(1, 'sim-A1'),
        2: await _buildRuntime(2, 'sim-A2'),
      };

      final lc = RoleLifecycle(
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim', deviceId: 'sim-A1'),
          RoleAssignment(roleId: 2, kind: 'sim', deviceId: 'sim-A2'),
        ],
        spawnPeer: (a) async => _FakeRolePeer(
          deviceId: a.deviceId!,
          roleId: a.roleId,
          runtime: preBuilt[a.roleId]!,
        ),
        onRoleReady: (roleId, _) => ready.add(roleId),
        outbound: outbound.add,
        testId: 't1',
        anchorWallTimeMs: 0,
        nowMs: () => 0,
      );

      await lc.beginAll();

      expect(ready, [1, 2]);
      final joined = outbound.whereType<WsRoleJoined>().toList();
      expect(joined, hasLength(2));
      expect(joined.map((m) => m.roleId).toSet(), {1, 2});
      await lc.endAll();
    });

    test('Successful spawn emits WsRoleJoined with deviceId + joinedAtMs',
        () async {
      final outbound = <WsMessage>[];
      final runtime = await _buildRuntime(1, 'sim-A1');

      final lc = RoleLifecycle(
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim', deviceId: 'sim-A1'),
        ],
        spawnPeer: (a) async => _FakeRolePeer(
          deviceId: a.deviceId!,
          roleId: a.roleId,
          runtime: runtime,
        ),
        onRoleReady: (_, __) {},
        outbound: outbound.add,
        testId: 't1',
        anchorWallTimeMs: 100,
        nowMs: () => 250,
        clockOffsetMs: () => 7,
      );

      await lc.beginAll();
      final joined = outbound.whereType<WsRoleJoined>().single;
      expect(joined.testId, 't1');
      expect(joined.roleId, 1);
      expect(joined.deviceId, 'sim-A1');
      // joinedAtMs = nowMs + clockOffsetMs = 250 + 7
      expect(joined.joinedAtMs, 257);
      await lc.endAll();
    });

    test(
      'role with joinAtMs=30000 does not spawn before elapse(29s), '
      'spawns after elapse(30s)',
      () async {
        // Build the runtime outside the fake_async zone — VirtualPhone
        // setup uses real microtasks/IO that fake_async would deadlock on.
        final runtime = await _buildRuntime(1, 'sim-A1');

        fakeAsync((async) {
          final outbound = <WsMessage>[];
          final ready = <int>[];

          final lc = RoleLifecycle(
            assignments: const [
              RoleAssignment(
                roleId: 1,
                kind: 'sim',
                deviceId: 'sim-A1',
                joinAtMs: 30000,
              ),
            ],
            spawnPeer: (a) async => _FakeRolePeer(
              deviceId: a.deviceId!,
              roleId: a.roleId,
              runtime: runtime,
            ),
            onRoleReady: (roleId, _) => ready.add(roleId),
            outbound: outbound.add,
            testId: 't1',
            anchorWallTimeMs: 0,
            nowMs: () => async.elapsed.inMilliseconds,
          );

          unawaited(lc.beginAll());
          async.flushMicrotasks();

          async.elapse(const Duration(seconds: 29));
          async.flushMicrotasks();
          expect(ready, isEmpty,
              reason: 'should not spawn before joinAtMs');
          expect(outbound.whereType<WsRoleJoined>(), isEmpty);

          async.elapse(const Duration(seconds: 1));
          async.flushMicrotasks();
          expect(ready, [1]);
          expect(outbound.whereType<WsRoleJoined>().single.roleId, 1);

          unawaited(lc.endAll());
          async.flushMicrotasks();
        });
      },
    );

    test('spawn failure emits WsRoleLeft then WsAbort', () async {
      final outbound = <WsMessage>[];

      final lc = RoleLifecycle(
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim', deviceId: 'sim-A1'),
        ],
        spawnPeer: (_) async => throw StateError('ble down'),
        onRoleReady: (_, __) {},
        outbound: outbound.add,
        testId: 't1',
        anchorWallTimeMs: 0,
        nowMs: () => 0,
      );

      await lc.beginAll();

      expect(outbound, hasLength(2));
      expect(outbound[0], isA<WsRoleLeft>());
      expect(outbound[1], isA<WsAbort>());
      final left = outbound[0] as WsRoleLeft;
      expect(left.testId, 't1');
      expect(left.roleId, 1);
      expect(left.reason, 'ble_failure');
      final abort = outbound[1] as WsAbort;
      expect(abort.testId, 't1');
      await lc.endAll();
    });

    test('abortAll cancels pending Timers — no late spawn', () async {
      fakeAsync((async) {
        final outbound = <WsMessage>[];
        var spawnCalls = 0;

        final lc = RoleLifecycle(
          assignments: const [
            RoleAssignment(
              roleId: 1,
              kind: 'sim',
              deviceId: 'sim-A1',
              joinAtMs: 30000,
            ),
          ],
          spawnPeer: (a) async {
            spawnCalls++;
            // If we somehow get called, need to return something non-null.
            // The test expects spawnCalls == 0 after abort.
            throw StateError('spawn must not be called after abort');
          },
          onRoleReady: (_, __) {},
          outbound: outbound.add,
          testId: 't1',
          anchorWallTimeMs: 0,
          nowMs: () => async.elapsed.inMilliseconds,
        );

        unawaited(lc.beginAll());
        async.flushMicrotasks();
        async.elapse(const Duration(seconds: 10));
        async.flushMicrotasks();

        unawaited(lc.abortAll());
        async.flushMicrotasks();

        async.elapse(const Duration(seconds: 30));
        async.flushMicrotasks();

        expect(spawnCalls, 0,
            reason: 'aborted lifecycle must not spawn after Timer would fire');
        expect(outbound, isEmpty);
      });
    });

    test('abortAll stops spawned peers', () async {
      final outbound = <WsMessage>[];
      final runtime = await _buildRuntime(1, 'sim-A1');
      final peer = _FakeRolePeer(
        deviceId: 'sim-A1',
        roleId: 1,
        runtime: runtime,
      );

      final lc = RoleLifecycle(
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim', deviceId: 'sim-A1'),
        ],
        spawnPeer: (_) async => peer,
        onRoleReady: (_, __) {},
        outbound: outbound.add,
        testId: 't1',
        anchorWallTimeMs: 0,
        nowMs: () => 0,
      );

      await lc.beginAll();
      expect(peer.stopCount, 0);
      await lc.abortAll();
      expect(peer.stopCount, 1);
      // Idempotent.
      await lc.abortAll();
      expect(peer.stopCount, 1);
    });

    test('RoleLifecycle accepts a RolePeer-typed spawn function', () async {
      // Construct a FakeRolePeer that emits Tethered immediately.
      final runtime = await _buildRuntime(1, 'sim-A-1');
      final peer = _FakeRolePeer(deviceId: 'sim-A-1', roleId: 1, runtime: runtime);
      final out = <WsMessage>[];
      final lc = RoleLifecycle(
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim', deviceId: 'sim-A-1'),
        ],
        spawnPeer: (a) async => peer,
        onRoleReady: (id, r) {},
        outbound: out.add,
        testId: 't1',
        anchorWallTimeMs: 0,
      );
      await lc.beginAll();
      expect(out.whereType<WsRoleJoined>(), hasLength(1));
      await lc.endAll();
    });
  });
}
