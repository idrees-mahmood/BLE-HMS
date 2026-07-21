import 'dart:convert';

import 'package:hms_offline/core/error/exceptions.dart';

class BleMessage {
  final String messageId;
  final String messageType;
  final String senderDeviceId;
  final int senderLamportClock;
  final DateTime timestamp;
  final int ttl;
  final int hopCount;
  final Map<String, dynamic> payload;

  const BleMessage({
    required this.messageId,
    required this.messageType,
    required this.senderDeviceId,
    required this.senderLamportClock,
    required this.timestamp,
    required this.ttl,
    required this.hopCount,
    required this.payload,
  });

  Map<String, dynamic> toJson() => {
        'messageId': messageId,
        'messageType': messageType,
        'senderDeviceId': senderDeviceId,
        'senderLamportClock': senderLamportClock,
        'timestamp': timestamp.toIso8601String(),
        'ttl': ttl,
        'hopCount': hopCount,
        'payload': payload,
      };

  factory BleMessage.fromJson(Map<String, dynamic> json) {
    // The ESP32 sends `timestamp: ""` in its ACK messages, and older
    // relay builds omit the field entirely. Fall back to "now" rather
    // than throwing FormatException from DateTime.parse on empty input.
    final rawTs = json['timestamp'];
    DateTime ts;
    if (rawTs is String && rawTs.isNotEmpty) {
      try {
        ts = DateTime.parse(rawTs);
      } catch (_) {
        ts = DateTime.now();
      }
    } else {
      ts = DateTime.now();
    }
    return BleMessage(
      messageId: json['messageId'] as String,
      messageType: json['messageType'] as String,
      senderDeviceId: json['senderDeviceId'] as String,
      senderLamportClock: json['senderLamportClock'] as int,
      timestamp: ts,
      ttl: json['ttl'] as int,
      hopCount: json['hopCount'] as int,
      payload: Map<String, dynamic>.from(json['payload'] as Map),
    );
  }
}

class MessageHandler {
  const MessageHandler();

  List<int> encode(BleMessage message) {
    final json = jsonEncode(message.toJson());
    return utf8.encode(json);
  }

  BleMessage decode(List<int> bytes) {
    try {
      final json = jsonDecode(utf8.decode(bytes)) as Map<String, dynamic>;
      return BleMessage.fromJson(json);
    } catch (e) {
      throw SyncException('Failed to decode BLE message: $e');
    }
  }
}