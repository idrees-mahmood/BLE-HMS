import 'package:harness_shared/shared.dart' show RoleAssignment;

import 'run_registry.dart' show RegisteredLaptop;
import 'scenario_loader.dart' show RoleMetadata;

/// One missing-site mismatch on the path from a scenario role to a
/// registered laptop. Multiple may surface in one assign() call —
/// see [NoSiteAvailable.missing].
class MissingSite {
  /// Scenario role id (1-based per the DSL).
  final int roleId;

  /// The role's required site label (e.g. 'A', 'B').
  final String site;

  /// The role's required device kind ('sim' | 'phone' | 'esp32').
  final String kind;

  const MissingSite({
    required this.roleId,
    required this.site,
    required this.kind,
  });

  Map<String, Object?> toJson() => {
        'role_id': roleId,
        'site': site,
        'kind': kind,
      };

  @override
  bool operator ==(Object other) =>
      other is MissingSite &&
      other.roleId == roleId &&
      other.site == site &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(roleId, site, kind);

  @override
  String toString() => 'MissingSite(role $roleId @ $site, kind=$kind)';
}

/// Thrown by [assignRolesToSites] when one or more scenario roles
/// reference a site without a registered laptop. The HTTP layer maps
/// this to `409 no_site_available`.
class NoSiteAvailable implements Exception {
  final List<MissingSite> missing;

  /// The set of currently-registered site labels — useful in the
  /// dashboard's failure message ("you have A, B; scenario wants C").
  final List<String> availableSites;

  const NoSiteAvailable({
    required this.missing,
    required this.availableSites,
  });

  @override
  String toString() =>
      'NoSiteAvailable(missing: $missing, available: $availableSites)';
}

/// One capacity mismatch surfaced by [assignRolesToSites] — a site
/// physically exists but can't accommodate what the scenario asks for.
/// Multiple shortfalls may surface in one call; see [NoCapacity].
class CapacityShortfall {
  /// Site label whose capacity is short.
  final String site;

  /// Why: `sim_slots_exceeded` (more sim roles than [RegisteredLaptop.simSlots])
  /// or `no_esp32` (sim role at a site with no scanned ESPs).
  final String reason;

  /// How many roles/devices the scenario wants at this site.
  final int requested;

  /// How many the site can supply.
  final int available;

  const CapacityShortfall({
    required this.site,
    required this.reason,
    required this.requested,
    required this.available,
  });

  Map<String, Object?> toJson() => {
        'site': site,
        'reason': reason,
        'requested': requested,
        'available': available,
      };

  @override
  bool operator ==(Object other) =>
      other is CapacityShortfall &&
      other.site == site &&
      other.reason == reason &&
      other.requested == requested &&
      other.available == available;

  @override
  int get hashCode => Object.hash(site, reason, requested, available);

  @override
  String toString() =>
      'CapacityShortfall($site, reason=$reason, requested=$requested, available=$available)';
}

/// Thrown by [assignRolesToSites] when every required site has a
/// registered laptop but at least one cannot supply the requested
/// devices (sim slots / ESPs). The HTTP layer maps this to
/// `409 no_capacity` parallel to [NoSiteAvailable].
class NoCapacity implements Exception {
  final List<CapacityShortfall> shortfalls;

  /// Currently-registered site labels, mirroring
  /// [NoSiteAvailable.availableSites] so the dashboard's failure modal
  /// can render a consistent "you have A, B; scenario wants …" message.
  final List<String> availableSites;

  const NoCapacity({
    required this.shortfalls,
    required this.availableSites,
  });

  @override
  String toString() =>
      'NoCapacity(shortfalls: $shortfalls, available: $availableSites)';
}

/// Pure assignment: map each `RoleMetadata` to a `RoleAssignment`
/// addressed to the laptop registered for `role.site`. Groups by site
/// so callers (RunCoordinator.launch) can iterate per laptop and send
/// one WsPrepare per site rather than one per role.
///
/// Returns `Map<site, List<RoleAssignment>>` in laptop-registered
/// order (i.e. iterating the result's keys gives a deterministic
/// site ordering: the order they appear in [laptops]).
///
/// Throws [NoSiteAvailable] if any role's site has no entry in
/// [laptops]. All missing roles are collected before throwing so the
/// dashboard's failure modal can show every gap at once.
Map<String, List<RoleAssignment>> assignRolesToSites(
  List<RoleMetadata> roles,
  Map<String, RegisteredLaptop> laptops,
) {
  final missing = <MissingSite>[];
  for (final r in roles) {
    if (!laptops.containsKey(r.site)) {
      missing.add(MissingSite(
        roleId: r.id,
        site: r.site,
        kind: r.kind.name,
      ));
    }
  }
  if (missing.isNotEmpty) {
    throw NoSiteAvailable(
      missing: List.unmodifiable(missing),
      availableSites: List.unmodifiable(laptops.keys),
    );
  }
  // Deterministic ordering: preserve laptops' iteration order at the
  // outer level, role declaration order within each site.
  final result = <String, List<RoleAssignment>>{};
  for (final site in laptops.keys) {
    result[site] = <RoleAssignment>[];
  }
  for (final r in roles) {
    result[r.site]!.add(RoleAssignment(
      roleId: r.id,
      kind: r.kind.name,
      deviceId: r.deviceId,
      joinAtMs: r.joinAtMs,
    ));
  }
  // Drop empty sites — laptop registered but no scenario role uses it.
  result.removeWhere((_, v) => v.isEmpty);

  // Capacity validation: every assigned site must have enough sim slots
  // for its sim roles, and every sim role requires at least one ESP at
  // the site (sims tether to ESPs). Surface every shortfall in one go
  // so the dashboard's failure modal can show the full picture.
  final shortfalls = <CapacityShortfall>[];
  for (final entry in result.entries) {
    final site = entry.key;
    final assignedRoles = entry.value;
    final laptop = laptops[site]!;
    final simCount = assignedRoles.where((r) => r.kind == 'sim').length;
    if (simCount > laptop.simSlots) {
      shortfalls.add(CapacityShortfall(
        site: site,
        reason: 'sim_slots_exceeded',
        requested: simCount,
        available: laptop.simSlots,
      ));
    }
    if (simCount > 0 && laptop.availableEsps.isEmpty) {
      shortfalls.add(CapacityShortfall(
        site: site,
        reason: 'no_esp32',
        requested: 1,
        available: 0,
      ));
    }
  }
  if (shortfalls.isNotEmpty) {
    throw NoCapacity(
      shortfalls: List.unmodifiable(shortfalls),
      availableSites: List.unmodifiable(laptops.keys),
    );
  }

  return result;
}
