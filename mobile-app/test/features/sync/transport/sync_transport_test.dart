import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show BleEventType;
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

void main() {
  test('TransportEvent carries optional rssi for deviceDiscovered events', () {
    const e = TransportEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp32-N1',
      rssi: -67,
    );
    expect(e.rssi, -67);
    expect(e.deviceId, 'esp32-N1');
    expect(e.type, BleEventType.deviceDiscovered);
  });

  test('rssi defaults to null when omitted', () {
    const e = TransportEvent(
      type: BleEventType.deviceConnected,
      deviceId: 'esp32-N1',
    );
    expect(e.rssi, isNull);
  });
}
