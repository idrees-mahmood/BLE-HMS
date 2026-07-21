import 'event_type.dart';

/// What kind of node emitted the event. Wire form is the lowercase name.
enum DeviceKind {
  phone,
  sim,
  esp32;

  static DeviceKind fromWire(String wire) {
    for (final k in DeviceKind.values) {
      if (k.name == wire) return k;
    }
    throw ArgumentError.value(wire, 'wire', 'unknown DeviceKind');
  }
}

/// Canonical event envelope. All fields are wire-stable; do not rename without
/// a coordinated schema-version bump.
class Event {
  final String testId;
  final String? scenarioStep;
  final String site;
  final int? role;
  final String deviceId;
  final DeviceKind deviceKind;
  final int wallTimeMs;
  final int monotonicUs;
  final int lamport;
  final EventType eventType;
  final Map<String, Object?> payload;

  /// Clients leave this null; the home PC sets it when ingesting the event.
  final int? ingestWallMs;

  const Event({
    required this.testId,
    required this.scenarioStep,
    required this.site,
    required this.role,
    required this.deviceId,
    required this.deviceKind,
    required this.wallTimeMs,
    required this.monotonicUs,
    required this.lamport,
    required this.eventType,
    required this.payload,
    this.ingestWallMs,
  });

  Map<String, Object?> toJson() => {
        'test_id': testId,
        if (scenarioStep != null) 'scenario_step': scenarioStep,
        'site': site,
        if (role != null) 'role': role,
        'device_id': deviceId,
        'device_kind': deviceKind.name,
        'wall_time_ms': wallTimeMs,
        'monotonic_us': monotonicUs,
        'lamport': lamport,
        'event_type': eventType.wire,
        'payload': payload,
        if (ingestWallMs != null) 'ingest_wall_ms': ingestWallMs,
      };

  factory Event.fromJson(Map<String, Object?> json) {
    return Event(
      testId: json['test_id']! as String,
      scenarioStep: json['scenario_step'] as String?,
      site: json['site']! as String,
      role: json['role'] as int?,
      deviceId: json['device_id']! as String,
      deviceKind: DeviceKind.fromWire(json['device_kind']! as String),
      wallTimeMs: json['wall_time_ms']! as int,
      monotonicUs: json['monotonic_us']! as int,
      lamport: json['lamport']! as int,
      eventType: EventType.fromWire(json['event_type']! as String),
      payload: Map<String, Object?>.from(json['payload']! as Map),
      ingestWallMs: json['ingest_wall_ms'] as int?,
    );
  }
}
