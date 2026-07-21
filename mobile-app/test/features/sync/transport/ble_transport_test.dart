import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/ble_client.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/ble_transport.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

void main() {
  test('BleTransport propagates rssi from BleEvent to TransportEvent',
      () async {
    final client = _FakeBleClient();
    final transport = BleTransport(client);

    TransportEvent? received;
    final sub = transport.events.listen((e) => received = e);

    client.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp32-A',
      deviceName: 'HMS-A',
      rssi: -42,
    ));

    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(received, isNotNull);
    expect(received!.rssi, -42);

    await sub.cancel();
    await transport.dispose();
  });
}

class _FakeBleClient implements BleClient {
  final _events = StreamController<BleEvent>.broadcast();

  @override
  Stream<BleEvent> get events => _events.stream;

  void add(BleEvent event) => _events.add(event);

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
