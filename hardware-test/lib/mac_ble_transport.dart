// lib/mac_ble_transport.dart
//
// A [SyncTransport] implementation backed by the `universal_ble` package,
// allowing virtual phones running in this macOS harness to connect to a
// real ESP32 relay over the Mac's Bluetooth hardware.
//
// Isolated in a separate Flutter project so the `universal_ble` pod never
// ships to iOS — shipping both this and `flutter_reactive_ble` on iOS
// causes a native CoreBluetooth double-initialisation crash.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:universal_ble/universal_ble.dart';

/// Singleton hub that wraps the global [UniversalBle] APIs and multiplexes
/// scans, connection-state callbacks and notifications across the set of
/// active [MacBleTransport] instances that share a single Mac BLE stack.
class _MacBleHub {
  _MacBleHub._();
  static final _MacBleHub instance = _MacBleHub._();

  bool _bootstrapped = false;
  final Map<String, _MacBleHubPeer> _peers = {};
  final StreamController<BleDevice> _scanController =
      StreamController<BleDevice>.broadcast();

  Stream<BleDevice> get scanStream => _scanController.stream;

  void _bootstrap() {
    if (_bootstrapped) return;
    _bootstrapped = true;

    UniversalBle.onScanResult = (BleDevice device) {
      if (!_scanController.isClosed) {
        _scanController.add(device);
      }
    };

    UniversalBle.onConnectionChange = (String deviceId,
        bool isConnected, String? error) {
      final peer = _peers[deviceId];
      peer?._onConnectionChange(isConnected, error);
    };

    UniversalBle.onValueChange = (String deviceId, String characteristicId,
        List<int> value) {
      final peer = _peers[deviceId];
      peer?._onValueReceived(characteristicId, value);
    };
  }

  Future<void> startScan({String? serviceUuid}) async {
    _bootstrap();
    final filter = serviceUuid != null
        ? ScanFilter(withServices: [serviceUuid])
        : null;
    await UniversalBle.startScan(scanFilter: filter);
  }

  Future<void> stopScan() async {
    await UniversalBle.stopScan();
  }

  _MacBleHubPeer peer(String deviceId) {
    _bootstrap();
    return _peers.putIfAbsent(deviceId, () => _MacBleHubPeer(deviceId));
  }
}

/// Per-peer multiplexer. Multiple [MacBleTransport] instances may listen
/// to the same physical BLE connection (e.g. 3 virtual phones talking to
/// one ESP32) — this hub peer broadcasts connection and value events to
/// all subscribers.
class _MacBleHubPeer {
  _MacBleHubPeer(this.deviceId);

  final String deviceId;
  final StreamController<_PeerConnectionEvent> _connectionController =
      StreamController<_PeerConnectionEvent>.broadcast();
  final StreamController<_PeerValueEvent> _valueController =
      StreamController<_PeerValueEvent>.broadcast();

  Stream<_PeerConnectionEvent> get connectionEvents =>
      _connectionController.stream;
  Stream<_PeerValueEvent> get valueEvents => _valueController.stream;

  int _refCount = 0;
  bool _servicesDiscovered = false;

  Future<void> ensureConnected() async {
    _refCount++;
    if (_refCount == 1) {
      try {
        await UniversalBle.connect(deviceId);
        // Discover services so subsequent read/write/notify calls work.
        await UniversalBle.discoverServices(deviceId);
        _servicesDiscovered = true;
      } catch (e) {
        _connectionController.add(_PeerConnectionEvent(false, e.toString()));
        rethrow;
      }
    } else {
      // Subsequent subscribers wait until the first one completes discovery.
      while (!_servicesDiscovered) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  }

  Future<void> releaseConnection() async {
    _refCount = _refCount > 0 ? _refCount - 1 : 0;
    if (_refCount == 0) {
      _servicesDiscovered = false;
      try {
        await UniversalBle.disconnect(deviceId);
      } catch (_) {
        // Ignore — we may already be disconnected.
      }
    }
  }

  void _onConnectionChange(bool isConnected, String? error) {
    _connectionController.add(_PeerConnectionEvent(isConnected, error));
  }

  void _onValueReceived(String characteristicId, List<int> value) {
    _valueController.add(_PeerValueEvent(characteristicId, value));
  }
}

class _PeerConnectionEvent {
  _PeerConnectionEvent(this.isConnected, this.error);
  final bool isConnected;
  final String? error;
}

class _PeerValueEvent {
  _PeerValueEvent(this.characteristicId, this.value);
  final String characteristicId;
  final List<int> value;
}

/// A [SyncTransport] that uses the Mac's BLE hardware (via `universal_ble`)
/// to connect one virtual phone to a real peripheral.
class MacBleTransport implements SyncTransport {
  MacBleTransport({
    required this.localDeviceId,
    required this.localDeviceName,
    required this.targetDeviceId,
  });

