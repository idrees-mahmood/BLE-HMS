import 'package:hms_offline/features/sync/ble_manager.dart'
    show BleEventType, PeerDeviceInfo;
import 'package:hms_offline/features/sync/message_handler.dart' show BleMessage;

/// A transport-agnostic event that mirrors [BleEvent] so higher layers
/// never depend on a concrete transport implementation.
class TransportEvent {
  final BleEventType type;
  final String? deviceId;
  final String? deviceName;
  final BleMessage? message;
  final String? errorMessage;

  /// dBm RSSI when the event is a `deviceDiscovered`. Negative; nearer
  /// zero = stronger. Null on all other event types and on adapters
  /// (e.g. legacy mocks) that don't surface RSSI.
  final int? rssi;

  const TransportEvent({
    required this.type,
    this.deviceId,
    this.deviceName,
    this.message,
    this.errorMessage,
    this.rssi,
  });
}

/// Abstract interface for sync transports (BLE, Wi-Fi Direct, mock, etc.).
///
/// Implementations expose a unified [events] stream and a set of peer
/// lifecycle methods so that [SyncEngine] can work with any transport.
abstract class SyncTransport {
  /// Stream of transport events (discovery, connection, messages, errors).
  Stream<TransportEvent> get events;

  /// Begin scanning / advertising for peers.
  ///
  /// Returns a subscription handle that the caller can cancel to stop
  /// scanning. The concrete type is intentionally `dynamic` because
  /// different transports return different subscription objects.
  dynamic startScan();

  /// Establish a connection to the peer identified by [peerId].
  Future<void> connectToPeer(String peerId);

  /// Disconnect from the peer identified by [peerId].
  Future<void> disconnect(String peerId);

  /// Read identity / metadata from the connected peer.
  Future<PeerDeviceInfo> readPeerInfo(String peerId);

  /// Send a [BleMessage] to the peer identified by [peerId].
  Future<void> sendMessage(String peerId, BleMessage message);

  /// Release all resources held by this transport.
  Future<void> dispose();
}
