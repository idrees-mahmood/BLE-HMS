import 'dart:async';

import 'raw_ble_adapter.dart';

/// In-memory controllable fake of [RawBleAdapter] for unit tests.
///
/// Behaviours:
///   - [addAdvertisement] queues an entry that [startScan] will emit.
///   - [connect] transitions through connecting → connected after one
///     microtask. [disconnect] transitions to disconnected.
///   - [writeDataTransfer] echoes back through the data-transfer
///     subscription (loopback). Override via [onWrite] for richer
///     scenarios (drop, latency, custom reply).
///   - [onRead] is invoked whenever a device receives data via the
///     data-transfer characteristic stream — i.e. every time the
///     adapter would publish bytes to a subscriber. Phase 6's
///     fault-injection actions use this hook to drop / delay inbound
///     traffic at the in-memory adapter layer.
class MockBleAdapter implements RawBleAdapter {
  final _scanController = StreamController<BleScanResult>.broadcast();
  final _stateControllers = <String, StreamController<RawConnectionState>>{};
  final _dataControllers = <String, StreamController<List<int>>>{};
  final _ads = <BleScanResult>[];

  /// Optional hook: customise how a write is processed. Default is
  /// loopback (echo back through the data-transfer stream).
  void Function(String deviceId, List<int> bytes)? onWrite;

  /// Optional hook: observe / intercept inbound bytes that the adapter
  /// is about to publish on a device's data-transfer stream. Fired
  /// from [_dataOf]'s underlying controller every time bytes are
  /// added — both from the default loopback path and from any path
  /// that uses `_dataOf(...).add(...)` directly. Returning is
  /// observation-only; the bytes still flow to subscribers.
  void Function(String deviceId, List<int> bytes)? onRead;

  void addAdvertisement(BleScanResult ad) => _ads.add(ad);

  StreamController<RawConnectionState> _stateOf(String id) =>
      _stateControllers.putIfAbsent(
        id,
        () => StreamController<RawConnectionState>.broadcast(),
      );

  StreamController<List<int>> _dataOf(String id) => _dataControllers.putIfAbsent(
        id,
        () => StreamController<List<int>>.broadcast(),
      );

  /// Publish [bytes] on [deviceId]'s data-transfer stream and fire the
  /// [onRead] hook (if set). Centralised so every inbound delivery
  /// path observes the same hook.
  void _deliver(String deviceId, List<int> bytes) {
    _dataOf(deviceId).add(bytes);
    onRead?.call(deviceId, bytes);
  }

  @override
  Stream<BleScanResult> startScan({required String serviceUuid}) {
    // Replay pre-configured ads on subscribe.
    Future<void>.microtask(() {
      for (final a in _ads) {
        _scanController.add(a);
      }
    });
    return _scanController.stream;
  }

  @override
  Future<void> connect({required String deviceId, int requestedMtu = 512}) async {
    _stateOf(deviceId).add(RawConnectionState.connecting);
    await Future<void>.microtask(() {});
    _stateOf(deviceId).add(RawConnectionState.connected);
  }

  @override
  Future<void> disconnect({required String deviceId}) async {
    _stateOf(deviceId).add(RawConnectionState.disconnected);
  }

  @override
  Stream<List<int>> subscribeToDataTransfer({required String deviceId}) {
    return _dataOf(deviceId).stream;
  }

  @override
  Future<void> writeDataTransfer({
    required String deviceId,
    required List<int> bytes,
  }) async {
    final hook = onWrite;
    if (hook != null) {
      hook(deviceId, bytes);
      return;
    }
    // Default: loopback.
    _deliver(deviceId, bytes);
  }

  @override
  Stream<RawConnectionState> connectionStateOf(String deviceId) =>
      _stateOf(deviceId).stream;

  @override
  Future<void> dispose() async {
    await _scanController.close();
    for (final c in _stateControllers.values) {
      await c.close();
    }
    for (final c in _dataControllers.values) {
      await c.close();
    }
  }
}