  /// The virtual phone's identity — purely logical, never transmitted as
  /// a BLE address.
  final String localDeviceId;
  final String localDeviceName;

  /// The platform BLE address of the ESP32 we want to talk to.
  final String targetDeviceId;

  final _eventController = StreamController<TransportEvent>.broadcast();
  final MessageHandler _messageHandler = const MessageHandler();
  final List<int> _rxBuffer = [];

  StreamSubscription<BleDevice>? _scanSubscription;
  StreamSubscription<_PeerConnectionEvent>? _connectionSub;
  StreamSubscription<_PeerValueEvent>? _valueSub;
  bool _subscribedToData = false;

  static const String _serviceUuid = 'a1b2c3d4-e5f6-7890-abcd-ef1234567890';
  static const String _deviceInfoChar = 'a1b2c3d4-e5f6-7890-abcd-ef1234567891';
  static const String _dataTransferChar =
      'a1b2c3d4-e5f6-7890-abcd-ef1234567892';

  @override
  Stream<TransportEvent> get events => _eventController.stream;

  @override
  dynamic startScan() {
    _MacBleHub.instance.startScan(serviceUuid: _serviceUuid);
    _scanSubscription = _MacBleHub.instance.scanStream.listen((device) {
      _eventController.add(TransportEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: device.deviceId,
        deviceName: device.name,
      ));
    });
    return _scanSubscription;
  }

  @override
  Future<void> connectToPeer(String peerId) async {
    if (peerId != targetDeviceId) {
      throw StateError(
        'MacBleTransport can only connect to $targetDeviceId, got $peerId',
      );
    }

    final hubPeer = _MacBleHub.instance.peer(targetDeviceId);

    _connectionSub ??= hubPeer.connectionEvents.listen((event) async {
      if (event.isConnected) {
        if (!_subscribedToData) {
          try {
            await UniversalBle.setNotifiable(
              targetDeviceId,
              _serviceUuid,
              _dataTransferChar,
              BleInputProperty.notification,
            );
            _subscribedToData = true;
          } catch (e) {
            _eventController.add(TransportEvent(
              type: BleEventType.error,
              deviceId: targetDeviceId,
              errorMessage: 'Failed to subscribe to notifications: $e',
            ));
          }
        }
        _eventController.add(TransportEvent(
          type: BleEventType.deviceConnected,
          deviceId: targetDeviceId,
        ));
      } else {
        _subscribedToData = false;
        _eventController.add(TransportEvent(
          type: BleEventType.deviceDisconnected,
          deviceId: targetDeviceId,
          errorMessage: event.error,
        ));
      }
    });

    _valueSub ??= hubPeer.valueEvents.listen(_onBleValue);

    await hubPeer.ensureConnected();
  }

  void _onBleValue(_PeerValueEvent event) {
    if (event.characteristicId.toLowerCase() !=
        _dataTransferChar.toLowerCase()) {
      return;
    }

    _rxBuffer.addAll(event.value);
    _tryExtractMessage();
  }

