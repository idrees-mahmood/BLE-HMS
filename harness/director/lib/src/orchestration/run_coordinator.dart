/// PREPARE → BEGIN → END state machine.
///
/// Given a [RunRegistry] (which tracks who is registered and who has
/// replied READY), the [RunCoordinator] drives the high-level lifecycle
/// of a single test:
///
///   1. `prepare(testId, metadata)` validates that every site mentioned
///      in the scenario metadata has a registered laptop. It does NOT
///      issue any WS messages itself in this phase — run coordination
///      will wire that into [ConnectionHandler]. The check returns a
///      [PrepareResult] so the caller can decide whether to proceed.
///   2. `begin(testId, anchorWallTimeMs)` emits a [WsBegin] to every
///      registered laptop addressed by the scenario. Errors with
///      [StateError] if begin has already fired for [testId].
///   3. `step(testId, step)` emits a [WsStep] to all laptops
///      addressed by [testId].
///   4. `end(testId)` emits a [WsEnd] to all laptops and clears the
///      run from the registry.
///   5. `launch(scenarioId, topology, {idempotencyKey})` implements the
///      full seven-step orchestration flow, composing the
///      ScenarioLookup, assignRolesToSites, SqliteStore, WsPrepare, and
///      WsBegin into one atomic async operation.
///
/// Laptops are addressed via a pluggable [LaptopChannel] map. In the
/// real server the channel is the WebSocket `send` adapter; tests can
/// wire fakes to capture outgoing frames without spinning up a
/// socket.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:harness_scenarios/scenarios.dart' as sc;
import 'package:harness_shared/shared.dart';
import 'package:sqlite3/sqlite3.dart';

import '../sqlite_store.dart';
import 'action_scheduler.dart';
import 'assertion_bridge.dart';
import 'launch_result.dart';
import 'query_dispatcher.dart';
import 'run_metadata.dart';
import 'run_registry.dart';
import 'scenario_loader.dart';
import 'scenario_watcher.dart';
import 'site_assignment.dart';

/// A pipe by which the coordinator sends a [WsMessage] to one
/// laptop. The implementation is responsible for serialising and
/// flushing to its underlying transport.
typedef LaptopChannel = void Function(WsMessage msg);

/// Lookup callback used by [RunCoordinator.launch] to resolve a
/// scenario name to a [ScenarioEntry]. In production this is wired
/// to `scenarioWatcher.byName`; in tests a plain closure suffices,
/// avoiding the need to construct a full [ScenarioWatcher].
typedef ScenarioLookup = ScenarioEntry? Function(String scenarioId);

/// Lookup callback used by [RunCoordinator] to resolve a scenario name
/// to its executable [sc.Scenario] (with full step / action timeline).
/// Returning null means "no executable form available" — the coordinator
/// will skip instantiating an [ActionScheduler] for that run, falling
/// back to the seed-plan-driven behaviour the laptop already runs on
/// its own (no director-side action dispatch). The production server
/// can wire this once `dart run scenario.dart --emit-actions` is in
/// place; tests inject a closure that returns a literal [sc.Scenario].
typedef ScenarioBuilderLookup = sc.Scenario? Function(String scenarioId);

/// Outcome of a `prepare(...)` call.
class PrepareResult {
  /// True only when every scenario site has a registered laptop AND
  /// (after laptops reply) every site has marked READY. The readiness check is best-effort: if no laptop has yet
  /// replied READY at the time of the call, [notReadySites] will
  /// contain those sites and [ok] will be false. Callers that want to
  /// wait for READY frames should poll or hook into the registry.
  final bool ok;

  /// (site,kind) tuples in the scenario without a registered laptop.
  /// Stored as `"site:kind"` strings for diagnostic display.
  final List<String> missingSites;

  /// Sites that have a registered laptop but have not yet replied
  /// READY for this test_id.
  final List<String> notReadySites;

  const PrepareResult({
    required this.ok,
    required this.missingSites,
    required this.notReadySites,
  });
}

/// Opaque record of an in-progress launch — held from step 5 until
/// step 7 so the failure branch can cleanly tear down the store.
class _ActiveLaunch {
  final SqliteStore store;
  final List<String> sites;

  _ActiveLaunch({required this.store, required this.sites});
}

int _defaultNowMs() => DateTime.now().millisecondsSinceEpoch;

String _defaultNewTestId(String scenarioId, int nowMs) {
  final dt = DateTime.fromMillisecondsSinceEpoch(nowMs, isUtc: true);
  // e.g. "20260522T143015"
  final iso = dt.toIso8601String().replaceAll(':', '').split('.').first;
  final suffix = (nowMs.hashCode & 0xFFFF).toRadixString(16).padLeft(4, '0');
  return '$scenarioId-$iso-$suffix';
}

/// Coordinates PREPARE/BEGIN/END for one director instance.
class RunCoordinator {
  final RunRegistry registry;

  /// Per-site send adapter. The coordinator looks up the channel for
  /// each site addressed by a scenario and pushes the relevant
  /// [WsMessage]. In tests, supply fakes that record outgoing frames.
  final Map<String, LaptopChannel> channels;

  /// Resolves a scenario name to a [ScenarioEntry]. Wired to
  /// `scenarioWatcher.byName` in production; inject a plain closure
  /// in tests.
  final ScenarioLookup scenarioLookup;

