/// P4.8 — End-to-end integration test for the full launch protocol.
///
/// Exercises the complete orchestration flow from `POST /api/runs` through
/// `WsPrepare` broadcast, fake-laptop `WsPrepareResult` replies, and
/// `WsBegin` dispatch (happy path) or `LaunchAborted` (failure path).
///
/// Four cases:
///   1. Happy path — both sites ok=true → 202 + WsBegin on both.
///   2. Failure — site B ok=false → 412 + no WsBegin + aborted metadata.
///   3. Concurrent launch — second POST while first in-flight → 409.
///   4. Idempotency — duplicate POST with same key → cached 202, no re-broadcast.
///
/// Together these checks cover launch orchestration and idempotent retries.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_director/src/server.dart';
import 'package:harness_shared/shared.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:web_socket_channel/io.dart';

import 'package:harness_director/src/sqlite_store.dart';

// ---------------------------------------------------------------------------
// Stub scenario
// ---------------------------------------------------------------------------

const _twoSiteScenarioJson = '''
{
  "name": "2-site-scenario",
  "duration_seconds": 30,
  "roles": [
    {"id": 1, "site": "A", "kind": "sim"},
    {"id": 2, "site": "B", "kind": "sim"}
  ],
  "fault_plan": [], "seed_plan": [], "expected_assertions": [], "budgets": {}
}
''';

// ---------------------------------------------------------------------------
// _Harness
// ---------------------------------------------------------------------------

/// Boots a DirectorServer with a stub scenario and gives tests the URL,
/// WS URL, and teardown.
class _Harness {
  final DirectorServer server;
  final Directory dbDir;
  final Directory scenariosDir;
  final String token;

  String get baseUrl => 'http://127.0.0.1:${server.port}';
  String get wsUrl => 'ws://127.0.0.1:${server.port}/';

  _Harness._({
    required this.server,
    required this.dbDir,
    required this.scenariosDir,
    required this.token,
  });

  static Future<_Harness> boot({
    String scenarioJson = _twoSiteScenarioJson,
  }) async {
    final dbDir = Directory.systemTemp.createTempSync('p4e2e-db-');
    final scenariosDir = Directory.systemTemp.createTempSync('p4e2e-scn-');

    // Filename must match the scenario "name" field for byName lookup.
    final scenarioMap = jsonDecode(scenarioJson) as Map<String, Object?>;
    final scenarioName = scenarioMap['name'] as String;
    File('${scenariosDir.path}/$scenarioName.dart')
        .writeAsStringSync('// stub');

    final server = await DirectorServer.start(
      port: 0,
      dbDir: dbDir.path,
      token: 'k',
      scenariosDir: scenariosDir.path,
      scenarioSpawnOverride: (_) async => ProcessResult(0, 0, scenarioJson, ''),
    );

    return _Harness._(
      server: server,
      dbDir: dbDir,
      scenariosDir: scenariosDir,
      token: 'k',
    );
  }

  Future<void> teardown() async {
    await server.close();
    if (dbDir.existsSync()) dbDir.deleteSync(recursive: true);
    if (scenariosDir.existsSync()) scenariosDir.deleteSync(recursive: true);
  }
}

// ---------------------------------------------------------------------------
// _FakeLaptop
// ---------------------------------------------------------------------------

/// One fake laptop: a WebSocket plus an accumulator of decoded inbound
/// WsMessages and helpers to send frames and await WsPrepare.
class _FakeLaptop {
  final IOWebSocketChannel ws;
  final List<WsMessage> received = [];
  late final StreamSubscription<dynamic> _sub;

  _FakeLaptop._(this.ws);

  static Future<_FakeLaptop> connect(
    String wsUrl,
    String site,
    String token, {
    List<String> availableEsps = const ['esp-default'],
  }) async {
    final ws = IOWebSocketChannel.connect(Uri.parse(wsUrl));
    final laptop = _FakeLaptop._(ws);

    laptop._sub = ws.stream.listen((raw) {
      final str = raw is String ? raw : utf8.decode(raw as List<int>);
      try {
        final msg = WsMessage.fromJson(
            (jsonDecode(str) as Map).cast<String, Object?>());
        laptop.received.add(msg);
      } catch (_) {
        // Ignore frames we can't decode (shouldn't happen in these tests).
      }
    });

    laptop.send(WsRegister(
      token: token,
      site: site,
      simSlots: 1,
      attachedPhones: const [],
      availableEsps: availableEsps,
    ));

    // Allow the register + ack exchange to complete server-side.
    await Future<void>.delayed(const Duration(milliseconds: 150));
    return laptop;
  }

