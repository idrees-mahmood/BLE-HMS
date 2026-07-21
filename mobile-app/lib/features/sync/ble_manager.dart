import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/transport/frame_codec.dart';
import 'package:hms_offline/features/sync/transport/serial_task_queue.dart';

import 'ble_client.dart';
import 'message_handler.dart';

enum BleEventType {
  deviceDiscovered,
  deviceConnected,
  deviceDisconnected,
  messageReceived,
  error,
}

class BleEvent {
  final BleEventType type;
  final String? deviceId;
  final String? deviceName;
  final BleMessage? message;
  final String? errorMessage;

  /// Signal strength of the discovered device, in dBm. Only populated for
  /// `deviceDiscovered` events. Higher (closer to zero) means stronger.
  final int? rssi;

  const BleEvent({
    required this.type,
    this.deviceId,
    this.deviceName,
    this.message,
    this.errorMessage,
    this.rssi,
  });
}

class PeerDeviceInfo {
  final String deviceId;
  final String deviceName;
  final String deviceType;
  final int lamportClock;

  const PeerDeviceInfo({
    required this.deviceId,
    required this.deviceName,
    required this.deviceType,
    required this.lamportClock,
  });

  factory PeerDeviceInfo.fromJson(Map<String, dynamic> json) => PeerDeviceInfo(
        deviceId: json['deviceId'] as String,
        deviceName: json['deviceName'] as String,
        deviceType: json['deviceType'] as String,
        lamportClock: json['lamportClock'] as int,
      );
}

class BLEManager implements BleClient {
  final FlutterReactiveBle _ble = FlutterReactiveBle();
  final MessageHandler _messageHandler;

  /// Serializes characteristic writes per device. Concurrent
  /// `writeCharacteristicWithResponse` calls to one connection flood the
  /// Android GATT stack and trigger status-22
  /// (`GATT_CONN_TERMINATE_LOCAL_HOST`) teardowns during heavy
  /// reconciliation; this keeps ≤1 message's writes in flight per device.
  final SerialTaskQueue _writeQueue = SerialTaskQueue();

  final _eventController = StreamController<BleEvent>.broadcast();
  @override
  Stream<BleEvent> get events => _eventController.stream;

  /// Test-only hook for unit tests that need to inject synthetic
  /// BleEvents into the manager's event stream without standing up a
  /// real BLE adapter. Production code MUST NOT use this.
  @visibleForTesting
  StreamController<BleEvent> get eventsControllerForTesting => _eventController;

  final Map<String, StreamSubscription<ConnectionStateUpdate>>
      _connectionSubscriptions = {};
  final Map<String, StreamSubscription<List<int>>> _notificationSubscriptions =
      {};

  /// Devices we have already processed a `connected` event for in the
  /// current connection cycle. Cleared on `disconnected` or `disconnect()`.
  /// flutter_reactive_ble can emit `connected` more than once per
  /// connection (around MTU/service-discovery transitions); without this
  /// guard we'd subscribe to notifications repeatedly, duplicating every
  /// inbound chunk and breaking JSON boundary detection.
  final Set<String> _connectedDevices = {};

  /// Per-connection framed reassembler. The ESP32 chunks each length-prefixed
  /// frame over multiple BLE notifications (512-byte MTU); the reassembler
  /// accumulates chunks, validates the frame (magic + len + CRC), and emits
  /// each complete payload — resyncing past a lost/corrupt chunk rather than
  /// desyncing the framed stream.
  final Map<String, FrameReassembler> _rxReassemblers = {};

  BLEManager(this._messageHandler);

  @override
  StreamSubscription<DiscoveredDevice> startScan() {
    return _ble.scanForDevices(
      withServices: [BleConstants.serviceUuid],
      scanMode: ScanMode.balanced,
    ).listen(
      (device) => _eventController.add(
        BleEvent(
          type: BleEventType.deviceDiscovered,
          deviceId: device.id,
          deviceName: device.name,
          rssi: device.rssi,
        ),
      ),
      onError: (e) => _eventController.add(
        BleEvent(
          type: BleEventType.error,
          errorMessage: e.toString(),
        ),
      ),
    );
  }

