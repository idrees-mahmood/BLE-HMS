/// Reads a `.scenario.yaml` sidecar that lives next to a scenario's
/// `.dart` file. The director needs only metadata — name, the role
/// list (id/site/kind), and the duration — to validate that all
/// required sites are registered at PREPARE time. The actual scenario
/// timeline is executed by each laptop via Phase 4's `ScenarioRunner`
/// once `WsBegin` arrives, so the director never introspects `.dart`
/// scenarios.
library;

import 'dart:convert';
import 'dart:io';

import 'package:yaml/yaml.dart';

/// Represents a single fault injection event in the scenario timeline.
class FaultPlanEntry {
  final int atSeconds;
  final String kind;
  final Map<String, Object?> params;

  const FaultPlanEntry({
    required this.atSeconds,
    required this.kind,
    required this.params,
  });

  @override
  String toString() =>
      'FaultPlanEntry(atSeconds: $atSeconds, kind: $kind, params: $params)';
}

/// Represents a single seed event (user action) to inject at a specific role.
class SeedPlanEntry {
  final int roleId;
  final String kind;
  final Map<String, Object?> params;

  const SeedPlanEntry({
    required this.roleId,
    required this.kind,
    required this.params,
  });

  @override
  String toString() =>
      'SeedPlanEntry(roleId: $roleId, kind: $kind, params: $params)';
}

/// Represents a single expected assertion to verify after the scenario runs.
class AssertionEntry {
  final String primitive;
  final Map<String, Object?> params;

  const AssertionEntry({required this.primitive, required this.params});

  @override
  String toString() => 'AssertionEntry(primitive: $primitive, params: $params)';
}

/// Budget constraints for a scenario (max message count, max latency, etc.).
class Budgets {
  final int? messagesMax;
  final int? e2eP99Ms;

  const Budgets({this.messagesMax, this.e2eP99Ms});

  @override
  String toString() =>
      'Budgets(messagesMax: $messagesMax, e2eP99Ms: $e2eP99Ms)';
}

/// What kind of runtime backs a scenario role.
///
/// This mirrors `harness_scenarios`' `RoleKind` but is duplicated here
/// to keep the director independent of the scenario package (the
/// director is deployed to the home PC; scenarios are deployed to
/// laptops).
enum RoleMetadataKind {
  sim,
  phone,
  esp32;

  static RoleMetadataKind parse(String raw) {
    return switch (raw) {
      'sim' => RoleMetadataKind.sim,
      'phone' => RoleMetadataKind.phone,
      'esp32' => RoleMetadataKind.esp32,
      _ => throw FormatException('Unknown role kind: $raw'),
    };
  }
}

/// Metadata for a single scenario role.
class RoleMetadata {
  final int id;
  final String site;
  final RoleMetadataKind kind;
  final String? deviceId;

  /// Offset in milliseconds from WsBegin's anchor wall-clock time at
  /// which this role should be spawned. Null = immediate. Mirrors the
  /// scenario DSL's `Role.joinAt`. Without this field, late-joining
  /// roles would spawn immediately on the laptop and race other
  /// roles' BLE scans — the failure observed in divergence-sync
  /// (role 2 with joinAt=20s spawned at T+0,
  /// ble_failure → run aborted).
  final int? joinAtMs;

  const RoleMetadata({
    required this.id,
    required this.site,
    required this.kind,
    this.deviceId,
    this.joinAtMs,
  });

  @override
  bool operator ==(Object other) =>
      other is RoleMetadata &&
      id == other.id &&
      site == other.site &&
      kind == other.kind &&
      deviceId == other.deviceId &&
      joinAtMs == other.joinAtMs;

  @override
  int get hashCode => Object.hash(id, site, kind, deviceId, joinAtMs);

  @override
  String toString() => 'RoleMetadata(id: $id, site: $site, kind: ${kind.name}, '
      'deviceId: $deviceId, joinAtMs: $joinAtMs)';
}

/// Director-side view of a scenario: the bits we need to validate
/// PREPARE without running the scenario.
class ScenarioMetadata {
  final String name;
  final String description;
  final List<RoleMetadata> roles;
  final int durationSeconds;
  final List<FaultPlanEntry> faultPlan;
  final List<SeedPlanEntry> seedPlan;
  final List<AssertionEntry> expectedAssertions;
  final Budgets budgets;

  const ScenarioMetadata({
    required this.name,
    required this.description,
    required this.roles,
    required this.durationSeconds,
    required this.faultPlan,
    required this.seedPlan,
    required this.expectedAssertions,
    required this.budgets,
  });

  /// Look up a role by its scenario-local numeric id. Returns null if
  /// no such id exists.
  RoleMetadata? roleById(int id) {
    for (final r in roles) {
      if (r.id == id) return r;
    }
    return null;
  }

  /// All roles bound to [site], in declaration order.
  List<RoleMetadata> rolesForSite(String site) =>
      roles.where((r) => r.site == site).toList(growable: false);

  /// Distinct sites referenced by this scenario, in first-seen order.
  List<String> get sites {
    final seen = <String>{};
    final out = <String>[];
    for (final r in roles) {
      if (seen.add(r.site)) out.add(r.site);
    }
    return out;
  }
}

