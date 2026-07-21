/// Minimal abstraction over the BLE-central-role operations the site
/// runner needs. Lets RealBleTransport be unit-tested against a mock
/// without dragging the flutter_reactive_ble plugin into pure-Dart
/// test contexts.
///
/// The real implementation [FlutterReactiveBleAdapter] wraps
/// `flutter_reactive_ble`. The mock implementation
/// [MockBleAdapter] is a controllable in-memory fake.
abstract class RawBleAdapter {
  /// Begin scanning. Emits [BleScanResult] for every advertised peer
  /// matching [serviceUuid]. Caller is responsible for stopping.
  Stream<BleScanResult> startScan({required String serviceUuid});

  /// Connect to [deviceId]. Negotiates MTU. Resolves when the
  /// connection is "ready for I/O" (services discovered, MTU
  /// negotiated). Throws if it fails.
  Future<void> connect({required String deviceId, int requestedMtu = 512});

  /// Disconnect from [deviceId]. Idempotent.
  Future<void> disconnect({required String deviceId});

  /// Subscribe to notifications on the data-transfer characteristic.
  /// Each notification arrives as a list of bytes (one BLE frame).
  Stream<List<int>> subscribeToDataTransfer({required String deviceId});

  /// Write to the data-transfer characteristic. Caller chunks at MTU
  /// boundaries.
  Future<void> writeDataTransfer({
    required String deviceId,
    required List<int> bytes,
  });

  /// Stream of high-level connection-state changes: connected,
  /// disconnected, error.
  Stream<RawConnectionState> connectionStateOf(String deviceId);

  /// Release all resources.
  Future<void> dispose();
}

/// Shape of a single advertisement we care about.
class BleScanResult {
  final String deviceId;
  final String? deviceName;
  final int rssi;
  const BleScanResult({
    required this.deviceId,
    required this.deviceName,
    required this.rssi,
  });
}

enum RawConnectionState { connecting, connected, disconnected, error }