  @override
  Future<void> connect(String deviceId) async {
    // Idempotency: if a connection subscription is already active for this
    // device, don't start another. Repeated taps on the Sync button or
    // duplicate dispatches in the bloc would otherwise stack subscriptions.
    if (_connectionSubscriptions.containsKey(deviceId)) {
      debugPrint(
        '[BLE] connect($deviceId) — subscription already active, skip',
      );
      return;
    }

    debugPrint('[BLE] connect($deviceId) — starting (30s timeout)');
    final subscription = _ble
        .connectToDevice(
      id: deviceId,
      connectionTimeout: const Duration(seconds: 30),
    )
        .listen(
      (state) async {
        debugPrint('[BLE] connection state → ${state.connectionState} '
            '(failure=${state.failure})');
        if (state.connectionState == DeviceConnectionState.connected) {
          // flutter_reactive_ble can emit `connected` more than once per
          // connection (e.g. after MTU negotiation or service discovery
          // completes). Process only the first; subsequent duplicates
          // would otherwise re-subscribe and create parallel pipelines.
          if (_connectedDevices.contains(deviceId)) {
            debugPrint(
              '[BLE]   redundant connected event for $deviceId, ignoring',
            );
            return;
          }
          _connectedDevices.add(deviceId);

          // Android defaults to a 23-byte ATT MTU until the client
          // explicitly negotiates. Without this, any write larger than
          // ~20 bytes fails with GATT_INSUF_RESOURCE (0x11). iOS
          // auto-negotiates, so requestMtu is a no-op there.
          await _negotiateMtu(deviceId);
          _subscribeToNotifications(deviceId);
          _eventController.add(
            BleEvent(
              type: BleEventType.deviceConnected,
              deviceId: deviceId,
            ),
          );
        } else if (state.connectionState ==
            DeviceConnectionState.disconnected) {
          _connectedDevices.remove(deviceId);
          _rxReassemblers.remove(deviceId);
          _eventController.add(
            BleEvent(
              type: BleEventType.deviceDisconnected,
              deviceId: deviceId,
            ),
          );
          _notificationSubscriptions.remove(deviceId)?.cancel();
          _connectionSubscriptions.remove(deviceId)?.cancel();
        }
      },
      onError: (e) {
        _eventController.add(
          BleEvent(
            type: BleEventType.error,
            deviceId: deviceId,
            errorMessage: e.toString(),
          ),
        );
      },
    );

    _connectionSubscriptions[deviceId] = subscription;
  }

  Future<void> _negotiateMtu(String deviceId) async {
    try {
      final mtu = await _ble.requestMtu(deviceId: deviceId, mtu: 512);
      debugPrint('[BLE] MTU negotiated for $deviceId: $mtu bytes');
      if (mtu - 3 < AppConstants.bleMessageMtu) {
        debugPrint(
          '[BLE] WARNING negotiated MTU $mtu is smaller than configured '
          'chunk size ${AppConstants.bleMessageMtu}. Large writes may '
          'still fail with GATT_INSUF_RESOURCE.',
        );
      }
    } catch (e) {
      debugPrint(
        '[BLE] MTU negotiation failed for $deviceId: $e. '
        'Continuing with platform default — writes may fail on Android.',
      );
    }
  }

  @override
  Future<void> disconnect(String deviceId) async {
    _connectedDevices.remove(deviceId);
    _rxReassemblers.remove(deviceId);
    await _notificationSubscriptions.remove(deviceId)?.cancel();
    await _connectionSubscriptions.remove(deviceId)?.cancel();
  }

  @override
  Future<PeerDeviceInfo?> readDeviceInfo(String deviceId) async {
    final characteristic = QualifiedCharacteristic(
      serviceId: BleConstants.serviceUuid,
      characteristicId: BleConstants.deviceInfoCharUuid,
      deviceId: deviceId,
    );

    debugPrint('[BLE] readDeviceInfo($deviceId) — starting...');

    // iOS BLE sometimes returns cached/partial/garbage data on the first
    // read after connection. Retry up to 3 times, strip null terminators,
    // and validate that the payload at least looks like JSON.
    List<int>? lastBytes;
    Object? lastError;
    for (var attempt = 1; attempt <= 3; attempt++) {
      try {
        final bytes = await _ble.readCharacteristic(characteristic);
        lastBytes = bytes;
        debugPrint(
          '[BLE] readDeviceInfo attempt $attempt: got ${bytes.length} bytes: '
          '${bytes.take(60).toList()}',
        );

        // Strip null terminators (NimBLE often appends one) and any
        // stray non-printable prefix bytes.
        final trimmed = bytes.where((b) => b != 0).toList();
        if (trimmed.isEmpty) {
          debugPrint(
              '[BLE]   attempt $attempt: empty after trimming, retrying');
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }

        // JSON must start with '{'. If not, something else is in the
        // buffer — skip and retry.
        if (trimmed.first != 0x7B) {
          debugPrint(
            '[BLE]   attempt $attempt: first byte is 0x${trimmed.first.toRadixString(16)} '
            '(expected 0x7B "{"), retrying',
          );
          await Future<void>.delayed(const Duration(milliseconds: 500));
          continue;
        }

        final decoded = utf8.decode(trimmed, allowMalformed: true);
        debugPrint('[BLE]   attempt $attempt: decoded string: $decoded');
        final json = jsonDecode(decoded) as Map<String, dynamic>;
        final info = PeerDeviceInfo.fromJson(json);
        debugPrint(
          '[BLE] readDeviceInfo OK: ${info.deviceName} '
          '(type=${info.deviceType}, clock=${info.lamportClock})',
        );
        return info;
      } catch (e) {
        lastError = e;
        debugPrint('[BLE]   attempt $attempt: decode/parse failed: $e');
        await Future<void>.delayed(const Duration(milliseconds: 500));
      }
    }

    debugPrint(
      '[BLE] readDeviceInfo: all 3 attempts failed. '
      'lastBytes=$lastBytes lastError=$lastError. '
      'Falling back to ESP32 relay assumption.',
    );
    // If the device was advertising our service UUID and accepted a
    // connection, it's almost certainly an ESP32 relay — assume that
    // rather than crashing the sync.
    return PeerDeviceInfo(
      deviceId: deviceId,
      deviceName: 'Unknown ESP32',
      deviceType: BleConstants.deviceTypeEsp32Relay,
      lamportClock: 0,
    );
  }

