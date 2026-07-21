import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/discovery_bridge.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show BleEventType;
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

void main() {
  group('PeerDiscoveryBridge', () {
    test('emits a peer_discovered Event for each first sighting', () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      var nowMs = 0;
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => nowMs,
      );
      bridge.start();

      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1));
      expect(emitted.first.eventType, EventType.peerDiscovered);
      expect(emitted.first.deviceId, 'sim-A-1');
      expect(emitted.first.payload['peer_device_id'], 'esp32-N1');
      expect(emitted.first.payload['rssi'], -67);
      expect(emitted.first.payload['service_uuid'], isNotEmpty);

      await bridge.stop();
      await controller.close();
    });

    test('drops repeat sightings within the 1s window when rssi is stable',
        () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      var nowMs = 1000;
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => nowMs,
      );
      bridge.start();

      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);
      nowMs = 1200;
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -68,
      ));
      await Future<void>.delayed(Duration.zero);
      nowMs = 1400;
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -66,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1));

      await bridge.stop();
      await controller.close();
    });

    test('emits immediately when rssi crosses by >= 10 dBm regardless of window',
        () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      var nowMs = 2000;
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => nowMs,
      );
      bridge.start();

      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -85,
      ));
      await Future<void>.delayed(Duration.zero);

      nowMs = 2200;
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -73,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2));
      expect(emitted.last.payload['rssi'], -73);

      await bridge.stop();
      await controller.close();
    });

    test('tracks distinct (observer, peer) pairs independently', () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      var nowMs = 3000;
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => nowMs,
      );
      bridge.start();

      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N2',
        rssi: -71,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2));
      expect(emitted.map((e) => e.payload['peer_device_id']).toSet(),
          {'esp32-N1', 'esp32-N2'});

      await bridge.stop();
      await controller.close();
    });

    test('ignores non-deviceDiscovered events', () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => 0,
      );
      bridge.start();

      controller.add(const TransportEvent(
        type: BleEventType.deviceConnected,
        deviceId: 'esp32-N1',
      ));
      controller.add(const TransportEvent(
        type: BleEventType.deviceDisconnected,
        deviceId: 'esp32-N1',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, isEmpty);

      await bridge.stop();
      await controller.close();
    });

    test('emits at exactly 1000ms boundary (>= window)', () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      var nowMs = 1000;
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => nowMs,
      );
      bridge.start();

      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);
      nowMs = 2000; // exactly 1000 ms after the first emission
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2),
          reason: 'window check is >= so 1000ms exact must emit');

      await bridge.stop();
      await controller.close();
    });

    test('emits at exactly 10 dBm rssi delta (>= threshold), suppresses 9 dBm',
        () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      var nowMs = 5000;
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => nowMs,
      );
      bridge.start();

      // Anchor — first sighting.
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      // 200 ms later, 9 dBm delta within window — must suppress.
      nowMs = 5200;
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -58,
      ));
      await Future<void>.delayed(Duration.zero);

      // 100 ms later still inside the window, 10 dBm delta from anchor —
      // must emit (escape hatch is inclusive).
      nowMs = 5300;
      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -57,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(2),
          reason: '9 dBm should suppress, 10 dBm should emit (>= threshold)');
      expect(emitted.last.payload['rssi'], -57);

      await bridge.stop();
      await controller.close();
    });

    test('start() is idempotent — second call does not double-subscribe',
        () async {
      final emitted = <Event>[];
      final controller = StreamController<TransportEvent>();
      final bridge = PeerDiscoveryBridge(
        observerDeviceId: 'sim-A-1',
        source: controller.stream,
        sink: emitted.add,
        nowMs: () => 0,
      );
      bridge.start();
      bridge.start(); // second call must be a no-op

      controller.add(const TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp32-N1',
        rssi: -67,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(emitted, hasLength(1),
          reason: 'second start() must not create a second subscription');

      await bridge.stop();
      await controller.close();
    });
  });
}
