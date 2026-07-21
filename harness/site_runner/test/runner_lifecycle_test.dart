// SiteRunner lifecycle test: verifies that RolePeer spawning
// is deferred to WsBegin via RoleLifecycle, instead of happening eagerly
// during start().
//
// We inject an in-memory inbound stream + outbound sink to drive the
// runner without standing up a real WsClient. A counter-equipped
// `spawnPeer` factory tracks every constructed peer; the test asserts
// (a) no spawn happens during start(), (b) immediate-joinAt roles spawn
// when WsBegin arrives, (c) late-join roles only spawn after fake_async
// elapses the join delay, and (d) each successful spawn emits a
// WsRoleJoined upstream.

import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/ble/mock_ble_adapter.dart';
import 'package:harness_site_runner/src/ble/raw_ble_adapter.dart';
import 'package:harness_site_runner/src/dispatch/runtime_facade.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';
import 'package:harness_site_runner/src/preflight/preflight_ble_scanner.dart';
import 'package:harness_site_runner/src/preflight/preflight_checker.dart';
import 'package:harness_site_runner/src/runner.dart';
import 'package:harness_site_runner/src/scenario/role_peer.dart';
import 'package:harness_site_runner/src/scenario/sim_role_runtime.dart';
import 'package:harness_site_runner/src/site_config.dart';
import 'package:hms_offline/features/sync/ble_manager.dart'
    show PeerDeviceInfo;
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

/// Minimal [RolePeer] stub that wraps a pre-built [SimRoleRuntime].
/// Factories are never called so no BLE stack is needed.
class _StubPeer implements RolePeer {
  _StubPeer({required this.deviceId, required this.roleId, required SimRoleRuntime runtime})
      : _runtime = runtime;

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

  @override
  Future<void> beginTether() async {}

  @override
  Future<void> stop() async {}
}

class _StubScanner implements PreflightBleScanner {
  @override
  Future<List<BleScanResult>> scanFor({
    required String serviceUuid,
    required Duration duration,
  }) async =>
      const <BleScanResult>[];
}

SiteConfig _makeConfig() => SiteConfig.parseYaml('''
site: A
sim_slots: 2
home_pc:
  url: ws://127.0.0.1:0/
  token: t
''');

PreflightChecker _makePreflight() => PreflightChecker(
      site: 'A',
      attachedPhoneIds: const {},
      simSlots: 2,
      bleScanner: _StubScanner(),
      phonePinger: (_) async => true,
      serviceUuid: 'a1b2c3d4-e5f6-7890-abcd-ef1234567890',
      scanDuration: const Duration(milliseconds: 1),
      overallTimeout: const Duration(seconds: 2),
    );