  @override
  Future<void> sendMessage(String deviceId, BleMessage message) async {
    final characteristic = QualifiedCharacteristic(
      serviceId: BleConstants.serviceUuid,
      characteristicId: BleConstants.dataTransferCharUuid,
      deviceId: deviceId,
    );

    final bytes = _messageHandler.encode(message);
    if (bytes.length > kFrameMaxPayload) {
      debugPrint('[BLE] sendMessage ${message.messageType} ${bytes.length}B '
          'exceeds kFrameMaxPayload ($kFrameMaxPayload) — dropping');
      return;
    }
    // Frame the message (8-byte header + payload) and chunk the FRAMED bytes;
    // the ESP length-frames, CRC-checks, and resynchronises.
    final framed = encodeFrame(bytes);
    final chunks = (framed.length + AppConstants.bleMessageMtu - 1) ~/
        AppConstants.bleMessageMtu;
    debugPrint(
      '[BLE] sendMessage(${message.messageType}, id=${message.messageId}) '
      '→ $deviceId: ${framed.length} framed bytes in $chunks chunk(s)',
    );
    // Serialize this message's chunk writes against every other write to
    // the same device. Overlapping writeCharacteristicWithResponse calls
    // collapse the GATT connection (status 22) under heavy reconciliation;
    // serialized, a large sync merely takes longer.
    await _writeQueue.run(deviceId, () async {
      for (var offset = 0;
          offset < framed.length;
          offset += AppConstants.bleMessageMtu) {
        final end = min(offset + AppConstants.bleMessageMtu, framed.length);
        await _ble.writeCharacteristicWithResponse(
          characteristic,
          value: framed.sublist(offset, end),
        );
      }
    });
    debugPrint('[BLE]   sendMessage done');
  }

  void _subscribeToNotifications(String deviceId) {
    // Defense-in-depth: cancel any prior subscription before installing
    // a new one. Without this, overwriting the map entry leaks the old
    // listener — it stays subscribed and concurrently writes into the
    // shared rx buffer, scrambling JSON parsing.
    _notificationSubscriptions.remove(deviceId)?.cancel();
    _rxReassemblers[deviceId] = FrameReassembler();

    final characteristic = QualifiedCharacteristic(
      serviceId: BleConstants.serviceUuid,
      characteristicId: BleConstants.dataTransferCharUuid,
      deviceId: deviceId,
    );

    _notificationSubscriptions[deviceId] =
        _ble.subscribeToCharacteristic(characteristic).listen(
      (bytes) {
        // The ESP32 sends back-to-back length-prefixed frames (e.g. an ACK
        // then queued data_updates), chunked across notifications. The
        // reassembler accumulates chunks and emits each complete payload,
        // resyncing past any lost or corrupt chunk —
        // it self-bounds, so the old 16 KB overflow net is gone.
        final r =
            _rxReassemblers.putIfAbsent(deviceId, () => FrameReassembler());
        final payloads = r.feed(bytes);
        debugPrint('[BLE] notify($deviceId): chunk=${bytes.length}B '
            '→ ${payloads.length} message(s)');
        for (final payload in payloads) {
          try {
            final message = _messageHandler.decode(payload);
            debugPrint('[BLE]   → decoded ${message.messageType} '
                '(id=${message.messageId}, ${payload.length}B)');
            _eventController.add(
              BleEvent(
                type: BleEventType.messageReceived,
                deviceId: deviceId,
                message: message,
              ),
            );
          } catch (e) {
            debugPrint('[BLE]   → decode FAILED: $e');
            _eventController.add(
              BleEvent(
                type: BleEventType.error,
                deviceId: deviceId,
                errorMessage: 'Decode error: $e',
              ),
            );
          }
        }
      },
      onError: (e) {
        _eventController.add(
          BleEvent(
            type: BleEventType.error,
            deviceId: deviceId,
            errorMessage: e.toString(),
          ),
        );
      },
    );
  }

  @override
  Future<void> dispose() async {
    for (final sub in _notificationSubscriptions.values) {
      await sub.cancel();
    }
    _notificationSubscriptions.clear();

    for (final sub in _connectionSubscriptions.values) {
      await sub.cancel();
    }
    _connectionSubscriptions.clear();
    _rxReassemblers.clear();
    _connectedDevices.clear();

    await _eventController.close();
  }
}