  void send(WsMessage msg) => ws.sink.add(jsonEncode(msg.toJson()));

  /// Waits until at least [afterCount] + 1 [WsPrepare] frames have arrived
  /// and returns the one at index [afterCount]. Defaults to waiting for the
  /// first ever prepare (afterCount = 0).
  Future<WsPrepare> awaitPrepare({
    Duration timeout = const Duration(seconds: 5),
    int afterCount = 0,
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final matches = received.whereType<WsPrepare>().toList();
      if (matches.length > afterCount) return matches[afterCount];
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    throw TimeoutException(
        'no WsPrepare #${afterCount + 1} received within $timeout');
  }

  /// Count of [WsPrepare] frames received so far.
  int get prepareCount => received.whereType<WsPrepare>().length;

  /// Count of [WsBegin] frames received so far.
  int get beginCount => received.whereType<WsBegin>().length;

  Future<void> close() async {
    await _sub.cancel();
    await ws.sink.close();
  }
}

// ---------------------------------------------------------------------------
// Shared HTTP POST helper
// ---------------------------------------------------------------------------

Future<http.Response> _postRuns(
  String baseUrl,
  String token,
  Map<String, Object?> body,
) =>
    http.post(
      Uri.parse('$baseUrl/api/runs'),
      headers: {
        'content-type': 'application/json',
        'authorization': 'Bearer $token',
      },
      body: jsonEncode(body),
    );

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

void main() {
  // ─────────────────────────────────────────────────────────────────────────
  // Test 1: Happy path
  // ─────────────────────────────────────────────────────────────────────────
  test(
      'Test 1: happy path — 2 sites both reply ok=true → 202 + WsBegin on both',
      () async {
    final harness = await _Harness.boot();
    final laptopA =
        await _FakeLaptop.connect(harness.wsUrl, 'A', harness.token);
    final laptopB =
        await _FakeLaptop.connect(harness.wsUrl, 'B', harness.token);

    // Issue POST — deliberately not awaiting so we can drive WsPrepare in
    // parallel with the in-flight HTTP request.
    final postFuture = _postRuns(harness.baseUrl, harness.token, {
      'scenario_id': '2-site-scenario',
      'topology': 'sim',
    });

    // Wait for WsPrepare on both laptops.
    final prepA = await laptopA.awaitPrepare();
    final prepB = await laptopB.awaitPrepare();

    // Both prepare frames must carry the same test_id.
    expect(prepA.testId, isNotEmpty);
    expect(prepB.testId, equals(prepA.testId));
    final testId = prepA.testId;

    // Reply ok=true from both sites.
    laptopA.send(WsPrepareResult(
      testId: testId,
      ok: true,
      devices: const [],
      errors: const [],
    ));
    laptopB.send(WsPrepareResult(
      testId: testId,
      ok: true,
      devices: const [],
      errors: const [],
    ));

    // Await the HTTP response.
    final response = await postFuture;
    expect(response.statusCode, 202);

    final body = jsonDecode(response.body) as Map<String, Object?>;
    expect(body['test_id'], isA<String>());
    expect((body['test_id'] as String).isNotEmpty, isTrue);

    final sites = body['sites'] as List;
    expect(sites.length, 2);
    for (final s in sites) {
      final sm = s as Map<String, Object?>;
      expect(sm['role_count'], 1);
    }

    // Allow WsBegin frames to flush.
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(laptopA.beginCount, 1,
        reason: 'laptop A should have received WsBegin');
    expect(laptopB.beginCount, 1,
        reason: 'laptop B should have received WsBegin');

    // Verify SQLite persistence — RunMetadata must exist and be in-flight.
    final dbPath = '${harness.dbDir.path}/events_$testId.db';
    expect(File(dbPath).existsSync(), isTrue,
        reason: 'expected per-test DB at $dbPath');
    final store = SqliteStore.openForTest(testId, dbDir: harness.dbDir.path);
    final meta = store.readRunMetadata();
    store.close();

    expect(meta, isNotNull);
    expect(meta!.aborted, isFalse);
    expect(meta.endedAtMs, isNull,
        reason: 'run is still in flight — endedAtMs should be null');

    await laptopA.close();
    await laptopB.close();
    await harness.teardown();
  });

  // ─────────────────────────────────────────────────────────────────────────
  // Test 2: Failure path
  // ─────────────────────────────────────────────────────────────────────────
  test(
      'Test 2: failure — site B replies ok=false → 412 + no WsBegin + aborted metadata',
      () async {
    final harness = await _Harness.boot();
    final laptopA =
        await _FakeLaptop.connect(harness.wsUrl, 'A', harness.token);
    final laptopB =
        await _FakeLaptop.connect(harness.wsUrl, 'B', harness.token);

    final postFuture = _postRuns(harness.baseUrl, harness.token, {
      'scenario_id': '2-site-scenario',
      'topology': 'sim',
    });

    final prepA = await laptopA.awaitPrepare();
    final prepB = await laptopB.awaitPrepare();
    final testId = prepA.testId;
    expect(prepB.testId, testId);

    // Site A: ok=true; site B: ok=false with error + device status.
    laptopA.send(WsPrepareResult(
      testId: testId,
      ok: true,
      devices: const [],
      errors: const [],
    ));
    laptopB.send(WsPrepareResult(
      testId: testId,
      ok: false,
      devices: [
        DeviceStatus(
          kind: 'esp32',
          deviceId: 'esp32-B',
          state: DeviceState.missing,
        ),
      ],
      errors: [
        PrepareError(
          code: 'missing_esp32',
          message: 'not seen',
          roleId: 2,
        ),
      ],
    ));

    final response = await postFuture;
    expect(response.statusCode, 412);

    final body = jsonDecode(response.body) as Map<String, Object?>;
    expect(body['test_id'], isA<String>());
    expect(body['error'], 'preflight_failed');

    final failedSites = body['failed_sites'] as List;
    expect(failedSites.length, 1);
    final failedB = failedSites.first as Map<String, Object?>;
    expect(failedB['site'], 'B');
    final errors = failedB['errors'] as List;
    expect(errors.length, 1);
    expect((errors.first as Map<String, Object?>)['code'], 'missing_esp32');
    final devices = failedB['devices'] as List;
    expect(devices.length, 1);

    // Allow any flush.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // Neither site should have received WsBegin.
    expect(laptopA.beginCount, 0,
        reason: 'site A should NOT have received WsBegin on abort');
    expect(laptopB.beginCount, 0,
        reason: 'site B should NOT have received WsBegin on abort');

    // Verify SQLite persistence — metadata must be aborted.
    final dbPath = '${harness.dbDir.path}/events_$testId.db';
    expect(File(dbPath).existsSync(), isTrue);
    final store = SqliteStore.openForTest(testId, dbDir: harness.dbDir.path);
    final meta = store.readRunMetadata();
    store.close();

    expect(meta, isNotNull);
    expect(meta!.aborted, isTrue);
    expect(meta.endedAtMs, isNotNull,
        reason: 'aborted run must have an endedAtMs stamp');
    expect(meta.abortReason, isNotNull);

    // registry.activeTestId should be back to null — confirm by
    // issuing a second launch that succeeds (both sites still connected).
    final postFuture2 = _postRuns(harness.baseUrl, harness.token, {
      'scenario_id': '2-site-scenario',
      'topology': 'sim',
    });
    // awaitPrepare(afterCount: 1) waits for the *second* WsPrepare on each
    // laptop (the first was from the aborted run).
    final prep2A = await laptopA.awaitPrepare(
      timeout: const Duration(seconds: 5),
      afterCount: 1,
    );
    // The second launch issued a NEW WsPrepare (distinct testId).
    expect(prep2A.testId, isNot(testId));
    final prep2B = await laptopB.awaitPrepare(
      timeout: const Duration(seconds: 5),
      afterCount: 1,
    );
    // We received a second WsPrepare on both sides now; reply to clean up.
    final testId2 = prep2A.testId;
    laptopA.send(WsPrepareResult(
      testId: testId2,
      ok: true,
      devices: const [],
      errors: const [],
    ));
    laptopB.send(WsPrepareResult(
      testId: testId2,
      ok: true,
      devices: const [],
      errors: const [],
    ));
    final response2 = await postFuture2;
    expect(response2.statusCode, 202,
        reason:
            'second launch after abort should succeed (activeTestId cleared)');
    expect(prep2B.testId, testId2);

    await laptopA.close();
    await laptopB.close();
    await harness.teardown();
  });

  // ─────────────────────────────────────────────────────────────────────────
  // Test 3: Concurrent launch refused
  // ─────────────────────────────────────────────────────────────────────────
  test(
      'Test 3: concurrent launch — second POST while first in-flight → 409 run_in_progress',
      () async {
    final harness = await _Harness.boot();
    final laptopA =
        await _FakeLaptop.connect(harness.wsUrl, 'A', harness.token);
    final laptopB =
        await _FakeLaptop.connect(harness.wsUrl, 'B', harness.token);

    // Issue the first POST — intentionally do NOT reply to WsPrepare yet.
    final postFuture1 = _postRuns(harness.baseUrl, harness.token, {
      'scenario_id': '2-site-scenario',
      'topology': 'sim',
    });

    // Wait until the server has at least sent WsPrepare to site A so we
    // know the launch is committed (activeTestId set) before the second POST.
    final prep1A = await laptopA.awaitPrepare();
    final testId1 = prep1A.testId;

    // Issue the second POST while the first is still awaiting WsPrepareResult.
    final response2 = await _postRuns(harness.baseUrl, harness.token, {
      'scenario_id': '2-site-scenario',
      'topology': 'sim',
    });

    expect(response2.statusCode, 409);
    final body2 = jsonDecode(response2.body) as Map<String, Object?>;
    expect(body2['error'], 'run_in_progress');
    expect(body2['active_test_id'], testId1);

    // Now clean up by replying to the first launch so it completes.
    await laptopB.awaitPrepare();
    laptopA.send(WsPrepareResult(
      testId: testId1,
      ok: true,
      devices: const [],
      errors: const [],
    ));
    laptopB.send(WsPrepareResult(
      testId: testId1,
      ok: true,
      devices: const [],
      errors: const [],
    ));

    final response1 = await postFuture1;
    expect(response1.statusCode, 202);

    await laptopA.close();
    await laptopB.close();
    await harness.teardown();
  });

  // ─────────────────────────────────────────────────────────────────────────
  // Test 4: Idempotency
  // ─────────────────────────────────────────────────────────────────────────
  test(
      'Test 4: idempotency — duplicate POST with same key returns cached 202 without re-broadcasting WsPrepare',
      () async {
    final harness = await _Harness.boot();
    final laptopA =
        await _FakeLaptop.connect(harness.wsUrl, 'A', harness.token);
    final laptopB =
        await _FakeLaptop.connect(harness.wsUrl, 'B', harness.token);

    const iKey = 'k1';

    // First POST.
    final postFuture1 = _postRuns(harness.baseUrl, harness.token, {
      'scenario_id': '2-site-scenario',
      'topology': 'sim',
      'idempotency_key': iKey,
    });

    // Wait for WsPrepare and reply ok=true on both sides.
    final prep1A = await laptopA.awaitPrepare();
    await laptopB.awaitPrepare();
    final testId = prep1A.testId;

    laptopA.send(WsPrepareResult(
      testId: testId,
      ok: true,
      devices: const [],
      errors: const [],
    ));
    laptopB.send(WsPrepareResult(
      testId: testId,
      ok: true,
      devices: const [],
      errors: const [],
    ));

    final response1 = await postFuture1;
    expect(response1.statusCode, 202);
    final body1 = jsonDecode(response1.body) as Map<String, Object?>;
    expect(body1['test_id'], testId);

    // Allow any async flush to settle.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // Snapshot prepare count before the second POST.
    final prepCountBefore = laptopA.prepareCount + laptopB.prepareCount;
    expect(prepCountBefore, 2, reason: 'exactly one WsPrepare per site so far');

    // Second POST — same idempotency_key. Should be served from cache.
    final response2 = await _postRuns(harness.baseUrl, harness.token, {
      'scenario_id': '2-site-scenario',
      'topology': 'sim',
      'idempotency_key': iKey,
    });

    expect(response2.statusCode, 202,
        reason: 'second POST with same key must return cached 202');
    final body2 = jsonDecode(response2.body) as Map<String, Object?>;
    expect(body2['test_id'], testId,
        reason: 'cached response must carry the same test_id');

    // Allow any possible (spurious) WsPrepare flush.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    // WsPrepare count must still be 2 — no re-broadcast.
    final prepCountAfter = laptopA.prepareCount + laptopB.prepareCount;
    expect(prepCountAfter, prepCountBefore,
        reason:
            'idempotent second POST must not broadcast a new WsPrepare (got '
            '${prepCountAfter - prepCountBefore} extra)');

    await laptopA.close();
    await laptopB.close();
    await harness.teardown();
  });
}