  /// Resolves a scenario name to an executable [sc.Scenario]. Optional —
  /// when null (or when it returns null) the coordinator simply doesn't
  /// instantiate an [ActionScheduler] for the run. See typedef docs.
  final ScenarioBuilderLookup? scenarioBuilderLookup;

  /// Root directory where per-test SQLite databases are created.
  /// Passed to [SqliteStore.openForTest] during [launch].
  final String dbDir;

  /// Clock provider — injectable for deterministic tests.
  final int Function() nowMs;

  /// Test-id minter — injectable for deterministic tests.
  final String Function(String scenarioId, int nowMs) _newTestId;

  /// How long (ms) to wait for all sites to reply [WsPrepareResult]
  /// before treating silent sites as failures.
  final int prepareTimeoutMs;

  /// Maximum number of entries in the idempotency cache.
  final int idempotencyCacheSize;

  /// Padding (ms) added to the convergence budget when computing the
  /// auto-end deadline. Accounts for the subprocess-per-SimPhoneNode
  /// worker mode where each child process takes ~5–10s to launch
  /// Flutter, init flutter_reactive_ble, and reach Ready before any
  /// scenario step can run. Without this padding, scenarios with
  /// tight convergence budgets auto-end before workers finish
  /// warming up.
  final int subprocessWarmupMs;

  /// test_ids that have already had `begin(...)` issued.
  final Set<String> _begunTests = <String>{};

  /// Per-test snapshot of which sites the scenario addresses. We
  /// remember this at PREPARE time so BEGIN/STEP/END know whom to
  /// page even after the metadata reference is dropped.
  final Map<String, List<String>> _sitesByTest = {};

  /// Per-(testId, site) Completers awaiting [WsPrepareResult] frames.
  /// Populated in step 6 of [launch]; resolved via [handlePrepareResult].
  final Map<String, Map<String, Completer<WsPrepareResult>>> _pendingPrepare =
      {};

  /// Active launch records, keyed by testId. Holds the open
  /// [SqliteStore] reference so the failure path in step 7 can tear
  /// it down cleanly.
  final Map<String, _ActiveLaunch> _activeLaunches = {};

  /// Idempotency cache. Insertion-ordered so the eviction
  /// heuristic is simple: when over capacity, remove the first key.
  final LinkedHashMap<String, LaunchResult> _idempotencyCache = LinkedHashMap();

  /// Per-test [ActionScheduler] instances. Populated on a successful
  /// launch (when an executable [sc.Scenario] is available via
  /// [scenarioBuilderLookup]); torn down in [end] / abort paths. Per
  /// run-state transitions.
  final Map<String, ActionScheduler> _schedulers = {};

  /// Per-test auto-end timer. Set in [_maybeInstallScheduler] to fire
  /// at `lastStepMs + maxConvergenceBudgetMs`. Cancelled in [end] so
  /// an operator-driven abort doesn't double-fire end().
  final Map<String, Timer> _autoEndTimers = {};

  /// Per-test query dispatchers — populated alongside the action
  /// scheduler in [_maybeInstallScheduler]. Used by the HTTP
  /// `/api/runs/<id>/inspect/<deviceId>?kind=…` route (Database
  /// Inspector panel) to surface live phone-DB state in the dashboard.
  final Map<String, QueryDispatcher> _queryDispatchers = {};

  /// Direct query handle for the dashboard's DB Inspector. Returns
  /// null if no run is active under [testId] or if no scheduler /
  /// query dispatcher was installed (e.g. legacy laptop-driven
  /// scenarios that have no scenarioBuilderLookup).
  QueryDispatcher? queryDispatcherFor(String testId) =>
      _queryDispatchers[testId];

  /// Inbound WsQueryResponse from any site, routed by ConnectionHandler.
  /// Fans out to all active dispatchers — correlationIds are globally
  /// unique so only the matching one resolves.
  void onQueryResponse(WsQueryResponse res) {
    for (final d in _queryDispatchers.values) {
      d.onResponse(res);
    }
  }

  /// Per-test cached site→assignments map. Stashed when launch ships
  /// `WsPrepare` so the scheduler-instantiation path on `WsBegin` can
  /// recover the role-to-device mapping without re-running
  /// [assignRolesToSites]. Cleared in [end].
  final Map<String, Map<String, List<RoleAssignment>>> _assignmentsByTest = {};

  /// Per-test scenarioId remembered at launch time so the end/abort
  /// paths can look up scenario info without re-deriving from testId.
  final Map<String, String> _scenarioIdByTest = {};

  /// Cached most-recent [RunStateSnapshot] per testId. Populated on
  /// every notify so [end]'s aborted/ended snapshot can preserve the
  /// fields from begin (topology, startedAt, scenarioStep) instead
  /// of pushing a sparse "ended only" snapshot that wipes them out
  /// on the dashboard. Cleared in [end].
  final Map<String, RunStateSnapshot> _lastSnapshotByTest = {};

  void _pushSnapshot(RunStateSnapshot s) {
    final tid = s.testId;
    if (tid != null) _lastSnapshotByTest[tid] = s;
    onRunStateChange?.call(s);
  }

