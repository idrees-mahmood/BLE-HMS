// Bundle manifest data model — what `manifest.json` carries inside
// the evidence bundle exported by `BundleAssembler`.
//
// Why value types here instead of just a `Map<String, Object?>`:
//   1. Strong typing forces the route handler to think about every
//      field at assembly time — a missing `topology` is a compile
//      error, not a "TODO" in the dashboard's bundle download
//      preview.
//   2. Reproducibility depends on
//      manifest.json being well-shaped. A typed model + tests pin
//      the wire shape against accidental drift.
//   3. The route handler constructs these directly
//      from `RunMetadata` + `RunRegistry` — easier to read than a
//      bag-of-maps pipeline.

import 'package:harness_shared/shared.dart';

class BundleScenario {
  final String id;
  final String sourcePath;
  final String metadataName;

  const BundleScenario({
    required this.id,
    required this.sourcePath,
    required this.metadataName,
  });

  Map<String, Object?> toJson() => {
        'id': id,
        'source_path': sourcePath,
        'metadata_name': metadataName,
      };
}

class BundleSite {
  final String site;
  final String? laptopId;
  final List<String> attachedPhones;
  final String? esp32;

  const BundleSite({
    required this.site,
    this.laptopId,
    this.attachedPhones = const [],
    this.esp32,
  });

  Map<String, Object?> toJson() => {
        'site': site,
        if (laptopId != null) 'laptop_id': laptopId,
        'attached_phones': attachedPhones,
        if (esp32 != null) 'esp32': esp32,
      };
}

class BundleAssertions {
  final int passed;
  final int failed;

  const BundleAssertions({required this.passed, required this.failed});

  int get total => passed + failed;

  Map<String, Object?> toJson() => {
        'passed': passed,
        'failed': failed,
        'total': total,
      };
}

class BundleToolVersions {
  /// Director git sha at run-time. Empty string is acceptable — the
  /// dashboard renders 'unknown' when missing.
  final String director;

  /// Site_runner git sha as advertised in `WsRegister.toolVersion`.
  /// May vary by site (different laptops, different builds). The
  /// aggregate field carries one representative version; the per-
  /// site map gives the full picture.
  final String siteRunner;
  final Map<String, String> siteRunnerPerSite;

  const BundleToolVersions({
    required this.director,
    required this.siteRunner,
    this.siteRunnerPerSite = const {},
  });

  Map<String, Object?> toJson() => {
        'director': director,
        'site_runner': siteRunner,
        'site_runner_per_site': siteRunnerPerSite,
      };
}

class BundleManifest {
  final String testId;
  final DateTime generatedAt;
  final BundleScenario scenario;
  final RunTopology topology;
  final List<BundleSite> sites;
  final DateTime startedAt;
  final DateTime? endedAt;
  final bool aborted;
  final String? abortReason;
  final BundleAssertions assertions;
  final BundleToolVersions toolVersions;

  const BundleManifest({
    required this.testId,
    required this.generatedAt,
    required this.scenario,
    required this.topology,
    required this.sites,
    required this.startedAt,
    this.endedAt,
    this.aborted = false,
    this.abortReason,
    required this.assertions,
    required this.toolVersions,
  });

  Map<String, Object?> toJson() => {
        'test_id': testId,
        'generated_at': generatedAt.toUtc().toIso8601String(),
        'scenario': scenario.toJson(),
        'topology': topology.name,
        'sites': sites.map((s) => s.toJson()).toList(),
        'started_at_ms': startedAt.millisecondsSinceEpoch,
        if (endedAt != null) 'ended_at_ms': endedAt!.millisecondsSinceEpoch,
        'aborted': aborted,
        if (abortReason != null) 'abort_reason': abortReason,
        'assertions': assertions.toJson(),
        'tool_versions': toolVersions.toJson(),
      };
}
