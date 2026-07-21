import 'package:equatable/equatable.dart';

/// One-of-N representation of the mesh tether's current state. Drives the
/// status pill, the sticky banner, and gates whether sync flushes can run.
sealed class TetherStatus extends Equatable {
  const TetherStatus();

  /// True only when actively connected to a mesh node and ready to send.
  bool get isReady => this is Tethered;
}

/// Initial state before preflight runs.
class Idle extends TetherStatus {
  const Idle();

  @override
  List<Object?> get props => const [];
}

/// Scanning for ESP32 nodes advertising the service UUID.
class Searching extends TetherStatus {
  final DateTime? since;
  const Searching({this.since});

  @override
  List<Object?> get props => [since];
}

/// Connected and ready. Notifications subscribed, MTU negotiated.
class Tethered extends TetherStatus {
  final String deviceId;
  final String deviceName;
  final int rssi;
  final DateTime? lastSyncAt;

  const Tethered({
    required this.deviceId,
    required this.deviceName,
    required this.rssi,
    required this.lastSyncAt,
  });

  Tethered copyWith({DateTime? lastSyncAt}) => Tethered(
        deviceId: deviceId,
        deviceName: deviceName,
        rssi: rssi,
        lastSyncAt: lastSyncAt ?? this.lastSyncAt,
      );

  @override
  List<Object?> get props => [deviceId, deviceName, rssi, lastSyncAt];
}

/// Lost an established connection; running exponential backoff.
class Reconnecting extends TetherStatus {
  final int attempt;
  const Reconnecting({required this.attempt});

  @override
  List<Object?> get props => [attempt];
}

/// No node reachable, or backoff exhausted.
class Disconnected extends TetherStatus {
  final String reason;
  const Disconnected({required this.reason});

  @override
  List<Object?> get props => [reason];
}

/// BT or location permission missing. UI shows red pill + sticky banner.
class PermissionMissing extends TetherStatus {
  final String which; // 'bluetooth' | 'location'
  const PermissionMissing({required this.which});

  @override
  List<Object?> get props => [which];
}

/// User has Bluetooth disabled in OS settings.
class AdapterOff extends TetherStatus {
  const AdapterOff();

  @override
  List<Object?> get props => const [];
}

/// Device has no BLE hardware. Sync features are hidden.
class Unsupported extends TetherStatus {
  const Unsupported();

  @override
  List<Object?> get props => const [];
}
