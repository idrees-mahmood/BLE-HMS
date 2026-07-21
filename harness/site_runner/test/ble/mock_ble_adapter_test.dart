import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ble/mock_ble_adapter.dart';
import 'package:harness_site_runner/src/ble/raw_ble_adapter.dart';

void main() {
  group('MockBleAdapter', () {
    test('startScan emits configured advertisements', () async {
      final adapter = MockBleAdapter()
        ..addAdvertisement(const BleScanResult(
          deviceId: '00:11:22:33:44:55',
          deviceName: 'ESP32-Mesh-Node',
          rssi: -50,
        ));
      final ad = await adapter.startScan(serviceUuid: 'svc-uuid').first;
      expect(ad.deviceId, '00:11:22:33:44:55');
      expect(ad.deviceName, 'ESP32-Mesh-Node');
    });

    test('connect resolves; connectionStateOf transitions through connecting → connected',
        () async {
      final adapter = MockBleAdapter();
      final states = <RawConnectionState>[];
      adapter.connectionStateOf('dev').listen(states.add);
      await adapter.connect(deviceId: 'dev');
      // Allow the mock's async emissions to flush.
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(states, [RawConnectionState.connecting, RawConnectionState.connected]);
    });

    test('writeDataTransfer + subscribeToDataTransfer round-trip', () async {
      final adapter = MockBleAdapter();
      await adapter.connect(deviceId: 'dev');
      final received = <List<int>>[];
      final sub = adapter.subscribeToDataTransfer(deviceId: 'dev').listen(received.add);
      // The mock loopback echoes every write back as a notification.
      await adapter.writeDataTransfer(deviceId: 'dev', bytes: [1, 2, 3]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sub.cancel();
      expect(received, [
        [1, 2, 3],
      ]);
    });

    test('disconnect emits disconnected state', () async {
      final adapter = MockBleAdapter();
      final states = <RawConnectionState>[];
      adapter.connectionStateOf('dev').listen(states.add);
      await adapter.connect(deviceId: 'dev');
      await adapter.disconnect(deviceId: 'dev');
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(states.last, RawConnectionState.disconnected);
    });

    test(
        'onRead fires on default loopback delivery with the device id and bytes',
        () async {
      final adapter = MockBleAdapter();
      final ids = <String>[];
      final payloads = <List<int>>[];
      adapter.onRead = (id, bytes) {
        ids.add(id);
        payloads.add(bytes);
      };

      // Subscribe so the broadcast controller actually delivers.
      adapter.subscribeToDataTransfer(deviceId: 'dev').listen((_) {});

      await adapter.writeDataTransfer(deviceId: 'dev', bytes: [9, 8, 7]);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(ids, ['dev']);
      expect(payloads, [
        [9, 8, 7],
      ]);
    });

    test(
        'onRead does not fire when onWrite intercepts the write '
        '(no inbound delivery occurs)', () async {
      final adapter = MockBleAdapter();
      final observed = <(String, List<int>)>[];
      adapter.onRead = (id, bytes) => observed.add((id, bytes));
      // onWrite that drops the message — no _deliver call should happen.
      adapter.onWrite = (_, __) {};

      adapter.subscribeToDataTransfer(deviceId: 'dev').listen((_) {});
      await adapter.writeDataTransfer(deviceId: 'dev', bytes: [1]);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      expect(observed, isEmpty);
    });

    test(
        'onRead fires once per delivered frame and bytes still reach '
        'subscribers', () async {
      final adapter = MockBleAdapter();
      final observed = <List<int>>[];
      adapter.onRead = (_, bytes) => observed.add(bytes);

      final received = <List<int>>[];
      final sub = adapter
          .subscribeToDataTransfer(deviceId: 'dev')
          .listen(received.add);

      await adapter.writeDataTransfer(deviceId: 'dev', bytes: [1]);
      await adapter.writeDataTransfer(deviceId: 'dev', bytes: [2, 3]);
      await adapter.writeDataTransfer(deviceId: 'dev', bytes: [4, 5, 6]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      await sub.cancel();

      expect(observed, [
        [1],
        [2, 3],
        [4, 5, 6],
      ]);
      expect(received, [
        [1],
        [2, 3],
        [4, 5, 6],
      ]);
    });
  });
}
