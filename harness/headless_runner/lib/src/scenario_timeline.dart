import 'dart:convert';

import 'package:http/http.dart' as http;

class ScenarioTimeline {
  final String name;
  final int durationSeconds;
  final List<TimelineRole> roles;
  final List<TimelineStep> steps;

  ScenarioTimeline({
    required this.name,
    required this.durationSeconds,
    required this.roles,
    required this.steps,
  });

  static Future<ScenarioTimeline?> fetch({
    required String directorBaseUrl,
    required String token,
    required String scenarioId,
  }) async {
    final uri = Uri.parse('$directorBaseUrl/api/scenarios');
    final resp = await http.get(uri, headers: {
      'Authorization': 'Bearer $token',
    });
    if (resp.statusCode != 200) return null;

    final scenarios = jsonDecode(resp.body) as List;
    for (final entry in scenarios) {
      final map = entry as Map<String, Object?>;
      if (map['status'] != 'ready') continue;
      final meta = map['metadata'] as Map<String, Object?>?;
      if (meta == null) continue;
      if (meta['name'] != scenarioId) continue;
      return _fromMetadata(meta);
    }
    return null;
  }

  static ScenarioTimeline _fromMetadata(Map<String, Object?> meta) {
    final roles = <TimelineRole>[];
    for (final r in (meta['roles'] as List? ?? const [])) {
      final rm = r as Map<String, Object?>;
      roles.add(TimelineRole(
        id: rm['id'] as int,
        site: rm['site'] as String,
        kind: rm['kind'] as String,
        deviceId: rm['device_id'] as String?,
      ));
    }

    final steps = <TimelineStep>[];
    for (final s in (meta['seed_plan'] as List? ?? const [])) {
      final sm = s as Map<String, Object?>;
      steps.add(TimelineStep(
        atSeconds: 0,
        name: 'seed',
        action: sm['kind'] as String? ?? 'seed',
        roleId: sm['role_id'] as int?,
      ));
    }
    for (final f in (meta['fault_plan'] as List? ?? const [])) {
      final fm = f as Map<String, Object?>;
      steps.add(TimelineStep(
        atSeconds: fm['at_seconds'] as int? ?? 0,
        name: fm['kind'] as String? ?? 'fault',
        action: fm['kind'] as String? ?? 'fault',
      ));
    }
    steps.sort((a, b) => a.atSeconds.compareTo(b.atSeconds));

    return ScenarioTimeline(
      name: meta['name'] as String? ?? '?',
      durationSeconds: meta['duration_seconds'] as int? ?? 60,
      roles: roles,
      steps: steps,
    );
  }

  List<TimelineRole> rolesForSite(String site) =>
      roles.where((r) => r.site == site).toList();
}

class TimelineRole {
  final int id;
  final String site;
  final String kind;
  final String? deviceId;

  TimelineRole({required this.id, required this.site, required this.kind, this.deviceId});
}

class TimelineStep {
  final int atSeconds;
  final String name;
  final String action;
  final int? roleId;

  TimelineStep({required this.atSeconds, required this.name, required this.action, this.roleId});
}
