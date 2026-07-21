/// Pure computation: given a scenario's role metadata and the
/// currently-known site snapshots, decide whether the scenario can run
/// right now and, if not, list the human-readable reasons.
///
/// Consumed by the `/api/scenarios` route to annotate each entry with
/// `fit: {fits, reasons}` so the dashboard can grey out unfittable
/// scenarios without launching them.
///
/// This is the *advisory* counterpart to
/// [assignRolesToSites]'s [NoCapacity] / [NoSiteAvailable] — both walk
/// the same constraints but `computeFit` never throws; it returns a
/// reasons list. They must stay in sync: any rule added here should
/// have a corresponding shortfall in `assignRolesToSites`.
library;

import 'site_snapshot.dart';

/// Result of a single fit computation. Serialised inline on each
/// `/api/scenarios` entry as `fit: { fits, reasons }`.
class FitResult {
  final bool fits;
  final List<String> reasons;

  const FitResult({required this.fits, required this.reasons});

  Map<String, Object?> toJson() => {
        'fits': fits,
        'reasons': reasons,
      };
}

/// Compute fit for a scenario.
///
/// [roles] is the scenario's `roles` list as it appears in the
/// `/api/scenarios` JSON — each entry must carry at least `site` and
/// `kind` (additional keys are ignored).
///
/// [snapshots] is keyed by site label. A site missing from the map
/// counts as "not connected"; a site present but with `connected=false`
/// also counts as not connected.
FitResult computeFit({
  required List<Map<String, Object?>> roles,
  required Map<String, SiteSnapshot> snapshots,
}) {
  final reasons = <String>[];

  // Group roles by site, then by kind, so we can compare against
  // simSlots in a single pass.
  final perSite = <String, Map<String, int>>{};
  for (final r in roles) {
    final site = r['site']! as String;
    final kind = r['kind']! as String;
    perSite
        .putIfAbsent(site, () => <String, int>{})
        .update(kind, (v) => v + 1, ifAbsent: () => 1);
  }

  // Iterate in role-declaration order (which equals perSite insertion
  // order) so the reasons list is deterministic per scenario.
  for (final entry in perSite.entries) {
    final site = entry.key;
    final snap = snapshots[site];
    if (snap == null || !snap.connected) {
      reasons.add('site $site not connected');
      continue;
    }
    final sims = entry.value['sim'] ?? 0;
    if (sims > snap.simSlots) {
      reasons.add(
          'site $site has $sims sim roles, only ${snap.simSlots} slots');
    }
    if (sims > 0 && snap.availableEsps.isEmpty) {
      reasons.add('site $site needs ESP32, none scanned');
    }
  }

  return FitResult(fits: reasons.isEmpty, reasons: reasons);
}
