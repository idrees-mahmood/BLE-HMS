// harness/site_runner/lib/src/site_config.dart
import 'dart:collection';
import 'dart:io';

import 'package:yaml/yaml.dart';

class HomePcConfig {
  final String url;
  final String token;
  const HomePcConfig({required this.url, required this.token});
}

class AttachedPhone {
  final String deviceId;
  const AttachedPhone({required this.deviceId});
}

class SiteConfig {
  final String site;
  final int simSlots;
  final List<AttachedPhone> attachedPhones;
  final HomePcConfig homePc;

  const SiteConfig({
    required this.site,
    required this.simSlots,
    required this.attachedPhones,
    required this.homePc,
  });

  static SiteConfig parseYaml(
    String input, {
    Map<String, String>? env,
  }) {
    final environment = env ?? const _PlatformEnv();
    final doc = loadYaml(input);
    if (doc is! YamlMap) {
      throw ArgumentError('site config root must be a map');
    }
    final site = doc['site'];
    final simSlots = doc['sim_slots'];
    final phonesRaw = doc['attached_phones'];
    final homePcRaw = doc['home_pc'];
    if (site is! String) {
      throw ArgumentError('site config: missing or non-string `site` field');
    }
    if (simSlots is! int) {
      throw ArgumentError('site config: missing or non-int `sim_slots` field');
    }
    if (homePcRaw is! YamlMap) {
      throw ArgumentError('site config: missing `home_pc` map');
    }
    final urlRaw = homePcRaw['url'];
    final tokenRaw = homePcRaw['token'];
    if (urlRaw is! String || tokenRaw is! String) {
      throw ArgumentError('site config: home_pc.url and home_pc.token must be strings');
    }
    final url = _interpolateEnv(urlRaw, environment);
    final token = _interpolateEnv(tokenRaw, environment);
    final phones = <AttachedPhone>[];
    if (phonesRaw is YamlList) {
      for (final p in phonesRaw) {
        if (p is YamlMap && p['device_id'] is String) {
          phones.add(AttachedPhone(deviceId: p['device_id'] as String));
        }
      }
    }
    return SiteConfig(
      site: site,
      simSlots: simSlots,
      attachedPhones: phones,
      homePc: HomePcConfig(url: url, token: token),
    );
  }

  /// Resolves a `${VAR_NAME}` substring against [env]. If the var is
  /// not set, throws — fail-loud rather than silently sending an
  /// empty token.
  static String _interpolateEnv(String value, Map<String, String> env) {
    final pattern = RegExp(r'\$\{([A-Z_][A-Z0-9_]*)\}');
    return value.replaceAllMapped(pattern, (match) {
      final name = match.group(1)!;
      final v = env[name];
      if (v == null || v.isEmpty) {
        throw ArgumentError(
          'site config: env var `$name` referenced in YAML is not set',
        );
      }
      return v;
    });
  }
}

/// Default environment lookup using [Platform.environment]. Made
/// pluggable so tests can pass an explicit map and avoid leaking host
/// state.
class _PlatformEnv with MapMixin<String, String> {
  const _PlatformEnv();
  @override
  String? operator [](Object? key) =>
      key is String ? Platform.environment[key] : null;
  @override
  void operator []=(String key, String value) =>
      throw UnsupportedError('env is read-only');
  @override
  void clear() => throw UnsupportedError('env is read-only');
  @override
  Iterable<String> get keys => Platform.environment.keys;
  @override
  String? remove(Object? key) => throw UnsupportedError('env is read-only');
}
