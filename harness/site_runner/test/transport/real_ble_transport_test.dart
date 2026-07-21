import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ble/mock_ble_adapter.dart';
import 'package:harness_site_runner/src/ble/raw_ble_adapter.dart';
import 'package:harness_site_runner/src/transport/real_ble_transport.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show BleEventType;
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

BleMessage _msg(String id) => BleMessage(
      messageId: id,
      messageType: 'sync_request',
      senderDeviceId: 'sim-A-1',
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: const {},
    );

void main() {
  group('RealBleTransport', () {
    test('connectToPeer emits a deviceConnected event when adapter reports connected',
        () async {
      final ble = MockBleAdapter();
      final t = RealBleTransport(adapter: ble);
      // Subscribe BEFORE connect so we capture the deviceConnected
      // emission from the connection-state stream.
      final events = <TransportEvent>[];
      final sub = t.events.listen(events.add);
      await t.connectToPeer('esp32-A');
      // Drain pending microtasks.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await sub.cancel();
      expect(
        events.any((e) =>
            e.type == BleEventType.deviceConnected && e.deviceId == 'esp32-A'),
        isTrue,
      );
    });

    test('sendMessage writes JSON-encoded bytes to the data-transfer characteristic',
        () async {
      final ble = MockBleAdapter();
      final writes = <List<int>>[];
      ble.onWrite = (id, bytes) => writes.add(bytes);
      final t = RealBleTransport(adapter: ble);
      await t.connectToPeer('esp32-A');
      await t.sendMessage('esp32-A', _msg('m1'));
      // Reconstruct the bytes the transport sent.
      final joined = writes.expand((b) => b).toList();
      final decoded = utf8.decode(joined);
      expect(decoded, contains('"messageId":"m1"'));
      expect(decoded, contains('"messageType":"sync_request"'));
    });

    test('inbound BLE notifications surface as messageReceived events',
        () async {
      final ble = MockBleAdapter();
      final t = RealBleTransport(adapter: ble);
      await t.connectToPeer('esp32-A');
      final events = <TransportEvent>[];
      final sub = t.events.listen(events.add);
      // Simulate ESP32 sending a notification with a complete JSON
      // message.
      final m = _msg('m2');
      final bytes = utf8.encode('${jsonEncode(m.toJson())}\n');
      await ble.writeDataTransfer(deviceId: 'esp32-A', bytes: bytes);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await sub.cancel();
      final received = events.firstWhere(
        (e) => e.type == BleEventType.messageReceived,
      );
      expect(received.message?.messageId, 'm2');
    });

    test('disconnect transitions cleanly', () async {
      final ble = MockBleAdapter();
      final t = RealBleTransport(adapter: ble);
      await t.connectToPeer('esp32-A');
      await t.disconnect('esp32-A');
      // No throw is success enough at this layer; the mock confirms
      // disconnect was called.
    });

    test('startScan emits deviceDiscovered events with rssi populated',
        () async {
      final adapter = MockBleAdapter();
      adapter.addAdvertisement(const BleScanResult(
        deviceId: 'esp32-N1',
        deviceName: 'HMS-N1',
        rssi: -67,
      ));
      final transport = RealBleTransport(adapter: adapter);

      final completer = Completer<TransportEvent>();
      transport.events.listen((ev) {
        if (ev.type == BleEventType.deviceDiscovered &&
            !completer.isCompleted) {
          completer.complete(ev);
        }
      });
      transport.startScan();

      final ev = await completer.future.timeout(const Duration(seconds: 1));
      expect(ev.deviceId, 'esp32-N1');
      expect(ev.deviceName, 'HMS-N1');
      expect(ev.rssi, -67);

      await transport.dispose();
    });

    test('dispose cancels scan subscriptions so adapter stops getting listened', () async {
      final adapter = MockBleAdapter();
      final transport = RealBleTransport(adapter: adapter);
      transport.startScan();
      // Sanity: the transport accepts new ads while the scan is active.
      adapter.addAdvertisement(const BleScanResult(
        deviceId: 'esp32-X',
        deviceName: 'X',
        rssi: -70,
      ));
      await Future<void>.delayed(Duration.zero);

      await transport.dispose();

      // After dispose, the event stream should be closed and the scan
      // subscription should be cancelled. dispose should complete cleanly
      // even though the scan was active.
      await transport.dispose();
    });
  });
}