void main() {
  group('SiteRunner lifecycle', () {
    test('start() does NOT eagerly spawn RolePeers', () async {
      var spawnCalls = 0;
      final inbound = StreamController<WsMessage>.broadcast();
      final outbound = <WsMessage>[];
      // Need a runtime ready for the stub peer (build outside the test body
      // since VirtualPhone.setup is async).
      final stubRuntime = await _buildRuntime(1, 'sim-A-1');

      final runner = SiteRunner(
        config: _makeConfig(),
        adapterFactory: MockBleAdapter.new,
        preflightChecker: _makePreflight(),
        bleManagerFactory: () =>
            throw StateError('eager spawn must not call bleManagerFactory'),
      );

      await runner.startForTest(
        inbound: inbound.stream,
        outbound: outbound.add,
        spawnPeerOverride: (a) async {
          spawnCalls++;
          return _StubPeer(
            deviceId: a.deviceId ?? 'sim-${a.roleId}',
            roleId: a.roleId,
            runtime: stubRuntime,
          );
        },
      );

      // No begin yet — spawn must not have happened.
      expect(spawnCalls, 0,
          reason: 'SiteRunner.start() must not spawn peers eagerly');
      expect(outbound, isEmpty);

      await runner.stop();
      await inbound.close();
    });

    test(
      'WsBegin spawns immediate roles immediately; late-join role waits '
      'for fake-async elapse(30s) and emits WsRoleJoined per spawn',
      () async {
        // Build runtimes outside the fake_async zone — VirtualPhone setup
        // uses real microtasks/IO that fake_async would deadlock on.
        final runtimeR1 = await _buildRuntime(1, 'sim-A-1');
        final runtimeR2 = await _buildRuntime(2, 'sim-A-2');

        // Stand up the SiteRunner + drive `startForTest` outside the
        // fake_async zone too — startForTest doesn't await any real I/O
        // but the preflight checker's overallTimeout would arm a real
        // Timer if it ran inside fake_async.
        var spawnCalls = 0;
        final spawnedRoleIds = <int>[];
        final inbound = StreamController<WsMessage>.broadcast(sync: true);
        final outbound = <WsMessage>[];

        final runner = SiteRunner(
          config: _makeConfig(),
          adapterFactory: MockBleAdapter.new,
          preflightChecker: _makePreflight(),
          bleManagerFactory: () => throw StateError('unused'),
        );

        addTearDown(() async {
          await runner.stop();
          await inbound.close();
        });

        fakeAsync((async) {
          unawaited(runner.startForTest(
            inbound: inbound.stream,
            outbound: outbound.add,
            spawnPeerOverride: (a) async {
              spawnCalls++;
              spawnedRoleIds.add(a.roleId);
              return _StubPeer(
                deviceId: a.deviceId!,
                roleId: a.roleId,
                runtime: a.roleId == 1 ? runtimeR1 : runtimeR2,
              );
            },
            nowMsOverride: () => async.elapsed.inMilliseconds,
            clockOffsetMsOverride: () => 0,
          ));
          async.flushMicrotasks();

          expect(spawnCalls, 0,
              reason: 'no spawn during start() before WsBegin');

          // Drive prepare → ready. Preflight uses a real `BleScanner`
          // via the stub; its `scanFor` short-circuits to const [] so no
          // real Timer arms.
          inbound.add(
            WsPrepare(
              testId: 't1',
              assignments: const [
                RoleAssignment(roleId: 1, kind: 'sim', deviceId: 'sim-A-1'),
                RoleAssignment(
                  roleId: 2,
                  kind: 'sim',
                  deviceId: 'sim-A-2',
                  joinAtMs: 30000,
                ),
              ],
              topology: RunTopology.sim,
            ),
          );
          // Flush enough to settle the preflight check (it awaits the
          // stub scanner). The scanner is sync-returning so a few
          // microtask flushes are enough.
          async.flushMicrotasks();
          async.elapse(const Duration(milliseconds: 50));
          async.flushMicrotasks();

          // Prepare result + ready emitted, no spawns yet.
          expect(outbound.whereType<WsPrepareResult>(), hasLength(1));
          expect(outbound.whereType<WsReady>(), hasLength(1));
          expect(spawnCalls, 0,
              reason: 'WsPrepare must not spawn peers (deferred to WsBegin)');

          inbound.add(WsBegin(
            testId: 't1',
            anchorWallTimeMs: async.elapsed.inMilliseconds,
          ));
          async.flushMicrotasks();

          // Immediate role spawned right away; late-join still pending.
          expect(spawnedRoleIds, [1]);
          expect(outbound.whereType<WsRoleJoined>(), hasLength(1));
          expect(outbound.whereType<WsRoleJoined>().single.roleId, 1);

          async.elapse(const Duration(seconds: 29));
          async.flushMicrotasks();
          expect(spawnedRoleIds, [1],
              reason: 'late-join role must not spawn before joinAtMs');

          async.elapse(const Duration(seconds: 1));
          async.flushMicrotasks();
          expect(spawnedRoleIds, [1, 2],
              reason: 'late-join role spawns after elapse(30s)');

          final joined = outbound.whereType<WsRoleJoined>().toList();
          expect(joined, hasLength(2));
          expect(joined.map((m) => m.roleId).toSet(), {1, 2});
        });
      },
    );
  });
}
