// test/mesh/core/virtual_esp32_relay.dart
import 'dart:collection';

import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/features/sync/message_handler.dart';

import 'message_bus.dart';

class _QueuedMessage {
  final String messageId;
  final BleMessage message;
  final DateTime queuedAt;

  // Bug E (hardware retest 2026-05-19): every device id we have
  // already delivered this message to — whether live (fan-out at
  // enqueue time) or via a previous sync_request flush. Used by
  // [_handleSyncRequest] to suppress re-delivery and stop the
  // queue-replay storm at source.
  final Set<String> deliveredTo = <String>{};

  _QueuedMessage(this.messageId, this.message, this.queuedAt);
}

class VirtualEsp32Relay {
  final String deviceId;
  final MessageBus _bus;

  static const int _queueMaxSize = 50;
  static const Duration _queueTtl = Duration(minutes: 5);
  static const int _dedupCacheSize = 100;

  final Set<String> _connectedPhones = {};
  final Queue<_QueuedMessage> _queue = Queue();
  final Queue<String> _dedupCache = Queue();

  VirtualEsp32Relay({
    required this.deviceId,
    required MessageBus bus,
  }) : _bus = bus {
    // Register self as a transport endpoint so phones can send to us.
    _bus.register(deviceId, _onMessageReceived);
  }

  Future<void> _onMessageReceived(String senderId, BleMessage message) async {
    if (message.messageType == BleConstants.messageTypeSyncRequest) {
      await _handleSyncRequest(senderId, message);
    } else if (message.messageType == BleConstants.messageTypeDataUpdate) {
      await _handleDataUpdate(senderId, message);
    } else if (message.messageType == BleConstants.messageTypeDigestAnnounce ||
        message.messageType == BleConstants.messageTypeDigestRequest ||
        message.messageType == BleConstants.messageTypeMerkleWalkRequest ||
        message.messageType == BleConstants.messageTypeMerkleWalkResponse ||
        message.messageType == BleConstants.messageTypeRowRequest ||
        message.messageType == BleConstants.messageTypeBulkSubtreeRequest ||
        message.messageType == BleConstants.messageTypeManifestRequest ||
        message.messageType == BleConstants.messageTypeManifestPage ||
        message.messageType == BleConstants.messageTypeBatchRowRequest ||
        message.messageType == BleConstants.messageTypeBatchRowDone) {
      await _handleDigestRelay(senderId, message);
    }
    // ACK and ping: silently accepted.
  }

  Future<void> _handleSyncRequest(String senderId, BleMessage message) async {
    // 1. Register phone.
    _connectedPhones.add(senderId);

    // 2. Flush queue to this phone — but only entries we have NOT
    //    already delivered to it. Bug E (hardware retest 2026-05-19):
    //    pre-fix this loop dumped the entire queue on every
    //    sync_request, replaying messages the requesting phone had
    //    received live moments earlier. Receiver-side dedup absorbed
    //    the duplicates silently but the radio time + walk thrashing
    //    was a real cost. Track delivery here.
    _purgeExpired();
    for (final qm in _queue) {
      if (qm.deliveredTo.contains(senderId)) continue;
      // Mark BEFORE awaiting the route call — matches the firmware's
      // getUndeliveredFor() semantics where delivery is recorded
      // synchronously. If the route throws/cancels we still treat the
      // message as delivered (the receiver will rediscover it via the
      // next merkle walk anyway). Pre-fix, marking-after-await meant a
      // cancelled await could leave the entry replayable, drifting
      // from firmware behaviour.
      qm.deliveredTo.add(senderId);
      await _bus.route(deviceId, senderId, qm.message);
    }

    // 3. ACK.
    final ack = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeAck,
      senderDeviceId: deviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: {
        'acknowledgedMessageId': message.messageId,
        'status': 'success',
      },
    );
    await _bus.route(deviceId, senderId, ack);
  }

  Future<void> _handleDataUpdate(String senderId, BleMessage message) async {
    // 1. Dedup.
    if (_dedupCache.contains(message.messageId)) return;
    _addToDedup(message.messageId);

    // 2. TTL.
    if (message.ttl <= 0) return;

    // 3. Forward to all other connected phones. Track who got it so
    //    a later sync_request from them does not redeliver (Bug E).
    final liveRecipients = <String>{senderId};
    for (final phoneId in _connectedPhones) {
      if (phoneId != senderId) {
        await _bus.route(deviceId, phoneId, message);
        liveRecipients.add(phoneId);
      }
    }

    // 4. Queue for offline phones — pre-marked with the live
    //    recipients so they're never replayed to anyone who already
    //    received this message live.
    _enqueue(message, alreadyDeliveredTo: liveRecipients);

    // 5. ACK.
    final ack = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeAck,
      senderDeviceId: deviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: {
        'acknowledgedMessageId': message.messageId,
        'status': 'success',
      },
    );
    await _bus.route(deviceId, senderId, ack);
  }

  Future<void> _handleDigestRelay(String senderId, BleMessage message) async {
    // Mirrors `MessageRouter::handleDigestRelay` in the firmware:
    // dedup → TTL → fan-out → queue → ack, all without touching any
    // lamport state on the relay (digests do not carry row data).
    if (_dedupCache.contains(message.messageId)) return;
    _addToDedup(message.messageId);

    if (message.ttl <= 0) return;

    // Same pre-mark pattern as _handleDataUpdate (Bug E).
    final liveRecipients = <String>{senderId};
    for (final phoneId in _connectedPhones) {
      if (phoneId != senderId) {
        await _bus.route(deviceId, phoneId, message);
        liveRecipients.add(phoneId);
      }
    }

    _enqueue(message, alreadyDeliveredTo: liveRecipients);

    final ack = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeAck,
      senderDeviceId: deviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: {
        'acknowledgedMessageId': message.messageId,
        'status': 'success',
      },
    );
    await _bus.route(deviceId, senderId, ack);
  }

  void _enqueue(
    BleMessage message, {
    Set<String> alreadyDeliveredTo = const <String>{},
  }) {
    _purgeExpired();
    if (_queue.length >= _queueMaxSize) {
      _queue.removeFirst();
    }
    final qm = _QueuedMessage(message.messageId, message, DateTime.now());
    qm.deliveredTo.addAll(alreadyDeliveredTo);
    _queue.add(qm);
  }

  void _purgeExpired() {
    final cutoff = DateTime.now().subtract(_queueTtl);
    while (_queue.isNotEmpty && _queue.first.queuedAt.isBefore(cutoff)) {
      _queue.removeFirst();
    }
  }

  void _addToDedup(String messageId) {
    if (_dedupCache.length >= _dedupCacheSize) {
      _dedupCache.removeFirst();
    }
    _dedupCache.add(messageId);
  }

  void disconnectPhone(String phoneId) {
    _connectedPhones.remove(phoneId);
  }

  void dispose() {
    _bus.unregister(deviceId);
  }
}
