// mobile-app/lib/features/sync/proxy_ipc_messages.dart
//
// JSON envelopes for the BLE-proxy TCP loopback protocol.
// Suffix convention: `C2P` = client → proxy; `P2C` = proxy →
// client. Both directions share a single sealed root so a single
// decoder can handle either side.

library;

sealed class ProxyIpcMessage {
  const ProxyIpcMessage();

  Map<String, Object?> toJson();

  factory ProxyIpcMessage.fromJson(Map<String, Object?> j) {
    final type = j['type'];
    return switch (type) {
      'hello' => HelloC2P.fromJson(j),
      'hello_ack' => HelloAckP2C.fromJson(j),
      'list_esps' => const ListEspsC2P(),
      'esps' => EspsP2C.fromJson(j),
      'connect' => ConnectC2P.fromJson(j),
      'disconnect' => DisconnectC2P.fromJson(j),
      'tether_status' => TetherStatusP2C.fromJson(j),
      'write' => WriteC2P.fromJson(j),
      'recv' => RecvP2C.fromJson(j),
      'error' => ErrorP2C.fromJson(j),
      'shutdown' => const ShutdownC2P(),
      _ => throw ArgumentError.value(
          type, 'type', 'unknown proxy IPC message type'),
    };
  }
}

// ── Client → Proxy ─────────────────────────────────────────────────

final class HelloC2P extends ProxyIpcMessage {
  final String phoneUid;
  final int version;
  const HelloC2P({required this.phoneUid, this.version = 1});

  factory HelloC2P.fromJson(Map<String, Object?> j) => HelloC2P(
        phoneUid: j['phone_uid']! as String,
        version: (j['version'] as int?) ?? 1,
      );

  @override
  Map<String, Object?> toJson() => {
        'type': 'hello',
        'phone_uid': phoneUid,
        'version': version,
      };
}

final class ListEspsC2P extends ProxyIpcMessage {
  const ListEspsC2P();
  @override
  Map<String, Object?> toJson() => const {'type': 'list_esps'};
}

final class ConnectC2P extends ProxyIpcMessage {
  final String espId;
  const ConnectC2P({required this.espId});
  factory ConnectC2P.fromJson(Map<String, Object?> j) =>
      ConnectC2P(espId: j['esp_id']! as String);
  @override
  Map<String, Object?> toJson() =>
      {'type': 'connect', 'esp_id': espId};
}

final class DisconnectC2P extends ProxyIpcMessage {
  final String espId;
  const DisconnectC2P({required this.espId});
  factory DisconnectC2P.fromJson(Map<String, Object?> j) =>
      DisconnectC2P(espId: j['esp_id']! as String);
  @override
  Map<String, Object?> toJson() =>
      {'type': 'disconnect', 'esp_id': espId};
}

final class WriteC2P extends ProxyIpcMessage {
  final String espId;
  final String msgId;
  final String framedB64;
  const WriteC2P({
    required this.espId,
    required this.msgId,
    required this.framedB64,
  });
  factory WriteC2P.fromJson(Map<String, Object?> j) => WriteC2P(
        espId: j['esp_id']! as String,
        msgId: j['msg_id']! as String,
        framedB64: j['framed_b64']! as String,
      );
  @override
  Map<String, Object?> toJson() => {
        'type': 'write',
        'esp_id': espId,
        'msg_id': msgId,
        'framed_b64': framedB64,
      };
}

final class ShutdownC2P extends ProxyIpcMessage {
  const ShutdownC2P();
  @override
  Map<String, Object?> toJson() => const {'type': 'shutdown'};
}

// ── Proxy → Client ─────────────────────────────────────────────────

final class HelloAckP2C extends ProxyIpcMessage {
  final int proxyVersion;
  const HelloAckP2C({this.proxyVersion = 1});
  factory HelloAckP2C.fromJson(Map<String, Object?> j) =>
      HelloAckP2C(proxyVersion: (j['proxy_version'] as int?) ?? 1);
  @override
  Map<String, Object?> toJson() =>
      {'type': 'hello_ack', 'proxy_version': proxyVersion};
}

final class EspDevice {
  final String id;
  final String name;
  final int rssi;
  const EspDevice({required this.id, required this.name, required this.rssi});
  factory EspDevice.fromJson(Map<String, Object?> j) => EspDevice(
        id: j['id']! as String,
        name: j['name']! as String,
        rssi: j['rssi']! as int,
      );
  Map<String, Object?> toJson() =>
      {'id': id, 'name': name, 'rssi': rssi};
}

final class EspsP2C extends ProxyIpcMessage {
  final List<EspDevice> devices;
  const EspsP2C({required this.devices});
  factory EspsP2C.fromJson(Map<String, Object?> j) => EspsP2C(
        devices: (j['devices']! as List)
            .cast<Map<Object?, Object?>>()
            .map((m) => EspDevice.fromJson(m.cast<String, Object?>()))
            .toList(growable: false),
      );
  @override
  Map<String, Object?> toJson() => {
        'type': 'esps',
        'devices': devices.map((d) => d.toJson()).toList(),
      };
}

final class TetherStatusP2C extends ProxyIpcMessage {
  final String espId;
  final String status; // searching | tethered | disconnected
  final int? rssi;
  final String? error;
  const TetherStatusP2C({
    required this.espId,
    required this.status,
    this.rssi,
    this.error,
  });
  factory TetherStatusP2C.fromJson(Map<String, Object?> j) =>
      TetherStatusP2C(
        espId: j['esp_id']! as String,
        status: j['status']! as String,
        rssi: j['rssi'] as int?,
        error: j['error'] as String?,
      );
  @override
  Map<String, Object?> toJson() => {
        'type': 'tether_status',
        'esp_id': espId,
        'status': status,
        if (rssi != null) 'rssi': rssi,
        if (error != null) 'error': error,
      };
}

final class RecvP2C extends ProxyIpcMessage {
  final String espId;
  final String framedB64;
  /// phone_uid OR "*" for broadcast.
  final String targetPhone;
  const RecvP2C({
    required this.espId,
    required this.framedB64,
    required this.targetPhone,
  });
  factory RecvP2C.fromJson(Map<String, Object?> j) => RecvP2C(
        espId: j['esp_id']! as String,
        framedB64: j['framed_b64']! as String,
        targetPhone: j['target_phone']! as String,
      );
  @override
  Map<String, Object?> toJson() => {
        'type': 'recv',
        'esp_id': espId,
        'framed_b64': framedB64,
        'target_phone': targetPhone,
      };
}

final class ErrorP2C extends ProxyIpcMessage {
  final String code;
  final String message;
  final String? correlation;
  const ErrorP2C({
    required this.code,
    required this.message,
    this.correlation,
  });
  factory ErrorP2C.fromJson(Map<String, Object?> j) => ErrorP2C(
        code: j['code']! as String,
        message: j['message']! as String,
        correlation: j['correlation'] as String?,
      );
  @override
  Map<String, Object?> toJson() => {
        'type': 'error',
        'code': code,
        'message': message,
        if (correlation != null) 'correlation': correlation,
      };
}
