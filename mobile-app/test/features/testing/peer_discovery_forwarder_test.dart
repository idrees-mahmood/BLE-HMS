import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';
import 'package:hms_offline/features/testing/peer_discovery_forwarder.dart';
import 'package:hms_offline/features/testing/test_mode_service.dart';

void main() {
  group('PeerDiscoveryForwarder', () {
    test('forwards a single peer_discovered event for a first sighting',
        () async {
      final tm = TestModeService()..begin(testId: 't1', step: 'setup');
      final emitted = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: tm, sink: emitted.add);
      final controller = StreamController<BleEvent>.broadcast();
      var nowMs = 0;

      final fwd = PeerDiscoveryForwarder(
        source: controller.stream,
        emitter: emitter,
        nowMs: () => nowMs,
      )..start();

      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1));
      final ev = emitted.single;
      expect(ev['event_type'], 'peer_discovered');
      expect((ev['payload']! as Map)['peer_device_id'], 'esp32-N1');
      expect((ev['payload']! as Map)['rssi'], -67);

      await fwd.stop();
      await controller.close();
    });

    test('emits nothing when TestModeService is inactive', () async {
      final tm = TestModeService(); // not begun
      final emitted = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: tm, sink: emitted.add);
      final controller = StreamController<BleEvent>.broadcast();

      final fwd = PeerDiscoveryForwarder(
        source: controller.stream,
        emitter: emitter,
        nowMs: () => 0,
      )..start();

      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, isEmpty);

      await fwd.stop();
      await controller.close();
    });

    test('rate-limits to one event per (peer) per 1s when rssi is stable',
        () async {
      final tm = TestModeService()..begin(testId: 't1', step: 'setup');
      final emitted = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: tm, sink: emitted.add);
      final controller = StreamController<BleEvent>.broadcast();
      var nowMs = 1000;

      final fwd = PeerDiscoveryForwarder(
        source: controller.stream,
        emitter: emitter,
        nowMs: () => nowMs,
      )..start();

      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);
      nowMs = 1300;
      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -68,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1));

      await fwd.stop();
      await controller.close();
    });

    test('emits immediately on >=10 dBm RSSI crossing inside the window',
        () async {
      final tm = TestModeService()..begin(testId: 't1', step: 'setup');
      final emitted = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: tm, sink: emitted.add);
      final controller = StreamController<BleEvent>.broadcast();
      var nowMs = 2000;

      final fwd = PeerDiscoveryForwarder(
        source: controller.stream,
        emitter: emitter,
        nowMs: () => nowMs,
      )..start();

      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -85,
      ));
      await Future<void>.delayed(Duration.zero);
      nowMs = 2200;
      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -73,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2));
      expect((emitted.last['payload']! as Map)['rssi'], -73);

      await fwd.stop();
      await controller.close();
    });

    test('start() is idempotent — second call does not double-subscribe',
        () async {
      final tm = TestModeService()..begin(testId: 't1', step: 'setup');
      final emitted = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: tm, sink: emitted.add);
      final controller = StreamController<BleEvent>.broadcast();

      final fwd = PeerDiscoveryForwarder(
        source: controller.stream,
        emitter: emitter,
        nowMs: () => 0,
      )..start();
      fwd.start(); // second call must be a no-op

      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1),
          reason: 'second start() must not create a second subscription');

      await fwd.stop();
      await controller.close();
    });

    test('emits at exactly 1000ms boundary (>= window)', () async {
      final tm = TestModeService()..begin(testId: 't1', step: 'setup');
      final emitted = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: tm, sink: emitted.add);
      final controller = StreamController<BleEvent>.broadcast();
      var nowMs = 1000;
      final fwd = PeerDiscoveryForwarder(
        source: controller.stream,
        emitter: emitter,
        nowMs: () => nowMs,
      )..start();

      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);
      nowMs = 2000; // exactly 1000 ms after the first emission
      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2),
          reason: 'window check is >= so 1000ms exact must emit');

      await fwd.stop();
      await controller.close();
    });

    test('emits at exactly 10 dBm rssi delta (>= threshold), suppresses 9 dBm',
        () async {
      final tm = TestModeService()..begin(testId: 't1', step: 'setup');
      final emitted = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: tm, sink: emitted.add);
      final controller = StreamController<BleEvent>.broadcast();
      var nowMs = 5000;
      final fwd = PeerDiscoveryForwarder(
        source: controller.stream,
        emitter: emitter,
        nowMs: () => nowMs,
      )..start();

      // Anchor — first sighting.
      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      // 200 ms later, 9 dBm delta within window — must suppress.
      nowMs = 5200;
      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -58,
      ));
      await Future<void>.delayed(Duration.zero);

      // 100 ms later still inside the window, 10 dBm delta from anchor —
      // must emit (escape hatch is inclusive).
      nowMs = 5300;
      controller.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -57,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2),
          reason: '9 dBm should suppress, 10 dBm should emit (>= threshold)');
      expect((emitted.last['payload']! as Map)['rssi'], -57);

      await fwd.stop();
      await controller.close();
    });
  });
}
