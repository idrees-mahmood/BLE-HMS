import 'dart:async';

import 'package:hms_offline/features/sync/ble_client.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

/// Adapts [BLEManager] to the [SyncTransport] interface.
///
/// All method calls are delegated to the underlying [BLEManager]. BLE events
/// are mapped one-to-one to [TransportEvent] instances and re-emitted on
/// [events].
class BleTransport implements SyncTransport {
  final BleClient _bleManager;

  final _eventController = StreamController<TransportEvent>.broadcast();
  StreamSubscription<BleEvent>? _bleEventSubscription;

  BleTransport(this._bleManager) {
    _bleEventSubscription = _bleManager.events.listen(
      _onBleEvent,
      onError: (Object error) {
        _eventController.addError(error);
      },
    );
  }

  @override
  Stream<TransportEvent> get events => _eventController.stream;

  @override
  dynamic startScan() {
    return _bleManager.startScan();
  }

  @override
  Future<void> connectToPeer(String peerId) {
    return _bleManager.connect(peerId);
  }

  @override
  Future<void> disconnect(String peerId) {
    return _bleManager.disconnect(peerId);
  }

  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerId) async {
    // BleClient.readDeviceInfo returns nullable (ProxyBleClient returns null
    // as a V1 stub). Fall back to a minimal PeerDeviceInfo so callers see a
    // non-null result even when the proxy can't supply device info.
    return await _bleManager.readDeviceInfo(peerId) ??
        PeerDeviceInfo(
          deviceId: peerId,
          deviceName: 'Unknown ESP32',
          deviceType: 'esp32_relay',
          lamportClock: 0,
        );
  }

  @override
  Future<void> sendMessage(String peerId, BleMessage message) {
    return _bleManager.sendMessage(peerId, message);
  }

  @override
  Future<void> dispose() async {
    await _bleEventSubscription?.cancel();
    _bleEventSubscription = null;
    await _eventController.close();
    await _bleManager.dispose();
  }

  void _onBleEvent(BleEvent event) {
    _eventController.add(
      TransportEvent(
        type: event.type,
        deviceId: event.deviceId,
        deviceName: event.deviceName,
        message: event.message,
        errorMessage: event.errorMessage,
        rssi: event.rssi,
      ),
    );
  }
}