/// Loads `.scenario.yaml` sidecar files into [ScenarioMetadata].
class ScenarioLoader {
  /// Parse from a [File]. Throws [FileSystemException] if missing,
  /// [FormatException] if the file is malformed or required fields
  /// are missing/invalid.
  static ScenarioMetadata fromYaml(File file) {
    final raw = file.readAsStringSync();
    return fromYamlString(raw);
  }

  /// Parse from an already-read YAML string. Surfaced for tests.
  static ScenarioMetadata fromYamlString(String raw) {
    final doc = loadYaml(raw);
    if (doc is! YamlMap) {
      throw const FormatException(
        'scenario yaml must be a mapping at the top level',
      );
    }
    final name = _requireString(doc, 'name');
    final durationRaw = _require(doc, 'duration_seconds');
    if (durationRaw is! int) {
      throw FormatException(
        'duration_seconds must be an int, got ${durationRaw.runtimeType}',
      );
    }
    if (durationRaw <= 0) {
      throw FormatException(
        'duration_seconds must be > 0, got $durationRaw',
      );
    }
    final rolesRaw = _require(doc, 'roles');
    if (rolesRaw is! YamlList) {
      throw const FormatException('roles must be a list');
    }
    if (rolesRaw.isEmpty) {
      throw const FormatException('roles must not be empty');
    }
    final roles = <RoleMetadata>[];
    final seenIds = <int>{};
    for (final entry in rolesRaw) {
      if (entry is! YamlMap) {
        throw const FormatException('each role must be a mapping');
      }
      final id = _require(entry, 'id');
      if (id is! int) {
        throw FormatException('role.id must be int, got ${id.runtimeType}');
      }
      if (!seenIds.add(id)) {
        throw FormatException('duplicate role id: $id');
      }
      final site = _requireString(entry, 'site');
      final kind = RoleMetadataKind.parse(_requireString(entry, 'kind'));
      roles.add(RoleMetadata(id: id, site: site, kind: kind));
    }
    return ScenarioMetadata(
      name: name,
      description: name, // default to name
      roles: roles,
      durationSeconds: durationRaw,
      faultPlan: const [],
      seedPlan: const [],
      expectedAssertions: const [],
      budgets: const Budgets(),
    );
  }

  /// Parse from a JSON string (e.g., output from runScenarioCli --metadata-only).
  /// This variant includes the widened fields: description, fault_plan, seed_plan,
  /// expected_assertions, and budgets.
  static ScenarioMetadata fromJsonString(String raw) {
    final doc = jsonDecode(raw);
    if (doc is! Map<Object?, Object?>) {
      throw const FormatException('scenario metadata JSON must be an object');
    }
    final name = doc['name'] as String;
    final description = (doc['description'] as String?) ?? name;
    final durationSeconds = doc['duration_seconds'] as int;
    final roles = (doc['roles'] as List)
        .cast<Map<Object?, Object?>>()
        .map((m) => RoleMetadata(
              id: m['id'] as int,
              site: m['site'] as String,
              kind: RoleMetadataKind.parse(m['kind'] as String),
              deviceId: m['device_id'] as String?,
              joinAtMs: m['join_at_ms'] as int?,
            ))
        .toList();
    final faultPlan = ((doc['fault_plan'] as List?) ?? const [])
        .cast<Map<Object?, Object?>>()
        .map((m) => FaultPlanEntry(
              atSeconds: m['at_seconds'] as int,
              kind: m['kind'] as String,
              params: (m['params'] as Map).cast<String, Object?>(),
            ))
        .toList();
    final seedPlan = ((doc['seed_plan'] as List?) ?? const [])
        .cast<Map<Object?, Object?>>()
        .map((m) => SeedPlanEntry(
              roleId: m['role_id'] as int,
              kind: m['kind'] as String,
              params: (m['params'] as Map).cast<String, Object?>(),
            ))
        .toList();
    final expectedAssertions =
        ((doc['expected_assertions'] as List?) ?? const [])
            .cast<Map<Object?, Object?>>()
            .map((m) => AssertionEntry(
                  primitive: m['primitive'] as String,
                  params: (m['params'] as Map).cast<String, Object?>(),
                ))
            .toList();
    final bMap = (doc['budgets'] as Map<Object?, Object?>?) ??
        const <Object?, Object?>{};
    final budgets = Budgets(
      messagesMax: bMap['messages_max'] as int?,
      e2eP99Ms: bMap['e2e_p99_ms'] as int?,
    );
    return ScenarioMetadata(
      name: name,
      description: description,
      roles: roles,
      durationSeconds: durationSeconds,
      faultPlan: faultPlan,
      seedPlan: seedPlan,
      expectedAssertions: expectedAssertions,
      budgets: budgets,
    );
  }

  static Object _require(YamlMap map, String key) {
    if (!map.containsKey(key)) {
      throw FormatException('missing required field: $key');
    }
    final v = map[key];
    if (v == null) {
      throw FormatException('field $key must not be null');
    }
    return v as Object;
  }

  static String _requireString(YamlMap map, String key) {
    final v = _require(map, key);
    if (v is! String) {
      throw FormatException('$key must be a string, got ${v.runtimeType}');
    }
    return v;
  }
}
