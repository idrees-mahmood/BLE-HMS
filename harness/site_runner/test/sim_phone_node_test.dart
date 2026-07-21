import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/sim_phone_node.dart';
import 'package:hms_offline/features/sync/ble_client.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';

void main() {
  group('SimPhoneNode', () {
    test('start() wires the production bundle and reports Idle before tether',
        () async {
      final node = SimPhoneNode(
        deviceId: 'sim-A-1',
        deviceName: 'Sim A-1',
        bleManagerFactory: _FakeBleClient.new,
        tetherSessionFactory: (mgr) => TetherSession(bleManager: mgr),
      );
      await node.start();
      addTearDown(node.stop);

      expect(node.virtualPhone.deviceId, 'sim-A-1');
      expect(node.tetherStatus, isA<Idle>(),
          reason: 'fresh session should report Idle before beginTether()');
      expect(node.isDisposed, isFalse);

      final sub = node.statusStream.listen((_) {});
      addTearDown(sub.cancel);
    });

    test('start() twice throws StateError', () async {
      final node = SimPhoneNode(
        deviceId: 'sim-A-1',
        deviceName: 'Sim A-1',
        bleManagerFactory: _FakeBleClient.new,
        tetherSessionFactory: (mgr) => TetherSession(bleManager: mgr),
      );
      await node.start();
      addTearDown(node.stop);

      expect(() => node.start(), throwsStateError);
    });

    test('stop() marks the node disposed and is idempotent', () async {
      final node = SimPhoneNode(
        deviceId: 'sim-A-1',
        deviceName: 'Sim A-1',
        bleManagerFactory: _FakeBleClient.new,
        tetherSessionFactory: (mgr) => TetherSession(bleManager: mgr),
      );
      await node.start();
      await node.stop();
      expect(node.isDisposed, isTrue);
      // Second stop is a no-op (idempotent).
      await node.stop();
      expect(node.isDisposed, isTrue);
    });
  });
}

class _FakeBleClient implements BleClient {
  final _events = StreamController<BleEvent>.broadcast();

  @override
  Stream<BleEvent> get events => _events.stream;

  @override
  Future<void> connect(String deviceId) async {}

  @override
  Future<void> disconnect(String deviceId) async {}

  @override
  Future<void> sendMessage(String deviceId, BleMessage message) async {}

  @override
  StreamSubscription<dynamic> startScan() =>
      const Stream<dynamic>.empty().listen((_) {});

  @override
  Future<PeerDeviceInfo?> readDeviceInfo(String deviceId) async => null;

  @override
  Future<void> dispose() => _events.close();
}
