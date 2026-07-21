// test/mesh/core/in_process_transport.dart
import 'dart:async';

import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

import 'message_bus.dart';

/// SyncTransport backed by an in-process MessageBus for simulation testing.
class InProcessTransport implements SyncTransport {
  final String deviceId;
  final String deviceName;
  final MessageBus _bus;
  final String? _relayDeviceId;

  final _eventController = StreamController<TransportEvent>.broadcast();
  final Map<String, PeerDeviceInfo> _peerInfoRegistry = {};

  InProcessTransport({
    required this.deviceId,
    required this.deviceName,
    required MessageBus bus,
    String? relayDeviceId,
  })  : _bus = bus,
        _relayDeviceId = relayDeviceId {
    _bus.register(deviceId, _onMessage);
  }

  /// Register peer info so readPeerInfo can return it.
  void registerPeerInfo(PeerDeviceInfo info) {
    _peerInfoRegistry[info.deviceId] = info;
  }

  void _onMessage(String senderId, BleMessage message) {
    _eventController.add(TransportEvent(
      type: BleEventType.messageReceived,
      deviceId: senderId,
      message: message,
    ));
  }

  @override
  Stream<TransportEvent> get events => _eventController.stream;

  @override
  dynamic startScan() {
    // In simulation, "scanning" just means we know about other registered devices.
    // Emit discovered events for all registered devices on the bus.
    for (final peerId in _bus.registeredDeviceIds) {
      if (peerId != deviceId) {
        _eventController.add(TransportEvent(
          type: BleEventType.deviceDiscovered,
          deviceId: peerId,
          deviceName: peerId,
        ));
      }
    }
    return null;
  }

  @override
  Future<void> connectToPeer(String peerId) async {
    _eventController.add(TransportEvent(
      type: BleEventType.deviceConnected,
      deviceId: peerId,
    ));
  }

  @override
  Future<void> disconnect(String peerId) async {
    _eventController.add(TransportEvent(
      type: BleEventType.deviceDisconnected,
      deviceId: peerId,
    ));
  }

  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerId) async {
    return _peerInfoRegistry[peerId] ?? PeerDeviceInfo(
      deviceId: peerId,
      deviceName: peerId,
      deviceType: 'esp32_relay',
      lamportClock: 0,
    );
  }

  @override
  Future<void> sendMessage(String peerId, BleMessage message) async {
    // If relay is configured, route through it. Otherwise direct.
    final target = _relayDeviceId ?? peerId;
    await _bus.route(deviceId, target, message);
  }

  @override
  Future<void> dispose() async {
    _bus.unregister(deviceId);
    await _eventController.close();
  }
}