  /// Extract as many complete top-level JSON messages as possible from
  /// the RX buffer. The ESP32 can send multiple messages back-to-back
  /// (e.g. an ACK followed immediately by queued data_updates) within
  /// the same notification stream — a naive decode-the-whole-buffer
  /// approach fails because there's no JSON document boundary between
  /// them. Brace-depth tracking finds each `{...}` boundary explicitly.
  void _tryExtractMessage() {
    while (true) {
      final end = _findJsonObjectEnd(_rxBuffer);
      if (end < 0) break;

      final messageBytes = _rxBuffer.sublist(0, end);
      _rxBuffer.removeRange(0, end);
      try {
        final message = _messageHandler.decode(messageBytes);
        _eventController.add(TransportEvent(
          type: BleEventType.messageReceived,
          deviceId: targetDeviceId,
          message: message,
        ));
      } catch (e) {
        _eventController.add(TransportEvent(
          type: BleEventType.error,
          deviceId: targetDeviceId,
          errorMessage: 'Decode error after boundary: $e',
        ));
      }
    }

    // Safety net: if the buffer grows without ever closing, reset.
    if (_rxBuffer.length > 16384) {
      _eventController.add(TransportEvent(
        type: BleEventType.error,
        deviceId: targetDeviceId,
        errorMessage: 'RX buffer overflow — resetting',
      ));
      _rxBuffer.clear();
    }
  }

  /// Return the index one past the end of the first complete top-level
  /// JSON object in [bytes], or -1 if no complete object is present.
  /// Respects string literals and escape sequences.
  static int _findJsonObjectEnd(List<int> bytes) {
    var depth = 0;
    var inString = false;
    var escape = false;
    var started = false;
    for (var i = 0; i < bytes.length; i++) {
      final b = bytes[i];
      if (escape) {
        escape = false;
        continue;
      }
      if (inString) {
        if (b == 0x5C) {
          escape = true;
        } else if (b == 0x22) {
          inString = false;
        }
        continue;
      }
      if (b == 0x22) {
        inString = true;
      } else if (b == 0x7B) {
        depth++;
        started = true;
      } else if (b == 0x7D) {
        depth--;
        if (started && depth == 0) return i + 1;
      }
    }
    return -1;
  }

  @override
  Future<void> disconnect(String peerId) async {
    if (peerId != targetDeviceId) return;
    final hubPeer = _MacBleHub.instance.peer(targetDeviceId);
    await hubPeer.releaseConnection();
  }

  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerId) async {
    if (peerId != targetDeviceId) {
      throw StateError('Unknown peer $peerId');
    }

    // Retry up to 3 times with a 500ms delay in case the characteristic
    // isn't ready yet (matches the retry logic in production BleTransport).
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final bytes = await UniversalBle.readValue(
          targetDeviceId,
          _serviceUuid,
          _deviceInfoChar,
        );
        if (bytes.isEmpty) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        final trimmed = bytes.where((b) => b != 0).toList();
        if (trimmed.isEmpty || trimmed.first != 0x7B /* '{' */) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }
        final decoded = utf8.decode(trimmed, allowMalformed: true);
        final json = jsonDecode(decoded) as Map<String, dynamic>;
        return PeerDeviceInfo.fromJson(json);
      } catch (_) {
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    // Assume ESP32 relay if we can't resolve properly — we did connect to
    // something advertising our service UUID.
    return PeerDeviceInfo(
      deviceId: targetDeviceId,
      deviceName: 'ESP32 (unknown)',
      deviceType: BleConstants.deviceTypeEsp32Relay,
      lamportClock: 0,
    );
  }

  @override
  Future<void> sendMessage(String peerId, BleMessage message) async {
    if (peerId != targetDeviceId) {
      throw StateError('Cannot send to $peerId via this transport');
    }

    final payload = _messageHandler.encode(message);
    final mtu = AppConstants.bleMessageMtu;

    // Chunk the payload so it fits under the negotiated ATT MTU.
    for (var offset = 0; offset < payload.length; offset += mtu) {
      final end =
          offset + mtu < payload.length ? offset + mtu : payload.length;
      final chunk = Uint8List.fromList(payload.sublist(offset, end));
      await UniversalBle.writeValue(
        targetDeviceId,
        _serviceUuid,
        _dataTransferChar,
        chunk,
        BleOutputProperty.withResponse,
      );
      // Pace writes — matches the ESP32's 20ms notification delay and
      // keeps packet loss low on tightly-paced links.
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  @override
  Future<void> dispose() async {
    await _scanSubscription?.cancel();
    await _connectionSub?.cancel();
    await _valueSub?.cancel();
    await _eventController.close();
    await _MacBleHub.instance.peer(targetDeviceId).releaseConnection();
  }
}
