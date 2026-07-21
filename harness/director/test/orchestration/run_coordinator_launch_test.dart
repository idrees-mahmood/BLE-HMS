/// Tests for [RunCoordinator.launch] and its seven-step orchestration flow.
/// These tests are independent
/// of the existing prepare/begin/step/end tests in run_coordinator_test.dart.
library;

import 'dart:async';
import 'dart:io';

import 'package:harness_director/src/orchestration/launch_result.dart';
import 'package:harness_director/src/orchestration/run_coordinator.dart';
import 'package:harness_director/src/orchestration/run_registry.dart';
import 'package:harness_director/src/orchestration/scenario_loader.dart';
import 'package:harness_director/src/orchestration/scenario_watcher.dart';
import 'package:harness_director/src/sqlite_store.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

// ─────────────────────────────────────────────────────────────────────────────
// Fixtures
// ─────────────────────────────────────────────────────────────────────────────

WsRegister _reg(String site) => WsRegister(
      site: site,
      simSlots: 2,
      attachedPhones: const [],
      token: 'tok',
      availableEsps: const ['esp-default'],
    );

/// A two-site scenario (A, B) with one sim role each.
ScenarioMetadata _twoSiteMeta() => ScenarioLoader.fromYamlString('''
name: two-site-baseline
roles:
  - { id: 1, site: A, kind: sim }
  - { id: 2, site: B, kind: sim }
duration_seconds: 30
''');

/// Build a [ScenarioReady] wrapping [meta].
ScenarioEntry _readyEntry(ScenarioMetadata meta) => ScenarioReady(
      filePath: '/fake/path.dart',
      observedMtime: DateTime(2026, 5, 22),
      metadata: meta,
    );

/// Capture channel — records every [WsMessage] pushed over it.
class FakeChannel {
  final List<WsMessage> sent = [];
  void send(WsMessage m) => sent.add(m);

  List<T> ofType<T extends WsMessage>() => sent.whereType<T>().toList();
}

/// Build a [RunCoordinator] with full launch wiring.
RunCoordinator _buildCoord({
  required RunRegistry registry,
  required Map<String, LaptopChannel> channels,
  required ScenarioLookup scenarioLookup,
  required Directory dbDir,
  int prepareTimeoutMs = 15000,
  int Function()? nowMs,
  String Function(String, int)? newTestId,
}) =>
    RunCoordinator(
      registry: registry,
      channels: channels,
      scenarioLookup: scenarioLookup,
      dbDir: dbDir.path,
      prepareTimeoutMs: prepareTimeoutMs,
      nowMs: nowMs,
      newTestId: newTestId,
    );

// ─────────────────────────────────────────────────────────────────────────────
// Tests
// ─────────────────────────────────────────────────────────────────────────────

