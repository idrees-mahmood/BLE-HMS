/// Tracks which laptops are currently registered with the director,
/// and which test_ids are currently in flight.
///
/// This is a pure value-store — the WebSocket and state-machine glue
/// live in [ConnectionHandler] and [RunCoordinator] respectively.
/// Keeping it transport-agnostic lets unit tests cover register /
/// unregister / ready transitions without spinning up a real socket.
library;

import 'package:harness_shared/shared.dart';

/// One registered site laptop.
class RegisteredLaptop {
  final String site;
  final int simSlots;
  final List<String> attachedPhones;

  /// ESP32 device IDs the laptop's passive BLE scan saw at connect
  /// time. Empty = none / scan didn't run. Used by [assignRolesToSites]
  /// for capacity-aware validation (sim roles require ≥ 1 ESP).
  final List<String> availableEsps;

  const RegisteredLaptop({
    required this.site,
    required this.simSlots,
    required this.attachedPhones,
    this.availableEsps = const [],
  });

  factory RegisteredLaptop.fromRegister(WsRegister r) => RegisteredLaptop(
        site: r.site,
        simSlots: r.simSlots,
        attachedPhones: List.unmodifiable(r.attachedPhones),
        availableEsps: List.unmodifiable(r.availableEsps),
      );
}

/// One in-flight test run. Tracks which sites have replied READY to
/// the PREPARE message — the [RunCoordinator] consults this before
/// firing BEGIN.
class ActiveRun {
  final String testId;
  final Set<String> _readySites = <String>{};

  ActiveRun(this.testId);

  /// Sites that have acknowledged PREPARE with READY, in insertion
  /// order is not preserved (Set semantics) — callers asking "is this
  /// site ready?" should use [isReady].
  Set<String> get readySites => Set.unmodifiable(_readySites);

  bool isReady(String site) => _readySites.contains(site);

  void _markReady(String site) => _readySites.add(site);
}

/// Tracks `Map<String, RegisteredLaptop>` keyed by site, and
/// `Map<String, ActiveRun>` keyed by test_id.
///
/// Methods:
///   - [register] — add or replace a laptop registration.
///   - [markReady] — record that a site has acknowledged PREPARE for
///     a given test_id.
///   - [unregister] — remove a laptop (e.g. on WS disconnect).
class RunRegistry {
  final Map<String, RegisteredLaptop> _laptops = {};
  final Map<String, ActiveRun> _runs = {};
  String? _activeTestId;

  /// Notify callback fired on any change to the registry's externally
  /// observable state (laptops set, active-run marker). Public so the
  /// dashboard hub can late-bind after construction — `DirectorServer`
  /// needs to build the hub *after* the registry exists, then attach
  /// the hub's notify method here.
  void Function()? onChanged;

  RunRegistry({this.onChanged});

  /// Add or replace a laptop registration. A second register for the
  /// same site replaces the first (laptops re-register on reconnect).
  void register(WsRegister r) {
    _laptops[r.site] = RegisteredLaptop.fromRegister(r);
    onChanged?.call();
  }

  /// Returns the laptop registered for [site], or null if none.
  RegisteredLaptop? laptopFor(String site) => _laptops[site];

  /// All currently registered sites, in arbitrary order.
  Iterable<String> get registeredSites => _laptops.keys;

  /// All registered laptops, keyed by site. Returns an unmodifiable
  /// view — callers that need to iterate or look up by site should use
  /// this rather than calling [laptopFor] in a loop.
  Map<String, RegisteredLaptop> get laptops =>
      Map.unmodifiable(_laptops);

  /// Mark [site] as having replied READY to the PREPARE for [testId].
  /// Creates the [ActiveRun] entry on first call for that test.
  void markReady(String site, String testId) {
    final run = _runs.putIfAbsent(testId, () => ActiveRun(testId));
    run._markReady(site);
  }

  /// Returns the [ActiveRun] for [testId], or null if PREPARE hasn't
  /// been issued for it yet.
  ActiveRun? runFor(String testId) => _runs[testId];

  /// Remove a laptop registration (e.g. on WS disconnect).
  /// In-flight runs are preserved — partial telemetry is still
  /// useful — but this site will no longer count as registered.
  void unregister(String site) {
    if (_laptops.remove(site) != null) onChanged?.call();
  }

  /// Clear an [ActiveRun] entry. Called by [RunCoordinator] on END.
  void clearRun(String testId) {
    _runs.remove(testId);
  }

  /// The test_id of the currently-launched run, or `null` if no run
  /// is in flight. Set by `RunCoordinator.launch()` after preflight
  /// succeeds and `WsBegin` is dispatched; cleared by the matching
  /// `clearRun()` / `markRunEnded()` call once the run terminates.
  String? get activeTestId => _activeTestId;

  /// Mark a test_id as the currently-active run. Throws StateError
  /// if a run is already active — caller should map this to a
  /// 409 conflict response.
  void markRunActive(String testId) {
    if (_activeTestId != null) {
      throw StateError('run already active: $_activeTestId');
    }
    _activeTestId = testId;
    onChanged?.call();
  }

  /// Clear the active-run marker. Throws StateError if a *different*
  /// run is active — that's a caller bug worth surfacing loudly,
  /// not silencing. The two legitimate cases stay no-ops:
  ///   - same id: idempotent (safe to call twice).
  ///   - no active run: idempotent (safe to call after the natural
  ///     end already fired).
  /// Anything else means the caller has lost track of which run is
  /// in flight.
  void markRunEnded(String testId) {
    final active = _activeTestId;
    if (active == null) return;       // already cleared, fine
    if (active == testId) {
      _activeTestId = null;
      onChanged?.call();
      return;
    }
    throw StateError(
      'markRunEnded($testId) but active run is $active — caller out of sync',
    );
  }
}
