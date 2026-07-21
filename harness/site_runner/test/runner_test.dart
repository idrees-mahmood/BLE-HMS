import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ble/mock_ble_adapter.dart';
import 'package:harness_site_runner/src/ble/raw_ble_adapter.dart';
import 'package:harness_site_runner/src/runner.dart';
import 'package:harness_site_runner/src/site_config.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

Future<({HttpServer server, List<String> received, int port})>
    _startEchoServer() async {
  final received = <String>[];
  final handler = webSocketHandler((WebSocketChannel ws, String? _) {
    ws.stream.listen(
      (frame) => received
          .add(frame is String ? frame : utf8.decode(frame as List<int>)),
    );
  });
  final server = await shelf_io.serve(handler, '127.0.0.1', 0);
  return (server: server, received: received, port: server.port);
}

void main() {
  group('SiteRunner', () {
    test('start registers with director and connects N transports to the ESP32',
        () async {
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final cfg = SiteConfig.parseYaml('''
site: A
sim_slots: 2
home_pc:
  url: ws://127.0.0.1:${s.port}/
  token: secret
''');

      // Track every adapter the factory produces so the test can
      // assert each was connected.
      final adapters = <MockBleAdapter>[];
      final runner = SiteRunner(
        config: cfg,
        adapterFactory: () {
          final a = MockBleAdapter();
          adapters.add(a);
          return a;
        },
        initialEspScanDurationForTest: Duration.zero,
      );
      await runner.start(esp32DeviceId: 'esp32-A');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await runner.stop();

      // 1. Register frame received by director.
      expect(s.received, isNotEmpty);
      final reg = jsonDecode(s.received.first) as Map<String, Object?>;
      expect(reg['type'], 'register');
      expect(reg['site'], 'A');
      expect(reg['sim_slots'], 2);
      expect(reg['token'], 'secret');

      // 2. N adapters were created (one per sim slot).
      expect(adapters, hasLength(2));

      // 3. Each adapter saw a connect for esp32-A. We verify
      //    indirectly by observing peer_connect events in the
      //    director's received frames.
      final batches = s.received.skip(1).map(
            (raw) => jsonDecode(raw) as Map<String, Object?>,
          );
      final peerConnects = <String>[];
      for (final b in batches) {
        if (b['type'] != 'event_batch') continue;
        for (final ev in (b['events']! as List)) {
          final m = (ev as Map).cast<String, Object?>();
          if (m['event_type'] == 'peer_connect') {
            peerConnects.add(m['device_id']! as String);
          }
        }
      }
      // Two sim endpoints, two peer_connect events expected.
      expect(peerConnects, hasLength(2));
      expect(peerConnects.toSet(), {'sim-A-1', 'sim-A-2'});
    });

    test('emits peer_discovered events from BLE advertisements', () async {
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final cfg = SiteConfig.parseYaml('''
site: A
sim_slots: 1
home_pc:
  url: ws://127.0.0.1:${s.port}/
  token: secret
''');

      final adapters = <MockBleAdapter>[];
      final runner = SiteRunner(
        config: cfg,
        adapterFactory: () {
          final a = MockBleAdapter();
          // Pre-queue an advertisement so startScan() will replay it.
          a.addAdvertisement(const BleScanResult(
            deviceId: 'esp32-A',
            deviceName: 'HMS-A',
            rssi: -64,
          ));
          adapters.add(a);
          return a;
        },
        initialEspScanDurationForTest: Duration.zero,
      );

      await runner.start(esp32DeviceId: 'esp32-A');
      expect(adapters, hasLength(1));

      // Poll for the peer_discovered event with a 2 s deadline. More
      // deterministic than a fixed sleep — passes immediately when the
      // round-trip is fast and gives slow CI a full budget.
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      while (DateTime.now().isBefore(deadline)) {
        final hit = s.received.any((raw) {
          final m = jsonDecode(raw) as Map<String, Object?>;
          if (m['type'] != 'event_batch') return false;
          for (final ev in (m['events']! as List)) {
            if ((ev as Map)['event_type'] == 'peer_discovered') return true;
          }
          return false;
        });
        if (hit) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await runner.stop();

      // Look for a peer_discovered event in the director's received frames.
      final peerDiscovered = <Map<String, Object?>>[];
      for (final raw in s.received) {
        final m = jsonDecode(raw) as Map<String, Object?>;
        if (m['type'] != 'event_batch') continue;
        for (final ev in (m['events']! as List)) {
          final e = (ev as Map).cast<String, Object?>();
          if (e['event_type'] == 'peer_discovered') peerDiscovered.add(e);
        }
      }

      expect(peerDiscovered, isNotEmpty,
          reason: 'no peer_discovered event reached the director echo server');
      final pd = peerDiscovered.first;
      expect((pd['payload']! as Map)['peer_device_id'], 'esp32-A');
      expect((pd['payload']! as Map)['rssi'], -64);
    });

    test(
        'start() with no esp32DeviceId auto-tethers to the first discovered ESP32',
        () async {
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final cfg = SiteConfig.parseYaml('''
site: A
sim_slots: 1
home_pc:
  url: ws://127.0.0.1:${s.port}/
  token: secret
''');

      final runner = SiteRunner(
        config: cfg,
        adapterFactory: () {
          final a = MockBleAdapter();
          // Pre-queue an advertisement; auto-tether should pick this up
          // and call connectToPeer without any explicit device id.
          a.addAdvertisement(const BleScanResult(
            deviceId: 'esp32-auto',
            deviceName: 'HMS-Auto',
            rssi: -55,
          ));
          return a;
        },
        initialEspScanDurationForTest: Duration.zero,
      );

      // No esp32DeviceId — auto-discovery should kick in.
      await runner.start();

      // Wait until a peer_connect event lands (auto-tether succeeded).
      final deadline = DateTime.now().add(const Duration(seconds: 2));
      var connected = false;
      while (DateTime.now().isBefore(deadline) && !connected) {
        for (final raw in s.received) {
          final m = jsonDecode(raw) as Map<String, Object?>;
          if (m['type'] != 'event_batch') continue;
          for (final ev in (m['events']! as List)) {
            final e = (ev as Map).cast<String, Object?>();
            if (e['event_type'] == 'peer_connect' &&
                (e['payload']! as Map)['peer'] == 'esp32-auto') {
              connected = true;
              break;
            }
          }
          if (connected) break;
        }
        if (!connected) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      await runner.stop();

      expect(connected, isTrue,
          reason: 'auto-tether should have connected to esp32-auto without '
              'an explicit esp32DeviceId argument');
    });

    test(
        'start() with bleManagerFactory connects + registers but does NOT '
        'eagerly spawn SimPhoneNodes (deferred to WsBegin)', () async {
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final cfg = SiteConfig.parseYaml('''
site: A
sim_slots: 2
home_pc:
  url: ws://127.0.0.1:${s.port}/
  token: secret
''');

      final runner = SiteRunner(
        config: cfg,
        adapterFactory: () => MockBleAdapter(),
        bleManagerFactory: () => BLEManager(const MessageHandler()),
        tetherSessionFactory: (mgr) => TetherSession(bleManager: mgr),
        initialEspScanDurationForTest: Duration.zero,
      );
      await runner.start();
      addTearDown(runner.stop);

      // `runner.nodes` is empty until WsBegin arrives
      // and the RoleLifecycle spawns the per-role SimPhoneNodes. The
      // node-spawn integration is covered end-to-end in
      // `runner_lifecycle_test.dart`.
      expect(runner.nodes, isEmpty,
          reason: 'start() must not eagerly spawn nodes before WsBegin');

      // Register frame still flows.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(s.received, isNotEmpty);
      final reg = jsonDecode(s.received.first) as Map<String, Object?>;
      expect(reg['type'], 'register');
    });
  });
}