  /// Notify callback fired with a [RunStateSnapshot] whenever the
  /// active-run lifecycle transitions (launch start, abort, etc.).
  /// Public so the dashboard hub can late-bind after construction;
  /// see [RunRegistry.onChanged] for the same pattern.
  void Function(RunStateSnapshot)? onRunStateChange;

  RunCoordinator({
    required this.registry,
    required this.channels,
    required this.scenarioLookup,
    required this.dbDir,
    this.scenarioBuilderLookup,
    int Function()? nowMs,
    String Function(String scenarioId, int nowMs)? newTestId,
    this.prepareTimeoutMs = 15000,
    this.idempotencyCacheSize = 32,
    this.subprocessWarmupMs = 10000,
    this.onRunStateChange,
  })  : nowMs = nowMs ?? _defaultNowMs,
        _newTestId = newTestId ?? _defaultNewTestId;

  // ───────────────────────────────────────────────────────────────────────────
  // ActionScheduler wiring (ActionScheduler integration)
  // ───────────────────────────────────────────────────────────────────────────

  /// Public read accessor for the test's installed [ActionScheduler],
  /// or `null` if none was instantiated (no builder lookup wired, or
  /// the run hasn't reached BEGIN yet).
  ActionScheduler? schedulerFor(String testId) => _schedulers[testId];

  /// Connection-handler hook. Called after a batch of events containing
  /// at least one `digest_announced` event has been persisted to the
  /// per-test store. Computes live convergence over the current event
  /// set and, if every participating role's latest per-table digest
  /// agrees, fires [end] immediately. Auto-end stays as the fallback
  /// for runs that NEVER converge.
  ///
  /// Convergence criteria:
  ///   1. The number of distinct devices that have ever emitted a
  ///      digest is at least the expected role count for the test
  ///      (otherwise an early single-device announce would trivially
  ///      "converge" before peers join).
  ///   2. For every table any device has emitted a digest on, every
  ///      device that ever emitted on that table has the SAME latest
  ///      hash. Empty hash counts — empty=empty across devices is
  ///      still agreement.
  ///
  /// No-op when the test has no installed scheduler (e.g. a metadata-
  /// only scenario), when assignments aren't available, or when the
  /// per-test DB can't be opened. Errors are swallowed because this
  /// runs on the hot persist path and must never break event ingestion.
  void onDigestPersisted(String testId) {
    try {
      // Skip if test is no longer active — end() is idempotent but
      // doing the DB roundtrip on every event for ended tests is
      // wasteful. Also skip if the production wiring didn't install a
      // scheduler (no builder, etc.) — those runs use the older
      // laptop-driven flow and we should not preempt their end path.
      if (!_schedulers.containsKey(testId)) return;
      final assignments = _assignmentsByTest[testId];
      if (assignments == null) return;
      final expectedRoles =
          assignments.values.fold<int>(0, (acc, list) => acc + list.length);
      if (expectedRoles == 0) return;
      if (_isConverged(testId, expectedRoles)) {
        stderr.writeln(
            '[run_coordinator] live convergence detected for testId=$testId '
            '($expectedRoles roles agree on all tables) — '
            'ending early instead of waiting for auto-end timer');
        end(testId);
      }
    } catch (e, st) {
      // Hot path — never break event ingestion.
      stderr.writeln(
          '[run_coordinator] onDigestPersisted($testId) threw: $e\n$st');
    }
  }

  /// Live equivalent of [ConvergesWithin]'s convergence check: reads
  /// digest_announced events from the per-test store, builds the
  /// latest per-(device,table) hash, and returns true iff every table
  /// any device has touched has matching hashes across every device
  /// that ever touched it, AND the number of distinct devices that
  /// have emitted at least one digest is at least [expectedRoles].
  bool _isConverged(String testId, int expectedRoles) {
    final dbPath = '$dbDir/events_$testId.db';
    if (!File(dbPath).existsSync()) return false;
    final db = sqlite3.open(dbPath);
    try {
      final rows = db.select(
        "SELECT device_id, payload FROM events "
        "WHERE test_id = ? AND event_type = 'digest_announced' "
        "ORDER BY wall_time_ms, id",
        <Object?>[testId],
      );
      if (rows.isEmpty) return false;
      // table -> device -> latest hash (order-by above guarantees the
      // last assignment per (table, device) is the freshest emit).
      final latest = <String, Map<String, String>>{};
      final devices = <String>{};
      for (final r in rows) {
        final device = r['device_id'] as String;
        devices.add(device);
        final payloadRaw = r['payload'] as String?;
        if (payloadRaw == null) continue;
        final Map<String, Object?> p;
        try {
          p = jsonDecode(payloadRaw) as Map<String, Object?>;
        } catch (_) {
          continue;
        }
        final table = p['table'] as String?;
        final hash = p['hash'] as String?;
        if (table == null || hash == null) continue;
        latest.putIfAbsent(table, () => <String, String>{})[device] = hash;
      }
      if (devices.length < expectedRoles) return false;
      for (final perDev in latest.values) {
        // Every device that ever touched this table must have a hash
        // (true here since we recorded every (device, table) emit),
        // and all hashes must be equal.
        if (perDev.values.toSet().length != 1) return false;
      }
      return true;
    } finally {
      db.dispose();
    }
  }

