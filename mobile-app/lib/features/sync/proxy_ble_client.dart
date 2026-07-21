// mobile-app/lib/features/sync/proxy_ble_client.dart
//
// TCP-loopback BLE client that talks to the Swift ble-proxy. Drop-in
// replacement for BLEManager when the supervisor spawns a worker with
// --proxy-port=<n>. Production mobile-app keeps using BLEManager
// directly (no proxy).

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';

import 'ble_client.dart';
import 'ble_manager.dart' show BleEvent, BleEventType, PeerDeviceInfo;
import 'message_handler.dart'; // BleMessage + MessageHandler.encode/decode
import 'transport/frame_codec.dart'; // encodeFrame + FrameReassembler + kFrameHeaderLen
import 'proxy_ipc_codec.dart';
import 'proxy_ipc_messages.dart';

class ProxyBleClient implements BleClient {
  final int proxyPort;
  final String phoneUid;
  final MessageHandler _messageHandler;
  late final Socket _socket;
  final StreamController<BleEvent> _eventCtrl =
      StreamController<BleEvent>.broadcast();
  final Completer<void> _ready = Completer<void>();
  final Map<String, Completer<void>> _connectWaiters = {};
  bool _disposed = false;
  bool _socketInitialized = false;
  StreamSubscription<ProxyIpcMessage>? _inboundSub;

  ProxyBleClient({
    required this.proxyPort,
    required this.phoneUid,
    MessageHandler? messageHandler,
  }) : _messageHandler = messageHandler ?? const MessageHandler();

  @override
  Stream<BleEvent> get events => _eventCtrl.stream;

