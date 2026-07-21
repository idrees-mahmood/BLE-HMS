/// orchestration smoke coverage — end-to-end orchestration smoke test.
///
/// Verifies the entire control-plane chain from CLI subcommands down
/// to the per-test SQLite store and the rendered Markdown report,
/// without touching real BLE. The synthetic event flow stands in for
/// what the site-runner would emit in production:
///
///   1. spin up DirectorServer on an ephemeral port
///   2. connect 2 simulated site-laptop WebSockets (sites A and B),
///      both sending WsRegister frames so the run coordinator can
///      address them
///   3. POST /admin/prepare via the CLI subcommand to load the
///      scenario; missing READY frames mean ok=false but that does
///      not block /admin/begin (matches cli_test.dart's lifecycle test)
///   4. POST /admin/begin via the CLI; assert each laptop receives
///      the WsBegin frame on its WS
///   5. each laptop emits a synthetic WsEventBatch (test_started,
///      local_write, data_update_applied, test_ended) — these flow
///      through ConnectionHandler and land in the per-test SQLite DB
///   6. POST /admin/end via the CLI; assert each laptop receives
///      the WsEnd frame
///   7. invoke the `report` CLI subcommand against the persisted DB
///      and assert the rendered Markdown contains the headline
///      sections (header, assertions placeholder, key metrics,
///      timeline)
///
/// What this test does NOT cover:
///   - real BLE — Phase 7 plugs that in via the site-runner harness
///   - convergence-time correctness — covered by report_renderer tests
///   - WS auth edge cases — covered by auth_test.dart
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_director/director.dart';
import 'package:harness_director/src/cli.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/io.dart';

/// Captures stdout/stderr without touching the process's real sinks.
class _BufferSink implements IOSink {
  final StringBuffer buf = StringBuffer();
  @override
  Encoding encoding = utf8;
  @override
  void add(List<int> data) =>
      buf.write(utf8.decode(data, allowMalformed: true));
  @override
  void write(Object? obj) => buf.write(obj);
  @override
  void writeln([Object? obj = '']) => buf.writeln(obj);
  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) =>
      buf.writeAll(objects, separator);
  @override
  void writeCharCode(int charCode) => buf.writeCharCode(charCode);
  @override
  void addError(Object error, [StackTrace? stackTrace]) {}
  @override
  Future<void> addStream(Stream<List<int>> stream) async {
    await for (final chunk in stream) {
      add(chunk);
    }
  }

  @override
  Future<void> get done async {}
  @override
  Future<void> close() async {}
  @override
  Future<void> flush() async {}
}

/// One synthetic event sourced from [site]/[deviceId] inside [testId].
Event _ev({
  required String testId,
  required String site,
  required String deviceId,
  required EventType type,
  required int wallMs,
  Map<String, Object?> payload = const {},
}) =>
    Event(
      testId: testId,
      scenarioStep: null,
      site: site,
      role: 1,
      deviceId: deviceId,
      deviceKind: DeviceKind.sim,
      wallTimeMs: wallMs,
      monotonicUs: wallMs * 1000,
      lamport: wallMs,
      eventType: type,
      payload: payload,
    );

/// Holds everything a fake site-laptop needs: a connected channel, the
/// frames the director pushed at it, and a stream subscription so the
/// test can clean up.
class _FakeLaptop {
  final IOWebSocketChannel ws;
  final List<Map<String, Object?>> received = [];
  late StreamSubscription<dynamic> sub;
  _FakeLaptop._({required this.ws});

  Future<void> close() async {
    await ws.sink.close();
    await sub.cancel();
  }
}

Future<_FakeLaptop> _connectLaptop({
  required int port,
  required String site,
  required String token,
}) async {
  final ws = IOWebSocketChannel.connect('ws://127.0.0.1:$port');
  final laptop = _FakeLaptop._(ws: ws);
  laptop.sub = ws.stream.listen((frame) {
    final s = frame is String ? frame : utf8.decode(frame as List<int>);
    laptop.received.add(jsonDecode(s) as Map<String, Object?>);
  });
  ws.sink.add(jsonEncode(WsRegister(
    site: site,
    simSlots: 1,
    attachedPhones: const [],
    token: token,
  ).toJson()));
  // Allow the register frame to land server-side before the test
  // proceeds to issue admin commands that will look it up.
  await Future<void>.delayed(const Duration(milliseconds: 100));
  return laptop;
}