  /// Connection-handler hook. Forwards a [WsActionResponse] to every
  /// in-flight scheduler — `correlationId`s are globally unique so at
  /// most one scheduler will own it; the others no-op on miss.
  void onActionResponse(WsActionResponse res) {
    for (final s in _schedulers.values) {
      s.onResponse(res);
    }
  }

  /// Connection-handler hook. Forwards a [WsRoleJoined] to the scheduler
  /// for the announced test_id (if any).
  void onRoleJoined(WsRoleJoined msg) {
    _schedulers[msg.testId]?.onRoleJoined(
      msg.roleId,
      joinedAtMs: msg.joinedAtMs,
    );
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Existing PREPARE / BEGIN / STEP / END methods — untouched.
  // ───────────────────────────────────────────────────────────────────────────

  /// Phase 1 of the lifecycle. Validates that every scenario site has
  /// a registered laptop and reports any sites that haven't yet
  /// replied READY for [testId].
  PrepareResult prepare(String testId, ScenarioMetadata metadata) {
    final missing = <String>[];
    final notReady = <String>[];
    final scenarioSites = metadata.sites;
    _sitesByTest[testId] = scenarioSites;
    for (final r in metadata.roles) {
      if (registry.laptopFor(r.site) == null) {
        missing.add('${r.site}:${r.kind.name}');
      }
    }
    final activeRun = registry.runFor(testId);
    for (final site in scenarioSites) {
      if (registry.laptopFor(site) == null) continue; // already in missing
      if (activeRun == null || !activeRun.isReady(site)) {
        notReady.add(site);
      }
    }
    return PrepareResult(
      ok: missing.isEmpty && notReady.isEmpty,
      missingSites: List.unmodifiable(missing),
      notReadySites: List.unmodifiable(notReady),
    );
  }

  /// Phase 2 of the lifecycle. Pushes [WsBegin] to every laptop
  /// addressed by the scenario for [testId].
  ///
  /// Throws [StateError] if `begin` has already fired for [testId]
  /// or if `prepare(...)` was never called.
  void begin(String testId, int anchorWallTimeMs) {
    if (_begunTests.contains(testId)) {
      throw StateError('begin already issued for test_id=$testId');
    }
    final sites = _sitesByTest[testId];
    if (sites == null) {
      throw StateError(
        'begin called before prepare for test_id=$testId',
      );
    }
    final msg = WsBegin(testId: testId, anchorWallTimeMs: anchorWallTimeMs);
    for (final site in sites) {
      final ch = channels[site];
      if (ch != null) ch(msg);
    }
    _begunTests.add(testId);
  }

  /// Push a [WsStep] transition to every addressed laptop.
  void step(String testId, String stepName) {
    final sites = _sitesByTest[testId];
    if (sites == null) {
      throw StateError(
        'step called before prepare for test_id=$testId',
      );
    }
    final msg = WsStep(testId: testId, step: stepName);
    for (final site in sites) {
      final ch = channels[site];
      if (ch != null) ch(msg);
    }
  }

  /// Final phase. Pushes [WsEnd] to every addressed laptop and clears
  /// state from the registry. Idempotent — calling end on an already
  /// ended (or never begun) test is a no-op.
  ///
  /// [aborted] flips the persisted `aborted` flag and the WsEnd
  /// envelope; used by the WsRoleLeft path so a run
  /// that ends because a role failed is not accidentally reported PASS.
  void end(String testId, {bool aborted = false, String? abortReason}) {
    stderr.writeln('[run_coordinator] end() called for testId=$testId '
        'aborted=$aborted${abortReason != null ? " reason=$abortReason" : ""}\n'
        '  caller stack:\n${StackTrace.current.toString().split("\n").take(6).join("\n")}');
    final sites = _sitesByTest.remove(testId);
    _begunTests.remove(testId);
    registry.clearRun(testId);
    registry.markRunEnded(testId);

    // Tear down the ActionScheduler if one was installed for this run.
    // dispose() is effectively synchronous (cancels timers, clears
    // maps) so the unawaited Future is safe; end() itself stays sync to
    // preserve its callers' expectations.
    final sched = _schedulers.remove(testId);
    if (sched != null) {
      // ignore: unawaited_futures
      sched.dispose();
    }
    // Cancel the auto-end timer if the run was ended early (operator
    // abort, WsRoleLeft). Without this the timer would still fire and
    // call end() again on an already-ended test — second call is a
    // no-op but generates a misleading "auto-end firing" log.
    _autoEndTimers.remove(testId)?.cancel();
    // Tear down the query dispatcher (cancels any in-flight inspect
    // calls with StateError so the HTTP route returns 503 instead
    // of hanging).
    final qd = _queryDispatchers.remove(testId);
    if (qd != null) {
      // ignore: unawaited_futures
      qd.dispose();
    }
    _assignmentsByTest.remove(testId);
    _scenarioIdByTest.remove(testId);

    final endedAtMs = nowMs();
    try {
      final store = SqliteStore.openForTest(testId, dbDir: dbDir);
      store.markRunEnded(endedAtMs: endedAtMs, aborted: aborted);
      store.close();
    } catch (_) {
      // Best-effort — the DB may not exist if end() is called for
      // a test that was never fully launched.
    }

    _runAssertionsIfAvailable(testId);

    // Patch the begin-time snapshot (topology, startedAt) rather than
    // replacing it with an ended-only sparse one — otherwise the
    // dashboard renders topology=? after abort and the disabled-once-
    // ended scenario buttons never re-enable.
    final prior = _lastSnapshotByTest.remove(testId);
    final endedAt = DateTime.fromMillisecondsSinceEpoch(endedAtMs, isUtc: true);
    final ended = prior != null
        ? prior.copyWith(
            scenarioStep: aborted ? 'aborted' : 'ended',
            endedAt: endedAt,
            aborted: aborted,
            abortReason: abortReason,
          )
        : RunStateSnapshot(
            testId: testId,
            scenarioStep: aborted ? 'aborted' : 'ended',
            endedAt: endedAt,
            aborted: aborted,
            abortReason: abortReason,
          );
    _pushSnapshot(ended);

    // After a brief grace window let the dashboard's Current Run card
    // show the ABORTED / ENDED badge then auto-clear back to "No
    // active run." by pushing an empty snapshot. Without this the
    // dashboard sits on the ended snapshot indefinitely, which is
    // confusing operator UX when the same Run button you want to
    // click is right below the just-finished card.
    Timer(const Duration(seconds: 4), () {
      _pushSnapshot(const RunStateSnapshot());
    });

    if (sites == null) return;
    final msg =
        WsEnd(testId: testId, aborted: aborted, abortReason: abortReason);
    for (final site in sites) {
      final ch = channels[site];
      if (ch != null) ch(msg);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Seven-step launch flow
  // ───────────────────────────────────────────────────────────────────────────

  /// Execute the full seven-step orchestration flow. Returns a [LaunchResult]
  /// sealed value; the HTTP route maps each subtype to the
  /// appropriate status code (202 / 404 / 409 / 412).
  ///
  /// When [idempotencyKey] is non-null the result is cached:
  /// a duplicate call with the same key returns the cached result
  /// without re-running the flow.
  Future<LaunchResult> launch(
    String scenarioId,
    RunTopology topology, {
    String? idempotencyKey,
  }) async {
    // ── Idempotency cache hit ───────────────────────────────────────────────
    if (idempotencyKey != null) {
      final cached = _idempotencyCache[idempotencyKey];
      if (cached != null) return cached;
    }

    // ── Step 1: resolve scenario ────────────────────────────────────────────
    final entry = scenarioLookup(scenarioId);
    if (entry == null || entry is! ScenarioReady) {
      final result = LaunchNotFound(scenarioId: scenarioId);
      _cacheResult(idempotencyKey, result);
      return result;
    }
    final metadata = entry.metadata;

    // ── Step 2: assign roles to sites ───────────────────────────────────────
    final Map<String, List<RoleAssignment>> assignments;
    try {
      assignments = assignRolesToSites(metadata.roles, registry.laptops);
    } on NoSiteAvailable catch (e) {
      final result = LaunchNoSiteAvailable(
        missing: e.missing,
        availableSites: e.availableSites,
      );
      _cacheResult(idempotencyKey, result);
      return result;
    } on NoCapacity catch (e) {
      final result = LaunchNoCapacity(
        shortfalls: e.shortfalls,
        availableSites: e.availableSites,
      );
      _cacheResult(idempotencyKey, result);
      return result;
    }

    // ── Step 3: mint a test id ──────────────────────────────────────────────
    final testId = _newTestId(scenarioId, nowMs());

    // ── Step 4: conflict check + mark active ────────────────────────────────
    final currentActive = registry.activeTestId;
    if (currentActive != null) {
      // Concurrency guard: refuse the new launch but leave the existing
      // active run's registry/store entry intact (we never started this
      // run's step 5).
      final result = LaunchConflict(activeTestId: currentActive);
      _cacheResult(idempotencyKey, result);
      return result;
    }
    registry.markRunActive(testId);
    final startedAtMs = nowMs();

    // Fire snapshot callback after markRunActive succeeds, before step 5.
    _pushSnapshot(RunStateSnapshot(
      testId: testId,
      topology: topology,
      scenarioStep: 'setup',
      startedAt: DateTime.fromMillisecondsSinceEpoch(startedAtMs, isUtc: true),
    ));

    // ── Step 5: open SQLite store + write initial RunMetadata ───────────────
    final sites = assignments.keys.toList();
    SqliteStore? store;
    try {
      store = SqliteStore.openForTest(testId, dbDir: dbDir);
      store.writeRunMetadata(
        RunMetadata(
          testId: testId,
          scenarioId: scenarioId,
          topology: topology,
          startedAtMs: startedAtMs,
        ),
      );
      _activeLaunches[testId] = _ActiveLaunch(store: store, sites: sites);
    } catch (e) {
      // Step 5 failure: roll back step 4's activeTestId claim so the
      // coordinator isn't permanently stuck on a half-initialised run.
      store?.close();
      registry.markRunEnded(testId);
      rethrow;
    }

    // Stash for the BEGIN-path scheduler bootstrap + end/abort cleanup.
    _assignmentsByTest[testId] = assignments;
    _scenarioIdByTest[testId] = scenarioId;

    // ── Step 6: send WsPrepare to each site, race against timeout ───────────
    final perTestCompleters = <String, Completer<WsPrepareResult>>{};
    _pendingPrepare[testId] = perTestCompleters;

    for (final site in sites) {
      final completer = Completer<WsPrepareResult>();
      perTestCompleters[site] = completer;
      final ch = channels[site];
      if (ch != null) {
        ch(WsPrepare(
          testId: testId,
          assignments: assignments[site]!,
          topology: topology,
        ));
      }
    }

    // Race all completers against the timeout.
    final futures = sites.map((site) async {
      try {
        return await perTestCompleters[site]!
            .future
            .timeout(Duration(milliseconds: prepareTimeoutMs));
      } on TimeoutException {
        // Manufacture a synthetic timeout result.
        return WsPrepareResult(
          testId: testId,
          ok: false,
          devices: const [],
          errors: [
            PrepareError(
              code: 'preflight_timeout',
              message:
                  'site $site did not respond within ${prepareTimeoutMs}ms',
            ),
          ],
        );
      }
    }).toList();

    final results = await Future.wait(futures);

    // Clean up the pending-prepare map now that we have all results.
    _pendingPrepare.remove(testId);

    // ── Step 7: evaluate results ────────────────────────────────────────────
    final failedSites = <FailedSite>[];
    for (var i = 0; i < sites.length; i++) {
      final r = results[i];
      if (!r.ok) {
        failedSites.add(FailedSite(
          site: sites[i],
          devices: r.devices,
          errors: r.errors,
        ));
      }
    }

    final launch = _activeLaunches.remove(testId)!;

    if (failedSites.isEmpty) {
      // All ok — send WsBegin to each site and return success.
      final beginMsg = WsBegin(
          testId: testId, anchorWallTimeMs: nowMs(), topology: topology);
      for (final site in sites) {
        final ch = channels[site];
        if (ch != null) ch(beginMsg);
      }

      // Spin up the ActionScheduler if the production wiring supplied a
      // builder lookup AND it can resolve this scenario. Otherwise we
      // silently skip — the older path (laptop-driven seed plan) keeps
      // working for scenarios that don't yet have an executable form.
      _maybeInstallScheduler(testId, scenarioId, assignments);

      // Close the launch-time store handle; the file persists on disk
      // and ConnectionHandler._persist will re-open by testId for events,
      // and the natural end-of-run path re-opens for markRunEnded. This
      // matches the abort branch's cleanup discipline; without it, every
      // successful launch leaks one SQLite file handle for the run's
      // lifetime.
      launch.store.close();
      final launchedSites = sites
          .map((s) => LaunchedSite(
                site: s,
                roleCount: assignments[s]!.length,
              ))
          .toList();
      final result = LaunchLaunched(testId: testId, sites: launchedSites);
      _cacheResult(idempotencyKey, result);
      return result;
    } else {
      // At least one site failed preflight — abort.
      final abortReason = _buildAbortReason(failedSites);
      final endedAtMs = nowMs();
      launch.store.markRunEnded(
        endedAtMs: endedAtMs,
        aborted: true,
        abortReason: abortReason,
      );
      launch.store.close();
      registry.markRunEnded(testId);

      // Clean up stash and (defensively) any scheduler. In the abort
      // branch we never reached the WsBegin path, so the scheduler
      // map shouldn't contain this testId — but disposing
      // unconditionally keeps the cleanup uniform with the end() path.
      await _schedulers.remove(testId)?.dispose();
      _assignmentsByTest.remove(testId);
      _scenarioIdByTest.remove(testId);

      // Fire abort snapshot callback after markRunEnded.
      _lastSnapshotByTest.remove(testId);
      _pushSnapshot(RunStateSnapshot(
        testId: testId,
        topology: topology,
        scenarioStep: 'aborted',
        startedAt:
            DateTime.fromMillisecondsSinceEpoch(startedAtMs, isUtc: true),
        endedAt: DateTime.fromMillisecondsSinceEpoch(endedAtMs, isUtc: true),
        aborted: true,
        abortReason: abortReason,
      ));

      final result = LaunchAborted(testId: testId, failedSites: failedSites);
      _cacheResult(idempotencyKey, result);
      return result;
    }
  }

  /// Called by [ConnectionHandler] when a [WsPrepareResult] frame
  /// arrives from [site]. Routes it to the matching [Completer] set
  /// up in step 6 of [launch]. Safe to call with unknown test ids
  /// (stale reply after a timeout, etc.) — just a no-op.
  void handlePrepareResult(WsPrepareResult result, String site) {
    final perTest = _pendingPrepare[result.testId];
    if (perTest == null) return;
    final completer = perTest.remove(site);
    if (completer != null && !completer.isCompleted) {
      completer.complete(result);
    }
    // Clean up the outer map once all sites for this test have replied.
    if (perTest.isEmpty) {
      _pendingPrepare.remove(result.testId);
    }
  }

  // ───────────────────────────────────────────────────────────────────────────
  // Helpers
  // ───────────────────────────────────────────────────────────────────────────

  /// Instantiate and start an [ActionScheduler] for [testId] when an
  /// executable scenario is resolvable via [scenarioBuilderLookup].
  /// No-op when the lookup is unwired or returns null — production
  /// rollout can flip this on per scenario without touching the
  /// orchestration contract.
  void _maybeInstallScheduler(
    String testId,
    String scenarioId,
    Map<String, List<RoleAssignment>> assignments,
  ) {
    final lookup = scenarioBuilderLookup;
    if (lookup == null) {
      stderr.writeln(
          '[run_coordinator] scheduler NOT installed for testId=$testId: '
          'scenarioBuilderLookup is null (production wiring missing)');
      return;
    }
    final scenario = lookup(scenarioId);
    if (scenario == null) {
      stderr.writeln(
          '[run_coordinator] scheduler NOT installed for testId=$testId: '
          'scenarioBuilderLookup("$scenarioId") returned null '
          '(scenario not in kScenarioBuilders registry)');
      return;
    }
    stderr.writeln('[run_coordinator] installing scheduler for testId=$testId '
        'scenario=$scenarioId steps=${scenario.steps.length} '
        'expectations=${scenario.expectations.length}');

    // Flatten the per-site assignments into a single role→device map.
    // Falls back to a synthetic `sim-<roleId>` when an assignment lacks
    // a deviceId (the action scheduler's contract requires every
    // role_id in the scenario to resolve).
    final roleToDevice = <int, String>{};
    for (final list in assignments.values) {
      for (final a in list) {
        roleToDevice[a.roleId] = a.deviceId ?? 'sim-${a.roleId}';
      }
    }

    final scheduler = ActionScheduler(
      testId: testId,
      scenario: scenario,
      roleToDevice: roleToDevice,
      // Route outbound action requests through the owning site's
      // channel based on the per-site assignment list. WsActionRequest
      // carries the target deviceId, so reverse-lookup is roleId →
      // site → channel.
      outbound: (m) => _sendActionToOwningSite(testId, m, assignments),
      onOutcome: (corrId, ok, err) =>
          _persistActionOutcome(testId, corrId, ok, err),
      nowMs: nowMs,
    );

    // Register the scheduler in the map BEFORE start() so that any
    // WsRoleJoined that races the lifecycle (e.g. a fast worker spawn
    // beating this code path) lands in scheduler.onRoleJoined instead
    // of being silently dropped by RunCoordinator.onRoleJoined's
    // map-miss branch. The scheduler's own _joined set handles
    // pre-start joins correctly.
    _schedulers[testId] = scheduler;
    // Note: we no longer call scheduler.markImmediateJoins. Even
    // immediate-join roles (joinAtMs null/zero) take real time to
    // become addressable — sim roles wait for the supervisor's worker
    // subprocess to spawn + boot Flutter + send Ready (~3-10s). The
    // supervisor's RoleLifecycle emits WsRoleJoined for every role
    // (immediate or late) the moment its runtime is registered, so
    // every role now waits for that gate. Actions are re-anchored to
    // joinedAtMs + offsetFromAnchorMs preserving relative spacing;
    // the absolute timeline shifts by the role's actual readiness
    // latency, which subprocessWarmupMs already pads in the auto-end
    // budget.
    scheduler.start(startMs: nowMs());
    // Stand up the matching QueryDispatcher so the dashboard's DB
    // Inspector can fire WsQueryRequest into the same per-site
    // channel the action scheduler uses.
    _queryDispatchers[testId] = QueryDispatcher(
      outbound: (req) => _sendActionToOwningSite(testId, req, assignments),
    );
    stderr.writeln('[run_coordinator] scheduler started for testId=$testId '
        'roleToDevice=$roleToDevice (all roles gated on WsRoleJoined)');

    // Auto-end: schedule a graceful end() at
    //   last scenario step + max assertion budget
    // so the dashboard doesn't sit on a fully-completed run forever.
    // For divergence-sync that's T+10 + 40s convergesWithin = T+50.
    final lastStepMs = scenario.steps.isEmpty
        ? 0
        : scenario.steps
            .map((s) => s.at.inMilliseconds)
            .reduce((a, b) => a > b ? a : b);
    final budgetMs = _maxConvergenceBudgetMs(scenario);
    final autoEndAfterMs = lastStepMs + budgetMs + subprocessWarmupMs;
    if (autoEndAfterMs > 0) {
      stderr
          .writeln('[run_coordinator] auto-end scheduled for testId=$testId at '
              'T+${autoEndAfterMs}ms (lastStep=$lastStepMs + budget=$budgetMs'
              ' + warmup=${subprocessWarmupMs}ms)');
      _autoEndTimers[testId] = Timer(
        Duration(milliseconds: autoEndAfterMs),
        () {
          // Only fire if the run is still active — if operator
          // already aborted, end() is a no-op anyway but logging is
          // misleading otherwise.
          if (_schedulers.containsKey(testId)) {
            stderr
                .writeln('[run_coordinator] auto-end firing for testId=$testId '
                    '(scenario duration + convergence budget elapsed)');
            end(testId);
          }
        },
      );
    }
  }

  /// Largest convergence-related budget (ms) from the scenario's
  /// assertion list. Examines ConvergesWithin + EndToEndLatencyP{50,99}
  /// — the assertions whose deadline drives when "the run is done".
  /// Returns 30000 (30s) as a sensible default if no budget assertions
  /// are present, so even a budget-less scenario auto-ends eventually.
  int _maxConvergenceBudgetMs(sc.Scenario scenario) {
    var max = 0;
    for (final a in scenario.expectations) {
      final d = a.describe();
      final name = d['primitive'] as String?;
      final params = (d['params'] as Map?)?.cast<String, Object?>() ?? const {};
      switch (name) {
        case 'ConvergesWithin':
          final ms = params['duration_ms'] as int?;
          if (ms != null && ms > max) max = ms;
        case 'EndToEndLatencyP99':
        case 'EndToEndLatencyP50':
          final ms = params['under_ms'] as int?;
          if (ms != null && ms > max) max = ms;
      }
    }
    return max > 0 ? max : 30000;
  }

  /// Send an outbound action message to the site that owns the target
  /// device. Falls back to broadcasting on every channel for the test
  /// if the per-site assignment doesn't surface the device — this keeps
  /// behaviour conservative for scenarios with sparse deviceId metadata.
  void _sendActionToOwningSite(
    String testId,
    WsMessage msg,
    Map<String, List<RoleAssignment>> assignments,
  ) {
    String? targetDeviceId;
    if (msg is WsActionRequest) targetDeviceId = msg.targetDeviceId;
    if (msg is WsQueryRequest) targetDeviceId = msg.targetDeviceId;
    String? owningSite;
    if (targetDeviceId != null) {
      outer:
      for (final entry in assignments.entries) {
        for (final a in entry.value) {
          if (a.deviceId == targetDeviceId ||
              'sim-${a.roleId}' == targetDeviceId) {
            owningSite = entry.key;
            break outer;
          }
        }
      }
    }
    if (owningSite != null) {
      final ch = channels[owningSite];
      if (ch != null) ch(msg);
      return;
    }
    // Fallback: broadcast to all sites participating in this test.
    for (final site in assignments.keys) {
      final ch = channels[site];
      if (ch != null) ch(msg);
    }
  }

  /// V1 outcome sink — stderr log only. The AssertionRunner doesn't
  /// consume action outcomes today; persistence (events_TESTID.db row)
  /// can land later without changing this interface.
  void _persistActionOutcome(
    String testId,
    String correlationId,
    bool ok,
    WsErrorBody? error,
  ) {
    if (ok) {
      stderr.writeln(
        '[run_coordinator] action ok testId=$testId corrId=$correlationId',
      );
    } else {
      final code = error?.code ?? '<unknown>';
      final msg = error?.message ?? '';
      stderr.writeln(
        '[run_coordinator] action fail testId=$testId '
        'corrId=$correlationId code=$code msg=$msg',
      );
    }
  }

  void _runAssertionsIfAvailable(String testId) {
    try {
      final scenarioId = _extractScenarioId(testId);
      if (scenarioId == null) return;
      final entry = scenarioLookup(scenarioId);
      if (entry is! ScenarioReady) return;

      final result = runAssertions(
        testId: testId,
        dbDir: dbDir,
        metadata: entry.metadata,
      );
      result.db.dispose();
    } catch (_) {
      // Best-effort — don't block the end path.
    }
  }

  static String? _extractScenarioId(String testId) {
    final parts = testId.split('-');
    for (var i = 0; i < parts.length; i++) {
      if (parts[i].length == 4 && parts[i].startsWith('20')) {
        return parts.sublist(0, i).join('-');
      }
    }
    return null;
  }

  /// Store [result] in the idempotency cache keyed by [key]. Evicts
  /// the oldest entry when over [idempotencyCacheSize].
  ///
  /// Only caches outcomes that started a run (LaunchLaunched, LaunchAborted).
  /// Error outcomes (LaunchNotFound, LaunchNoSiteAvailable, LaunchConflict)
  /// are deliberately NOT cached so the operator can retry after fixing the
  /// underlying issue (e.g. registering the missing laptop, waiting for the
  /// conflicting run to end, or pushing a corrected scenario file). The cache's
  /// load-bearing purpose is the dashboard's double-click race against
  /// activeTestId — which only matters for outcomes that actually started a run.
  void _cacheResult(String? key, LaunchResult result) {
    if (key == null) return;
    // Only cache outcomes that started a run (have a real test_id).
    // Error outcomes (LaunchNotFound, LaunchNoSiteAvailable,
    // LaunchConflict) are deliberately NOT cached so the operator can
    // retry after fixing the underlying issue (e.g. registering the
    // missing laptop, waiting for the conflicting run to end, or
    // pushing a corrected scenario file).
    if (result is! LaunchLaunched && result is! LaunchAborted) {
      return;
    }
    // Re-insert at the end to simulate LRU promotion on hit.
    _idempotencyCache.remove(key);
    _idempotencyCache[key] = result;
    while (_idempotencyCache.length > idempotencyCacheSize) {
      _idempotencyCache.remove(_idempotencyCache.keys.first);
    }
  }

  String _buildAbortReason(List<FailedSite> failed) {
    final parts = failed.map((f) {
      final codes = f.errors.map((e) => e.code).join(', ');
      return '${f.site}: $codes';
    });
    return 'preflight failed — ${parts.join('; ')}';
  }
}
