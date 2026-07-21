// test/mesh/core/message_bus.dart
import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:hms_offline/features/sync/message_handler.dart';

import 'fault_config.dart';

/// Callback for delivering a message to a registered transport.
typedef MessageSink = FutureOr<void> Function(
    String senderId, BleMessage message);

class MessageBus {
  final Map<String, MessageSink> _transports = {};
  FaultConfig faultConfig;
  final Random _random;
  int totalMessagesRouted = 0;
  int totalMessagesDropped = 0;

  /// Mesh-sim instrumentation: cumulative bytes of every `BleMessage`
  /// successfully routed through the bus, computed as the UTF-8 length
  /// of `jsonEncode(message.toJson())`. This is a proxy for radio
  /// bytes-on-wire (the real BLE transport ships an additional binary
  /// framing envelope around the same JSON body, so this counter is a
  /// lower bound that nonetheless preserves the proportional shape used
  /// in Phase D bandwidth measurements).
  int totalBytesRouted = 0;

  /// Per-message-type byte tally; populated alongside [totalBytesRouted]
  /// for tests that want to attribute the cost to specific protocol
  /// stages (for example, manifest metadata versus returned `data_update`
  /// payloads during reconciliation).
  final Map<String, int> bytesByMessageType = <String, int>{};

  // Partition state: list of sets of device IDs.
  // Devices within the same set can communicate; across sets they cannot.
  List<Set<String>>? _partitions;

  MessageBus({this.faultConfig = FaultConfig.none})
      : _random = faultConfig.rngSeed != null
            ? Random(faultConfig.rngSeed)
            : Random();

  void register(String deviceId, MessageSink sink) {
    _transports[deviceId] = sink;
  }

  void unregister(String deviceId) {
    _transports.remove(deviceId);
  }

  Set<String> get registeredDeviceIds => _transports.keys.toSet();

  void partition(List<String> groupA, List<String> groupB) {
    _partitions = [groupA.toSet(), groupB.toSet()];
  }

  void healPartition() {
    _partitions = null;
  }

  bool _canCommunicate(String a, String b) {
    if (_partitions == null) return true;
    for (final group in _partitions!) {
      if (group.contains(a) && group.contains(b)) return true;
    }
    return false;
  }

  Future<void> route(
      String senderId, String targetId, BleMessage message) async {
    // Partition check.
    if (!_canCommunicate(senderId, targetId)) return;

    // Drop check. Per-message-type override takes precedence so a
    // test can disable a specific path (e.g. block all `data_update`s
    // to prove anti-entropy alone drives convergence).
    final dropRate = faultConfig.effectiveDropRate(message.messageType);
    if (dropRate > 0 && _random.nextDouble() < dropRate) {
      totalMessagesDropped++;
      return;
    }

    // Latency simulation.
    if (faultConfig.latencyRange != null) {
      final (minMs, maxMs) = faultConfig.latencyRange!;
      final delay = minMs + _random.nextInt(maxMs - minMs + 1);
      await Future.delayed(Duration(milliseconds: delay));
    }

    final sink = _transports[targetId];
    if (sink != null) {
      totalMessagesRouted++;
      final size = utf8.encode(jsonEncode(message.toJson())).length;
      totalBytesRouted += size;
      bytesByMessageType.update(
        message.messageType,
        (prev) => prev + size,
        ifAbsent: () => size,
      );
      await sink(senderId, message);
    }
  }

  /// Broadcast a message from sender to all registered devices except sender.
  Future<void> broadcast(String senderId, BleMessage message) async {
    for (final targetId in _transports.keys.toList()) {
      if (targetId != senderId) {
        await route(senderId, targetId, message);
      }
    }
  }
}
