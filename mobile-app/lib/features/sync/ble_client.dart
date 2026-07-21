// mobile-app/lib/features/sync/ble_client.dart
//
// Abstraction over BLEManager (production, in-process) and
// ProxyBleClient (harness, TCP-loopback to ble-proxy). Both expose
// the same surface; this interface lets SimPhoneNode hold either.
// Interface widened from the V1 draft to cover EVERY method TetherSession
// + SimPhoneNode actually call:
//   - startScan() — TetherSession.onAppForeground
//   - readDeviceInfo() — production app reads peer device info
// ProxyBleClient implements readDeviceInfo as `async => null` because the
// proxy transport does not expose device metadata.

library;

import 'dart:async';

import 'ble_manager.dart' show BleEvent, PeerDeviceInfo;
import 'message_handler.dart';

abstract interface class BleClient {
  Stream<BleEvent> get events;
  Future<void> connect(String deviceId);
  Future<void> disconnect(String deviceId);
  Future<void> sendMessage(String deviceId, BleMessage message);
  // Returns StreamSubscription<dynamic> so both BLEManager
  // (StreamSubscription<DiscoveredDevice>) and ProxyBleClient
  // (StreamSubscription<BleEvent>) satisfy the interface. Callers
  // only hold the subscription to keep the scan alive and to cancel
  // it — they never read the yielded values directly.
  StreamSubscription<dynamic> startScan();
  Future<PeerDeviceInfo?> readDeviceInfo(String deviceId);
  Future<void> dispose();
}