void main() {
  group('director orchestration smoke test', () {
    late Directory tempDir;
    late DirectorServer server;
    const token = 'smoke-secret';
    const testId = 'smoke-1';

    // Two-site scenario so the orchestration plane has to fan out.
    const scenarioYaml = '''
name: smoke-two-site
roles:
  - { id: 1, site: A, kind: sim }
  - { id: 2, site: B, kind: sim }
duration_seconds: 5
''';

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('smoke_orch_');
      server = await DirectorServer.start(
        port: 0,
        dbDir: tempDir.path,
        token: token,
      );
    });

    tearDown(() async {
      await server.close();
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    test('PREPARE → BEGIN → events → END → report end-to-end', () async {
      // 1. Two laptops register before the CLI fires the admin commands.
      final laptopA =
          await _connectLaptop(port: server.port, site: 'A', token: token);
      final laptopB =
          await _connectLaptop(port: server.port, site: 'B', token: token);
      addTearDown(laptopA.close);
      addTearDown(laptopB.close);

      // 2. Write the scenario sidecar file the CLI's prepare reads.
      final scenarioFile = File('${tempDir.path}/smoke.scenario.yaml')
        ..writeAsStringSync(scenarioYaml);

      // 3. PREPARE — `ok=false` is fine here, no READY frames yet, but
      //    the registry now knows both sites and BEGIN will reach them.
      final prepOut = _BufferSink();
      final prepErr = _BufferSink();
      final prepCode = await runCli(
        [
          'prepare',
          '--test-id',
          testId,
          '--scenario',
          scenarioFile.path,
          '--token',
          token,
          '--port',
          '${server.port}',
        ],
        stdoutSink: prepOut,
        stderrSink: prepErr,
      );
      expect(prepCode, 0, reason: prepErr.buf.toString());
      final prepBody =
          jsonDecode(prepOut.buf.toString()) as Map<String, Object?>;
      // `ok=false` because neither site has replied READY — this test
      // is about transport correctness, not the readiness handshake.
      expect(prepBody['ok'], false);
      expect(prepBody['missing_sites'], isEmpty);

      // 4. BEGIN with a fixed anchor so the assertion below is exact.
      const anchorMs = 1700000000000;
      final beginOut = _BufferSink();
      final beginErr = _BufferSink();
      final beginCode = await runCli(
        [
          'begin',
          '--test-id',
          testId,
          '--token',
          token,
          '--port',
          '${server.port}',
          '--anchor-ms',
          '$anchorMs',
        ],
        stdoutSink: beginOut,
        stderrSink: beginErr,
      );
      expect(beginCode, 0, reason: beginErr.buf.toString());

      // Allow the WsBegin frames to flush to both laptops.
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final beginA = laptopA.received
          .firstWhere((m) => m['type'] == 'begin', orElse: () => {});
      final beginB = laptopB.received
          .firstWhere((m) => m['type'] == 'begin', orElse: () => {});
      expect(beginA['test_id'], testId);
      expect(beginA['anchor_wall_time_ms'], anchorMs);
      expect(beginB['test_id'], testId);

      // 5. Synthetic event flow — what the site-runner would otherwise
      //    emit. We push four events spanning the run window plus two
      //    update propagation events so the report has a non-empty
      //    "Total events" count and a non-zero convergence delta.
      void emit(_FakeLaptop l, Event e) {
        l.ws.sink.add(jsonEncode(WsEventBatch(events: [e]).toJson()));
      }

      emit(
        laptopA,
        _ev(
          testId: testId,
          site: 'A',
          deviceId: 'sim-A-1',
          type: EventType.testStarted,
          wallMs: anchorMs,
          payload: {'scenario': 'smoke-two-site'},
        ),
      );
      emit(
        laptopA,
        _ev(
          testId: testId,
          site: 'A',
          deviceId: 'sim-A-1',
          type: EventType.localWrite,
          wallMs: anchorMs + 100,
          payload: {'update_id': 'u1'},
        ),
      );
      emit(
        laptopA,
        _ev(
          testId: testId,
          site: 'A',
          deviceId: 'sim-A-1',
          type: EventType.dataUpdateSent,
          wallMs: anchorMs + 110,
          payload: {'update_id': 'u1'},
        ),
      );
      emit(
        laptopB,
        _ev(
          testId: testId,
          site: 'B',
          deviceId: 'sim-B-1',
          type: EventType.dataUpdateReceived,
          wallMs: anchorMs + 250,
          payload: {'update_id': 'u1'},
        ),
      );
      emit(
        laptopB,
        _ev(
          testId: testId,
          site: 'B',
          deviceId: 'sim-B-1',
          type: EventType.dataUpdateApplied,
          wallMs: anchorMs + 260,
          payload: {'update_id': 'u1'},
        ),
      );
      emit(
        laptopA,
        _ev(
          testId: testId,
          site: 'A',
          deviceId: 'sim-A-1',
          type: EventType.testEnded,
          wallMs: anchorMs + 5000,
        ),
      );

      // Allow ingest to finish before END drops the connections.
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 6. END
      final endOut = _BufferSink();
      final endErr = _BufferSink();
      final endCode = await runCli(
        [
          'end',
          '--test-id',
          testId,
          '--token',
          token,
          '--port',
          '${server.port}',
        ],
        stdoutSink: endOut,
        stderrSink: endErr,
      );
      expect(endCode, 0, reason: endErr.buf.toString());

      await Future<void>.delayed(const Duration(milliseconds: 80));
      final endA = laptopA.received
          .firstWhere((m) => m['type'] == 'end', orElse: () => {});
      final endB = laptopB.received
          .firstWhere((m) => m['type'] == 'end', orElse: () => {});
      expect(endA['test_id'], testId);
      expect(endB['test_id'], testId);

      // Close the WS connections so the handler drains its inbound
      // stream and closes the per-test SqliteStore — otherwise the
      // db file may still be locked when `report` opens it below.
      await laptopA.close();
      await laptopB.close();
      await Future<void>.delayed(const Duration(milliseconds: 100));

      // 7. Verify the persisted SQLite store has every event we sent.
      final dbPath = '${tempDir.path}/events_$testId.db';
      expect(File(dbPath).existsSync(), isTrue,
          reason: 'expected per-test DB at $dbPath');
      final store = SqliteStore.openForTest(testId, dbDir: tempDir.path);
      addTearDown(store.close);
      // 6 synthetic events; ConnectionHandler does not synthesise extras.
      expect(store.count(), 6);

      // 8. Render the report via the CLI report subcommand.
      final reportPath = '${tempDir.path}/report-$testId.md';
      final reportOut = _BufferSink();
      final reportErr = _BufferSink();
      final reportCode = await runCli(
        [
          'report',
          '--test-id',
          testId,
          '--out',
          reportPath,
          '--db-dir',
          tempDir.path,
        ],
        stdoutSink: reportOut,
        stderrSink: reportErr,
      );
      expect(reportCode, 0, reason: reportErr.buf.toString());
      final md = File(reportPath).readAsStringSync();
      // Header — pulls scenario name from test_started payload.
      expect(md, contains('# Test Report — $testId'));
      expect(md, contains('| Scenario | smoke-two-site |'));
      expect(md, contains('| Anchor wall time (ms) | $anchorMs |'));
      expect(md, contains('| Duration (ms) | 5000 |'));
      // Assertions section — empty but present.
      expect(md, contains('## Assertions'));
      expect(md, contains('_No assertions recorded._'));
      // Key metrics — total events excludes 'assertion' so 6 expected.
      expect(md, contains('## Key Metrics'));
      expect(md, contains('| Total events | 6 |'));
      // Timeline section is present even when empty (no test_step rows).
      expect(md, contains('## Timeline'));
    });
  });
}
