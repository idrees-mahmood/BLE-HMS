/// Role binding for a scenario participant.
///
/// A [Role] is the static description of a participant in a scenario:
/// which numeric id the scenario references it by, the site it belongs
/// to, the kind of runtime it is backed by, and (optionally) a stable
/// device id once one is allocated.
library;

/// What kind of runtime backs a [Role].
enum RoleKind {
  /// Pure-Dart simulated phone (VirtualPhone).
  sim,

  /// Real Flutter app instance on a physical or virtual phone.
  phone,

  /// ESP32 bridge node (firmware under test).
  esp32,
}

/// A scenario role binding.
class Role {
  /// Numeric scenario-local id (e.g. `1`, `2`); used for `s.role(1)` lookups.
  final int id;

  /// Site label the role belongs to (e.g. `'A'`, `'B'`).
  final String site;

  /// Runtime kind backing this role.
  final RoleKind kind;

  /// Optional stable device id; null until allocation.
  final String? deviceId;

  /// Offset from WsBegin's anchor wall-clock time at which this role
  /// should be spawned. Default [Duration.zero] = spawn during prepare.
  final Duration joinAt;

  const Role({
    required this.id,
    required this.site,
    required this.kind,
    this.deviceId,
    this.joinAt = Duration.zero,
  });

  /// Serialise to a plain map suitable for JSON / event payloads.
  Map<String, Object?> toMap() => <String, Object?>{
        'id': id,
        'site': site,
        'kind': kind.name,
        'deviceId': deviceId,
        if (joinAt > Duration.zero) 'joinAtMs': joinAt.inMilliseconds,
      };

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Role &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          site == other.site &&
          kind == other.kind &&
          deviceId == other.deviceId &&
          joinAt == other.joinAt;

  @override
  int get hashCode => Object.hash(id, site, kind, deviceId, joinAt);

  @override
  String toString() =>
      'Role(id: $id, site: $site, kind: ${kind.name}, '
      'deviceId: $deviceId, joinAt: $joinAt)';
}