void main() {
  late Directory dbDir;

  setUp(() {
    dbDir = Directory.systemTemp.createTempSync('rc_launch_test_');
  });
  tearDown(() {
    if (dbDir.existsSync()) dbDir.deleteSync(recursive: true);
  });

  // ── Test 1: happy path with 2 sites ────────────────────────────────────────
  test('happy path — 2 sites, both ok=true → LaunchLaunched', () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    int clock = 1000;
    String? capturedTestId;

    final coord = _buildCoord(
      registry: registry,
      channels: {'A': chA.send, 'B': chB.send},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
      nowMs: () => clock++,
      newTestId: (sid, _) {
        capturedTestId = '$sid-fixed';
        return capturedTestId!;
      },
    );

    // Launch asynchronously; reply to WsPrepare completers once they arrive.
    final launchFuture = coord.launch(
      'two-site-baseline',
      RunTopology.sim,
    );

    // Give the event loop a tick so WsPrepare frames are sent.
    await Future<void>.delayed(Duration.zero);

    // Verify WsPrepare was sent to each site.
    expect(chA.ofType<WsPrepare>(), hasLength(1));
    expect(chB.ofType<WsPrepare>(), hasLength(1));

    final prepA = chA.ofType<WsPrepare>().single;
    expect(prepA.testId, capturedTestId);
    expect(prepA.topology, RunTopology.sim);
    expect(prepA.assignments, hasLength(1));

    // Simulate site A and B replying ok=true.
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'A',
    );
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'B',
    );

    final result = await launchFuture;

    expect(result, isA<LaunchLaunched>());
    final launched = result as LaunchLaunched;
    expect(launched.testId, capturedTestId);
    expect(launched.sites.map((s) => s.site).toList()..sort(),
        unorderedEquals(['A', 'B']));
    for (final s in launched.sites) {
      expect(s.roleCount, 1);
    }

    // WsBegin sent to each site.
    expect(chA.ofType<WsBegin>(), hasLength(1));
    expect(chB.ofType<WsBegin>(), hasLength(1));
    expect(chA.ofType<WsBegin>().single.testId, capturedTestId);

    // RunMetadata persisted.
    final store2 = SqliteStore.openForTest(capturedTestId!, dbDir: dbDir.path);
    addTearDown(store2.close);
    final persisted = store2.readRunMetadata();
    expect(persisted, isNotNull);
    expect(persisted!.testId, capturedTestId);
    expect(persisted.scenarioId, 'two-site-baseline');
    expect(persisted.topology, RunTopology.sim);
    expect(persisted.aborted, isFalse);
  });

  // ── Test 2: scenario not found ─────────────────────────────────────────────
  test('scenario not found → LaunchNotFound', () async {
    final registry = RunRegistry();
    final coord = _buildCoord(
      registry: registry,
      channels: const {},
      scenarioLookup: (_) => null,
      dbDir: dbDir,
    );

    final result = await coord.launch('no-such-scenario', RunTopology.sim);

    expect(result, isA<LaunchNotFound>());
    final notFound = result as LaunchNotFound;
    expect(notFound.scenarioId, 'no-such-scenario');
  });

  // ── Test 3: no_site_available ───────────────────────────────────────────────
  test('no laptops registered → LaunchNoSiteAvailable', () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry(); // empty — no laptops for A or B

    final coord = _buildCoord(
      registry: registry,
      channels: const {},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
    );

    final result = await coord.launch('two-site-baseline', RunTopology.sim);

    expect(result, isA<LaunchNoSiteAvailable>());
    final nsa = result as LaunchNoSiteAvailable;
    expect(nsa.missing, hasLength(2)); // roles 1 and 2
    final missingSiteLabels = nsa.missing.map((m) => m.site).toSet();
    expect(missingSiteLabels, containsAll(['A', 'B']));
    expect(nsa.availableSites, isEmpty);
  });

  // ── Test 4: conflict — another run already active ───────────────────────────
  test('activeTestId set before launch → LaunchConflict', () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    // Pre-mark a different run as active.
    registry.markRunActive('other-run-xyz');

    final coord = _buildCoord(
      registry: registry,
      channels: const {},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
    );

    final result = await coord.launch('two-site-baseline', RunTopology.sim);

    expect(result, isA<LaunchConflict>());
    final conflict = result as LaunchConflict;
    expect(conflict.activeTestId, 'other-run-xyz');
  });

  // ── Test 5: preflight fail — one site replies ok=false ─────────────────────
  test(
      'one site replies ok=false → LaunchAborted, metadata persisted as aborted',
      () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    int clock = 2000;
    String? capturedTestId;

    final coord = _buildCoord(
      registry: registry,
      channels: {'A': chA.send, 'B': chB.send},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
      nowMs: () => clock++,
      newTestId: (sid, _) {
        capturedTestId = '$sid-fail';
        return capturedTestId!;
      },
    );

    final launchFuture = coord.launch('two-site-baseline', RunTopology.sim);
    await Future<void>.delayed(Duration.zero);

    // Site A ok=true, site B ok=false.
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'A',
    );
    coord.handlePrepareResult(
      WsPrepareResult(
        testId: capturedTestId!,
        ok: false,
        devices: [DeviceStatus(kind: 'sim', state: DeviceState.missing)],
        errors: [PrepareError(code: 'sim_slots_exceeded', message: 'no slots')],
      ),
      'B',
    );

    final result = await launchFuture;

    expect(result, isA<LaunchAborted>());
    final aborted = result as LaunchAborted;
    expect(aborted.testId, capturedTestId);
    expect(aborted.failedSites, hasLength(1));
    expect(aborted.failedSites.single.site, 'B');
    expect(aborted.failedSites.single.errors.single.code, 'sim_slots_exceeded');

    // No WsBegin sent to either site.
    expect(chA.ofType<WsBegin>(), isEmpty);
    expect(chB.ofType<WsBegin>(), isEmpty);

    // RunMetadata persisted as aborted.
    final store2 = SqliteStore.openForTest(capturedTestId!, dbDir: dbDir.path);
    addTearDown(store2.close);
    final persisted = store2.readRunMetadata();
    expect(persisted, isNotNull);
    expect(persisted!.aborted, isTrue);
    expect(persisted.endedAtMs, isNotNull);

    // Registry must not have an active run anymore.
    expect(registry.activeTestId, isNull);
  });

  // ── Test 6: preflight timeout ───────────────────────────────────────────────
  test(
      'one site never replies within prepareTimeoutMs → LaunchAborted with preflight_timeout',
      () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    String? capturedTestId;

    final coord = _buildCoord(
      registry: registry,
      channels: {'A': chA.send, 'B': chB.send},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
      prepareTimeoutMs: 50, // very short for test
      newTestId: (sid, _) {
        capturedTestId = '$sid-timeout';
        return capturedTestId!;
      },
    );

    final launchFuture = coord.launch('two-site-baseline', RunTopology.sim);
    await Future<void>.delayed(Duration.zero);

    // Only site A replies; B stays silent.
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'A',
    );
    // B never replies — the timeout fires.

    final result = await launchFuture;

    expect(result, isA<LaunchAborted>());
    final aborted = result as LaunchAborted;
    expect(aborted.failedSites, hasLength(1));
    expect(aborted.failedSites.single.site, 'B');
    expect(aborted.failedSites.single.errors.single.code, 'preflight_timeout');

    // Registry must be cleared.
    expect(registry.activeTestId, isNull);
  });

  // ── Test 7: idempotency cache hit ──────────────────────────────────────────
  test('idempotency cache hit returns same result without re-running flow',
      () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    // Count how many times markRunActive is called (via side effects on chA/B).
    int prepareCount = 0;
    void countingA(WsMessage m) {
      if (m is WsPrepare) prepareCount++;
      chA.send(m);
    }

    String? capturedTestId;

    final coord = _buildCoord(
      registry: registry,
      channels: {'A': countingA, 'B': chB.send},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
      newTestId: (sid, _) {
        capturedTestId = '$sid-idem';
        return capturedTestId!;
      },
    );

    const key = 'idem-key-abc';

    // First launch.
    final f1 =
        coord.launch('two-site-baseline', RunTopology.sim, idempotencyKey: key);
    await Future<void>.delayed(Duration.zero);
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'A',
    );
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'B',
    );
    final result1 = await f1;
    expect(result1, isA<LaunchLaunched>());

    // At this point the registry has an active run; to allow a second real
    // launch it would 409.  The cache should short-circuit before that.
    final prepareCountAfterFirst = prepareCount;

    // Second launch with same key — should be a cache hit.
    final result2 = await coord.launch('two-site-baseline', RunTopology.sim,
        idempotencyKey: key);

    // Same object returned (or equal result).
    expect(result2, isA<LaunchLaunched>());
    expect(
        (result2 as LaunchLaunched).testId, (result1 as LaunchLaunched).testId);

    // No new WsPrepare sent on the second call.
    expect(prepareCount, prepareCountAfterFirst);
  });

  // ── Test 8: idempotency cache miss runs normally ───────────────────────────
  test('idempotency cache miss with key runs normally and caches result',
      () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    String? capturedTestId;

    final coord = _buildCoord(
      registry: registry,
      channels: {'A': chA.send, 'B': chB.send},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
      newTestId: (sid, _) {
        capturedTestId = '$sid-miss';
        return capturedTestId!;
      },
    );

    const key = 'cache-miss-key';
    final launchFuture = coord.launch(
      'two-site-baseline',
      RunTopology.sim,
      idempotencyKey: key,
    );
    await Future<void>.delayed(Duration.zero);

    // WsPrepare should have been sent — the cache was a miss.
    expect(chA.ofType<WsPrepare>(), hasLength(1));

    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'A',
    );
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'B',
    );

    final result = await launchFuture;
    expect(result, isA<LaunchLaunched>());
    expect((result as LaunchLaunched).testId, capturedTestId);

    // WsBegin sent.
    expect(chA.ofType<WsBegin>(), hasLength(1));
  });

  // ── Test 9: idempotency cache does NOT cache LaunchNotFound ────────────────
  test('idempotency cache does NOT cache LaunchNotFound', () async {
    var lookupResult = null as ScenarioEntry?;
    ScenarioEntry? lookup(String _) => lookupResult;

    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    String? capturedTestId;

    final coord = _buildCoord(
      registry: registry,
      channels: {'A': chA.send, 'B': chB.send},
      scenarioLookup: lookup,
      dbDir: dbDir,
      newTestId: (sid, _) {
        capturedTestId = '$sid-no-cache-404';
        return capturedTestId!;
      },
    );

    const key = 'cache-404-key';

    // First call: scenario not found → LaunchNotFound.
    final r1 = await coord.launch(
      'demo',
      RunTopology.sim,
      idempotencyKey: key,
    );
    expect(r1, isA<LaunchNotFound>());

    // Now make the scenario available.
    lookupResult = _readyEntry(_twoSiteMeta());

    // Second call with same key: the cache MUST miss (since the prior
    // outcome was LaunchNotFound, an error). Should launch normally.
    final meta = _twoSiteMeta();
    lookupResult = _readyEntry(meta);

    final launchFuture = coord.launch(
      'demo',
      RunTopology.sim,
      idempotencyKey: key,
    );
    await Future<void>.delayed(Duration.zero);

    // WsPrepare should have been sent, proving the cache missed and a
    // fresh launch flow ran.
    expect(chA.ofType<WsPrepare>(), hasLength(1));
    expect(chB.ofType<WsPrepare>(), hasLength(1));

    // Resolve the prepare results so the launch completes.
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'A',
    );
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'B',
    );

    final r2 = await launchFuture;
    expect(r2, isA<LaunchLaunched>(),
        reason: 'LaunchNotFound must not be cached; second call should '
            'launch after the scenario becomes available');
  });

  // ── Test 10: handlePrepareResult silently ignores unknown testId ────────────
  test('handlePrepareResult silently ignores unknown testId — no crash', () {
    final coord = _buildCoord(
      registry: RunRegistry(),
      channels: const {},
      scenarioLookup: (_) => null,
      dbDir: dbDir,
    );

    // Must not throw.
    expect(
      () => coord.handlePrepareResult(
        WsPrepareResult(
          testId: 'never-launched',
          ok: true,
          devices: [],
          errors: [],
        ),
        'A',
      ),
      returnsNormally,
    );
  });

  // ── Test 11: happy path closes the SqliteStore (Fix 1) ───────────────────
  test('happy path closes the SqliteStore after WsBegin dispatch', () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    int clock = 3000;
    String? capturedTestId;

    final coord = _buildCoord(
      registry: registry,
      channels: {'A': chA.send, 'B': chB.send},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
      nowMs: () => clock++,
      newTestId: (sid, _) {
        capturedTestId = '$sid-close-test';
        return capturedTestId!;
      },
    );

    final launchFuture = coord.launch('two-site-baseline', RunTopology.sim);
    await Future<void>.delayed(Duration.zero);

    // Reply ok=true to both sites.
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'A',
    );
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: capturedTestId!, ok: true, devices: [], errors: []),
      'B',
    );

    final result = await launchFuture;
    expect(result, isA<LaunchLaunched>());

    // The file must exist (created by step 5).
    final files = dbDir.listSync(recursive: true).whereType<File>().toList();
    final dbFile = files.firstWhere(
      (f) => f.path.endsWith('.db'),
      orElse: () => throw 'No .db file found',
    );
    expect(dbFile.existsSync(), isTrue);

    // Re-opening the store must succeed without a lock error, proving the
    // launch-time store was closed. If it still held the file open, this
    // would fail on some platforms (e.g. Windows) or report a lock.
    final reopen = SqliteStore.openForTest(capturedTestId!, dbDir: dbDir.path);
    addTearDown(reopen.close);
    final meta2 = reopen.readRunMetadata();
    expect(meta2, isNotNull);
    expect(meta2!.testId, capturedTestId);
    expect(meta2.scenarioId, 'two-site-baseline');
    expect(meta2.aborted, isFalse);
  });

  // ── Test 12: step 5 failure cleans up activeTestId (Fix 2) ───────────────
  test('SqliteStore failure during step 5 cleans up activeTestId', () async {
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));

    // Inject a custom newTestId that returns a scenario ID with characters
    // that will cause the file path creation to fail.
    final coord = _buildCoord(
      registry: registry,
      channels: const {},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir,
      newTestId: (sid, _) {
        // Return a test ID with path separators that will break the file path.
        return 'test/../../../etc/passwd';
      },
    );

    // launch() should throw due to step 5 failure.
    expect(
      () => coord.launch('two-site-baseline', RunTopology.sim),
      throwsA(anything),
      reason: 'SqliteStore.openForTest should throw due to invalid path',
    );

    // Most importantly, after the throw, activeTestId must be cleared
    // (rolled back by the try/catch in step 5).
    expect(
      registry.activeTestId,
      isNull,
      reason: 'failed step 5 must roll back activeTestId set in step 4',
    );
  });

  test('launch fires onRunStateChange callback at start and on success',
      () async {
    final calls = <RunStateSnapshot>[];
    final meta = _twoSiteMeta();
    final registry = RunRegistry()
      ..register(_reg('A'))
      ..register(_reg('B'));
    final chA = FakeChannel();
    final chB = FakeChannel();

    final coord = RunCoordinator(
      registry: registry,
      channels: {'A': chA.send, 'B': chB.send},
      scenarioLookup: (_) => _readyEntry(meta),
      dbDir: dbDir.path,
      onRunStateChange: calls.add,
    );

    final launchFut = coord.launch('two-site-baseline', RunTopology.sim);
    await Future<void>.delayed(Duration.zero);

    // Reply ok=true on both sites.
    final testIdFromPrepare = chA.ofType<WsPrepare>().single.testId;
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: testIdFromPrepare, ok: true, devices: [], errors: []),
      'A',
    );
    coord.handlePrepareResult(
      WsPrepareResult(
          testId: testIdFromPrepare, ok: true, devices: [], errors: []),
      'B',
    );
    await launchFut;

    expect(calls.length, greaterThanOrEqualTo(1));
    expect(calls.last.testId, testIdFromPrepare);
  });
}
