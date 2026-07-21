import 'dart:async';

import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/ble_manager.dart'
    show BleEventType, PeerDeviceInfo;
import 'package:hms_offline/features/sync/json_framing.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

import '../ble/raw_ble_adapter.dart';

/// SyncTransport implementation that drives a BLE-central role over
/// any [RawBleAdapter]. The site runner spawns one of these per
/// simulated endpoint, each connected to its site's ESP32.
class RealBleTransport implements SyncTransport {
  final RawBleAdapter _adapter;
  final _messageHandler = const MessageHandler();
  final _eventController = StreamController<TransportEvent>.broadcast();
  final Map<String, List<int>> _rxBuffers = {};
  final Map<String, StreamSubscription<List<int>>> _dataSubs = {};
  final Map<String, StreamSubscription<RawConnectionState>> _stateSubs = {};
  final List<StreamSubscription<BleScanResult>> _scanSubs = [];
  final Map<String, PeerDeviceInfo> _knownPeers = {};

  RealBleTransport({required RawBleAdapter adapter}) : _adapter = adapter;

  @override
  Stream<TransportEvent> get events => _eventController.stream;

  @override
  dynamic startScan() {
    // Caller listens to the returned Stream; we surface advertisements
    // as deviceDiscovered events so VirtualPhone code paths line up.
    final sub = _adapter
        .startScan(serviceUuid: BleConstants.serviceUuid.toString())
        .listen((ad) {
      _eventController.add(TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: ad.deviceId,
        deviceName: ad.deviceName,
        rssi: ad.rssi,
      ));
    });
    _scanSubs.add(sub);
    return sub;
  }

  @override
  Future<void> connectToPeer(String peerId) async {
    final completer = Completer<void>();
    _stateSubs[peerId] = _adapter.connectionStateOf(peerId).listen((s) {
      switch (s) {
        case RawConnectionState.connected:
          if (!completer.isCompleted) completer.complete();
          _eventController.add(TransportEvent(
            type: BleEventType.deviceConnected,
            deviceId: peerId,
          ));
        case RawConnectionState.disconnected:
          _eventController.add(TransportEvent(
            type: BleEventType.deviceDisconnected,
            deviceId: peerId,
          ));
        case RawConnectionState.error:
          if (!completer.isCompleted) {
            completer
                .completeError(StateError('BLE error connecting to $peerId'));
          }
        case RawConnectionState.connecting:
          // No event surfaced; transitional.
          break;
      }
    });
    // Subscribe to data BEFORE connect resolves so we don't miss the
    // first frame.
    _dataSubs[peerId] = _adapter
        .subscribeToDataTransfer(deviceId: peerId)
        .listen((frame) => _onFrame(peerId, frame));
    await _adapter.connect(deviceId: peerId);
    await completer.future;
  }

  void _onFrame(String peerId, List<int> bytes) {
    final buf = _rxBuffers.putIfAbsent(peerId, () => <int>[]);
    buf.addAll(bytes);
    while (true) {
      final frame = findFirstJsonObject(buf);
      if (frame == null) break;
      if (frame.start > 0) {
        // Discard pre-`{` garbage (matches the framing recovery logic
        // shipped in mobile-app's BLEManager).
        buf.removeRange(0, frame.start);
        final adjusted = findFirstJsonObject(buf);
        if (adjusted == null) return;
        _consumeFrame(peerId, buf, adjusted);
        continue;
      }
      _consumeFrame(peerId, buf, frame);
    }
  }

  void _consumeFrame(String peerId, List<int> buf, JsonObjectFrame frame) {
    final messageBytes = buf.sublist(frame.start, frame.end);
    buf.removeRange(0, frame.end);
    try {
      final msg = _messageHandler.decode(messageBytes);
      _eventController.add(TransportEvent(
        type: BleEventType.messageReceived,
        deviceId: peerId,
        message: msg,
      ));
    } catch (e) {
      _eventController.add(TransportEvent(
        type: BleEventType.error,
        deviceId: peerId,
        errorMessage: 'Decode failed: $e',
      ));
    }
  }

  @override
  Future<void> disconnect(String peerId) async {
    await _adapter.disconnect(deviceId: peerId);
    await _dataSubs.remove(peerId)?.cancel();
    await _stateSubs.remove(peerId)?.cancel();
    _rxBuffers.remove(peerId);
  }

  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerId) async {
    // Per the post-Step-7 sync_engine simplification, callers no longer
    // require this — they short-circuit the read and assume relay. We
    // honour the contract by returning a synthetic answer or the
    // cached one if `registerPeerInfo` was called.
    return _knownPeers[peerId] ??
        const PeerDeviceInfo(
          deviceId: '',
          deviceName: 'ESP32 (assumed)',
          deviceType: 'esp32_relay',
          lamportClock: 0,
        );
  }

  /// Allows callers to seed peer info (e.g. from the YAML config or
  /// from advertisement metadata) so [readPeerInfo] returns useful
  /// data.
  void registerPeerInfo(PeerDeviceInfo info) {
    _knownPeers[info.deviceId] = info;
  }

  @override
  Future<void> sendMessage(String peerId, BleMessage message) async {
    final bytes = _messageHandler.encode(message);
    const mtu = AppConstants.bleMessageMtu;
    for (var offset = 0; offset < bytes.length; offset += mtu) {
      final end = (offset + mtu < bytes.length) ? offset + mtu : bytes.length;
      await _adapter.writeDataTransfer(
        deviceId: peerId,
        bytes: bytes.sublist(offset, end),
      );
    }
  }

  @override
  Future<void> dispose() async {
    for (final sub in _scanSubs) {
      await sub.cancel();
    }
    _scanSubs.clear();
    for (final sub in _dataSubs.values) {
      await sub.cancel();
    }
    for (final sub in _stateSubs.values) {
      await sub.cancel();
    }
    await _adapter.dispose();
    await _eventController.close();
  }
}
