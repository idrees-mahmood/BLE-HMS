/// Value types returned by [RunCoordinator.launch] to describe the
/// outcome of a launch attempt.
///
/// The HTTP route layer maps each subtype to its response shape:
///
///   [LaunchLaunched]        → 202  { test_id, sites }
///   [LaunchNotFound]        → 404  { error: "not_found", scenario_id }
///   [LaunchNoSiteAvailable] → 409  { error: "no_site_available", ... }
///   [LaunchNoCapacity]      → 409  { error: "no_capacity", ... }
///   [LaunchConflict]        → 409  { error: "run_in_progress", ... }
///   [LaunchAborted]         → 412  { test_id, failed_sites }
library;

import 'package:harness_shared/shared.dart' show DeviceStatus, PrepareError;

import 'site_assignment.dart' show CapacityShortfall, MissingSite;

/// Sealed base; pattern-match on the subtypes.
sealed class LaunchResult {
  const LaunchResult();
}

// ─────────────────────────────────────────────────────────────────────────────
// Happy path
// ─────────────────────────────────────────────────────────────────────────────

/// [WsBegin] was dispatched to every addressed site. The route layer
/// maps this to HTTP 202.
class LaunchLaunched extends LaunchResult {
  final String testId;
  final List<LaunchedSite> sites;

  const LaunchLaunched({required this.testId, required this.sites});

  @override
  String toString() =>
      'LaunchLaunched(testId: $testId, sites: ${sites.map((s) => s.site).toList()})';
}

/// Per-site summary inside a [LaunchLaunched] response.
class LaunchedSite {
  final String site;
  final int roleCount;

  const LaunchedSite({required this.site, required this.roleCount});
}

// ─────────────────────────────────────────────────────────────────────────────
// Error paths
// ─────────────────────────────────────────────────────────────────────────────

/// The requested scenario name was not found in the watcher. HTTP 404.
class LaunchNotFound extends LaunchResult {
  final String scenarioId;

  const LaunchNotFound({required this.scenarioId});

  @override
  String toString() => 'LaunchNotFound(scenarioId: $scenarioId)';
}

/// One or more scenario roles reference sites with no registered
/// laptop. Maps to HTTP 409 `no_site_available`.
class LaunchNoSiteAvailable extends LaunchResult {
  final List<MissingSite> missing;
  final List<String> availableSites;

  const LaunchNoSiteAvailable({
    required this.missing,
    required this.availableSites,
  });

  @override
  String toString() =>
      'LaunchNoSiteAvailable(missing: $missing, available: $availableSites)';
}

/// One or more required sites are registered but cannot supply the
/// requested capacity (sim slots / ESPs). HTTP 409 'no_capacity'.
class LaunchNoCapacity extends LaunchResult {
  final List<CapacityShortfall> shortfalls;
  final List<String> availableSites;

  const LaunchNoCapacity({
    required this.shortfalls,
    required this.availableSites,
  });

  @override
  String toString() =>
      'LaunchNoCapacity(shortfalls: $shortfalls, available: $availableSites)';
}

/// Another run is already active. HTTP 409 'run_in_progress'.
class LaunchConflict extends LaunchResult {
  final String activeTestId;

  const LaunchConflict({required this.activeTestId});

  @override
  String toString() => 'LaunchConflict(activeTestId: $activeTestId)';
}

/// Preflight failed — one or more sites replied ok=false, or one or
/// more sites never replied within `prepareTimeoutMs` (surfaced with
/// `preflight_timeout` error code). Maps to HTTP 412.
class LaunchAborted extends LaunchResult {
  final String testId;
  final List<FailedSite> failedSites;

  const LaunchAborted({required this.testId, required this.failedSites});

  @override
  String toString() =>
      'LaunchAborted(testId: $testId, failedSites: ${failedSites.map((s) => s.site).toList()})';
}

/// Per-site failure detail inside [LaunchAborted].
class FailedSite {
  final String site;
  final List<DeviceStatus> devices;
  final List<PrepareError> errors;

  const FailedSite({
    required this.site,
    required this.devices,
    required this.errors,
  });
}
