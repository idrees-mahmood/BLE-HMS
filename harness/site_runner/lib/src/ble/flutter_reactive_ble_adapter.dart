// harness/site_runner/lib/src/ble/flutter_reactive_ble_adapter.dart
import 'dart:async';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';

import 'raw_ble_adapter.dart';

/// Real implementation of [RawBleAdapter] using
/// `flutter_reactive_ble`. UNVERIFIED in this codebase — must be
/// exercised against a real ESP32 to validate.
class FlutterReactiveBleAdapter implements RawBleAdapter {
  final FlutterReactiveBle _ble = FlutterReactiveBle();
  final Map<String, StreamSubscription<ConnectionStateUpdate>> _connSubs = {};
  final Map<String, StreamController<RawConnectionState>> _stateControllers = {};
  final Map<String, StreamController<List<int>>> _dataControllers = {};
  final Map<String, StreamSubscription<List<int>>> _notifSubs = {};

  StreamController<RawConnectionState> _stateOf(String id) =>
      _stateControllers.putIfAbsent(
        id,
        () => StreamController<RawConnectionState>.broadcast(),
      );

  StreamController<List<int>> _dataOf(String id) => _dataControllers.putIfAbsent(
        id,
        () => StreamController<List<int>>.broadcast(),
      );

  @override
  Stream<BleScanResult> startScan({required String serviceUuid}) {
    return _ble
        .scanForDevices(withServices: [Uuid.parse(serviceUuid)])
        .map((d) => BleScanResult(
              deviceId: d.id,
              deviceName: d.name.isEmpty ? null : d.name,
              rssi: d.rssi,
            ));
  }

  @override
  Future<void> connect({required String deviceId, int requestedMtu = 512}) async {
    final completer = Completer<void>();
    _connSubs[deviceId] = _ble
        .connectToDevice(
          id: deviceId,
          servicesWithCharacteristicsToDiscover: const {},
          connectionTimeout: const Duration(seconds: 30),
        )
        .listen((update) {
      switch (update.connectionState) {
        case DeviceConnectionState.connecting:
          _stateOf(deviceId).add(RawConnectionState.connecting);
        case DeviceConnectionState.connected:
          _stateOf(deviceId).add(RawConnectionState.connected);
          if (!completer.isCompleted) completer.complete();
        case DeviceConnectionState.disconnecting:
          break;
        case DeviceConnectionState.disconnected:
          _stateOf(deviceId).add(RawConnectionState.disconnected);
          if (!completer.isCompleted) {
            completer.completeError(StateError('disconnected during connect'));
          }
      }
    });
    await completer.future;
    // Negotiate MTU.
    try {
      await _ble.requestMtu(deviceId: deviceId, mtu: requestedMtu);
    } catch (_) {
      // MTU negotiation can fail on some platforms — non-fatal.
    }
    // Subscribe to data-transfer notifications.
    final char = QualifiedCharacteristic(
      serviceId: BleConstants.serviceUuid,
      characteristicId: BleConstants.dataTransferCharUuid,
      deviceId: deviceId,
    );
    _notifSubs[deviceId] = _ble
        .subscribeToCharacteristic(char)
        .listen(_dataOf(deviceId).add);
  }

  @override
  Future<void> disconnect({required String deviceId}) async {
    await _notifSubs.remove(deviceId)?.cancel();
    await _connSubs.remove(deviceId)?.cancel();
  }

  @override
  Stream<List<int>> subscribeToDataTransfer({required String deviceId}) =>
      _dataOf(deviceId).stream;

  @override
  Future<void> writeDataTransfer({
    required String deviceId,
    required List<int> bytes,
  }) async {
    final char = QualifiedCharacteristic(
      serviceId: BleConstants.serviceUuid,
      characteristicId: BleConstants.dataTransferCharUuid,
      deviceId: deviceId,
    );
    await _ble.writeCharacteristicWithResponse(char, value: bytes);
  }

  @override
  Stream<RawConnectionState> connectionStateOf(String deviceId) =>
      _stateOf(deviceId).stream;

  @override
  Future<void> dispose() async {
    for (final s in _notifSubs.values) {
      await s.cancel();
    }
    for (final s in _connSubs.values) {
      await s.cancel();
    }
    for (final c in _stateControllers.values) {
      await c.close();
    }
    for (final c in _dataControllers.values) {
      await c.close();
    }
  }
}