  /// Connects to the proxy, sends Hello, returns when HelloAck arrives.
  Future<void> _ensureReady() async {
    if (_ready.isCompleted) return;
    _socket = await Socket.connect(InternetAddress.loopbackIPv4, proxyPort,
        timeout: const Duration(seconds: 10));
    _socketInitialized = true;
    _socket.setOption(SocketOption.tcpNoDelay, true);
    _inboundSub = decodeProxyIpcStream(_socket
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true)))
        .listen(_handleInbound, onDone: _handleSocketClosed);
    _send(HelloC2P(phoneUid: phoneUid));
    await _ready.future.timeout(const Duration(seconds: 5));
  }

  void _handleInbound(ProxyIpcMessage msg) {
    switch (msg) {
      case HelloAckP2C():
        if (!_ready.isCompleted) _ready.complete();
      case TetherStatusP2C():
        if (msg.status == 'tethered') {
          final w = _connectWaiters.remove(msg.espId);
          if (w != null && !w.isCompleted) w.complete();
          _eventCtrl.add(BleEvent(
              type: BleEventType.deviceConnected, deviceId: msg.espId));
        } else if (msg.status == 'disconnected') {
          final w = _connectWaiters.remove(msg.espId);
          if (w != null && !w.isCompleted) {
            w.completeError(StateError(
                'connect to ${msg.espId} failed: ${msg.error ?? "no reason"}'));
          }
          _eventCtrl.add(BleEvent(
              type: BleEventType.deviceDisconnected, deviceId: msg.espId));
        }
      // 'searching' is informational — no BleEvent equivalent.
      case RecvP2C():
        final framed = base64Decode(msg.framedB64);
        final reassembler = FrameReassembler();
        final payloads = reassembler.feed(framed);
        if (payloads.isEmpty) {
          debugPrint(
              '[proxy-client] failed to decode frame, len=${framed.length}');
          return;
        }
        for (final payload in payloads) {
          try {
            final message = _messageHandler.decode(payload);
            _eventCtrl.add(BleEvent(
                type: BleEventType.messageReceived,
                deviceId: msg.espId,
                message: message));
          } catch (e) {
            _eventCtrl.add(BleEvent(
                type: BleEventType.error,
                deviceId: msg.espId,
                errorMessage: 'decode error: $e'));
          }
        }
      case EspsP2C():
        // Surface each discovered ESP as a deviceDiscovered BleEvent so
        // startScan() actually streams discoveries. Doesn't matter for
        // the pinned-ESP path (workers skip scan entirely), but matters
        // if any future scenario uses scan-then-connect.
        for (final esp in msg.devices) {
          _eventCtrl.add(BleEvent(
            type: BleEventType.deviceDiscovered,
            deviceId: esp.id,
            deviceName: esp.name,
            rssi: esp.rssi,
          ));
        }
      case ErrorP2C():
        _eventCtrl.add(BleEvent(
            type: BleEventType.error,
            deviceId: null,
            errorMessage: '${msg.code}: ${msg.message}'));
      case HelloC2P():
      case ListEspsC2P():
      case ConnectC2P():
      case DisconnectC2P():
      case WriteC2P():
      case ShutdownC2P():
        // Client-bound, ignore.
        break;
    }
  }

  void _handleSocketClosed() {
    if (_disposed || _eventCtrl.isClosed) return;
    _eventCtrl.add(BleEvent(
        type: BleEventType.error,
        deviceId: null,
        errorMessage: 'proxy socket closed'));
  }

  @override
  Future<void> connect(String deviceId) async {
    await _ensureReady();
    if (_connectWaiters.containsKey(deviceId)) {
      return _connectWaiters[deviceId]!.future;
    }
    final c = Completer<void>();
    _connectWaiters[deviceId] = c;
    _send(ConnectC2P(espId: deviceId));
    return c.future.timeout(const Duration(seconds: 30));
  }

  @override
  Future<void> disconnect(String deviceId) async {
    if (!_ready.isCompleted) return;
    _send(DisconnectC2P(espId: deviceId));
  }

  @override
  Future<void> sendMessage(String deviceId, BleMessage message) async {
    await _ensureReady();
    final bytes = _messageHandler.encode(message);
    final framed = encodeFrame(bytes);
    _send(WriteC2P(
      espId: deviceId,
      msgId: message.messageId,
      framedB64: base64Encode(framed),
    ));
  }

  /// V1: scan is implicit (the proxy always scans when no peripheral
  /// is connected). startScan() returns a Stream that simply mirrors
  /// the `esps` envelope arrivals as `deviceDiscovered` BleEvents.
  /// Subscription cancel = no-op on the proxy side.
  @override
  StreamSubscription<BleEvent> startScan() {
    // ignore: discarded_futures
    _ensureReady();
    return _eventCtrl.stream
        .where((e) => e.type == BleEventType.deviceDiscovered)
        .listen((_) {});
  }

  /// Returning null is tolerated by callers and preserves SimPhoneNode's
  /// fallback to `PeerDeviceInfo(deviceId, 'Unknown')`.
  @override
  Future<PeerDeviceInfo?> readDeviceInfo(String deviceId) async => null;

  void _send(ProxyIpcMessage m) {
    // Do NOT flush() here. IOSink.flush() binds the sink while in flight, so
    // a second _send's add() during a previous fire-and-forget flush throws
    // "Bad state: StreamSink is bound to a stream" — hit whenever a burst of
    // deferred AUTO_SYNC flushes overlaps (e.g. a node that queued many
    // offline changes flushing them all at once on tether). A bare add()
    // keeps writes ordered, never binds the sink, and the event loop drains
    // it; nothing here awaited the flush future anyway.
    try {
      _socket.add(utf8.encode(encodeProxyIpc(m)));
    } catch (e) {
      debugPrint('[proxy-client] send failed: $e');
    }
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // Cancel pending connect waiters so their timeout futures don't keep the
    // event loop alive after dispose.
    for (final c in _connectWaiters.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('ProxyBleClient disposed'));
      }
    }
    _connectWaiters.clear();
    // Close socket first so the async* generator in _inboundSub sees `done`
    // and exits its await-for loop. Canceling before close can hang if the
    // generator is suspended waiting for the next socket chunk.
    if (_socketInitialized) {
      try {
        _socket.destroy();
      } catch (_) {}
    }
    await _inboundSub?.cancel();
    if (!_eventCtrl.isClosed) await _eventCtrl.close();
  }
}
