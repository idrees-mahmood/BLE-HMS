/// Unit tests for the director CLI subcommands defined in
/// `lib/src/cli.dart`.
///
/// Strategy:
///   * `serve` is exercised indirectly — every other test starts a
///     real [DirectorServer] in-process (NOT via subprocess, which is
///     fragile when the host already has port collisions) and points
///     the CLI at the OS-assigned port.
///   * `prepare` / `begin` / `end` are invoked via [runCli] and hit
///     the live server's `/admin/*` routes.
///   * `report` is invoked against a hand-rolled SQLite at rest.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_director/director.dart';
import 'package:harness_director/src/cli.dart';
import 'package:harness_shared/shared.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/io.dart';

/// In-memory IOSink that records every write into a single buffer —
/// avoids polluting the real stdio during tests and lets us assert
/// on what the CLI wrote.
class _BufferSink implements IOSink {
  final StringBuffer buf = StringBuffer();

  @override
  Encoding encoding = utf8;

  @override
  void add(List<int> data) {
    buf.write(utf8.decode(data, allowMalformed: true));
  }

  @override
  void write(Object? obj) => buf.write(obj);
  @override
  void writeln([Object? obj = '']) {
    buf.writeln(obj);
  }

  @override
  void writeAll(Iterable<dynamic> objects, [String separator = '']) {
    buf.writeAll(objects, separator);
  }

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

/// Minimal scenario YAML used across multiple tests.
const _scenarioYaml = '''
name: cli-test-scenario
roles:
  - { id: 1, site: A, kind: sim }
  - { id: 2, site: B, kind: sim }
duration_seconds: 30
''';

void main() {
  group('director CLI', () {
    late Directory tempDir;
    late DirectorServer server;
    const token = 'cli-secret';

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('cli_test_');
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

    test('runner exits 64 on unknown subcommand', () async {
      final outSink = _BufferSink();
      final errSink = _BufferSink();
      final code = await runCli(
        ['nonsense'],
        stdoutSink: outSink,
        stderrSink: errSink,
      );
      expect(code, 64);
      expect(errSink.buf.toString(), contains('Could not find a command'));
    });

    test('prepare returns ok=false when no laptops are registered',
        () async {
      // Write the scenario yaml to a temp file.
      final scenarioFile = File('${tempDir.path}/scenario.yaml')
        ..writeAsStringSync(_scenarioYaml);

      final outSink = _BufferSink();
      final errSink = _BufferSink();
      final code = await runCli(
        [
          'prepare',
          '--test-id',
          't-prep-1',
          '--scenario',
          scenarioFile.path,
          '--token',
          token,
          '--port',
          '${server.port}',
        ],
        stdoutSink: outSink,
        stderrSink: errSink,
      );
      expect(code, 0, reason: errSink.buf.toString());
      final body =
          jsonDecode(outSink.buf.toString()) as Map<String, Object?>;
      expect(body['ok'], false);
      // Both sites are missing because no WS client registered.
      expect(body['missing_sites'], containsAll(['A:sim', 'B:sim']));
    });

    test(
        'prepare → begin → end full lifecycle delivers WsBegin and WsEnd to a registered laptop',
        () async {
      // Open a WebSocket as site A and register; capture inbound
      // frames so we can later assert the coordinator emitted Begin.
      final ws = IOWebSocketChannel.connect(
        'ws://127.0.0.1:${server.port}',
      );
      final received = <Map<String, Object?>>[];
      final sub = ws.stream.listen((frame) {
        final s = frame is String ? frame : utf8.decode(frame as List<int>);
        received.add(jsonDecode(s) as Map<String, Object?>);
      });
      ws.sink.add(jsonEncode(WsRegister(
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: token,
      ).toJson()));
      // Single-site scenario so begin can succeed without site B.
      final yaml = '''
name: lifecycle
roles:
  - { id: 1, site: A, kind: sim }
duration_seconds: 5
''';
      final scenarioFile = File('${tempDir.path}/lifecycle.yaml')
        ..writeAsStringSync(yaml);

      // Give the register frame a moment to land before we hit /admin.
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // 1. prepare
      final prepOut = _BufferSink();
      final prepErr = _BufferSink();
      final prepCode = await runCli(
        [
          'prepare',
          '--test-id',
          'lc-1',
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

      // 2. begin
      final beginOut = _BufferSink();
      final beginErr = _BufferSink();
      final beginCode = await runCli(
        [
          'begin',
          '--test-id',
          'lc-1',
          '--token',
          token,
          '--port',
          '${server.port}',
          '--anchor-ms',
          '1700000000000',
        ],
        stdoutSink: beginOut,
        stderrSink: beginErr,
      );
      expect(beginCode, 0, reason: beginErr.buf.toString());
      final beginBody =
          jsonDecode(beginOut.buf.toString()) as Map<String, Object?>;
      expect(beginBody['ok'], true);
      expect(beginBody['anchor_wall_time_ms'], 1700000000000);

      // 3. end
      final endOut = _BufferSink();
      final endErr = _BufferSink();
      final endCode = await runCli(
        [
          'end',
          '--test-id',
          'lc-1',
          '--token',
          token,
          '--port',
          '${server.port}',
        ],
        stdoutSink: endOut,
        stderrSink: endErr,
      );
      expect(endCode, 0, reason: endErr.buf.toString());

      // Drain any pending frames.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await ws.sink.close();
      await sub.cancel();

      final beginFrame = received
          .firstWhere((m) => m['type'] == 'begin', orElse: () => {});
      expect(beginFrame['test_id'], 'lc-1');
      expect(beginFrame['anchor_wall_time_ms'], 1700000000000);
      final endFrame = received
          .firstWhere((m) => m['type'] == 'end', orElse: () => {});
      expect(endFrame['test_id'], 'lc-1');
    });

    test('prepare with bad token returns non-zero', () async {
      final scenarioFile = File('${tempDir.path}/bad-token.yaml')
        ..writeAsStringSync(_scenarioYaml);
      final outSink = _BufferSink();
      final errSink = _BufferSink();
      final code = await runCli(
        [
          'prepare',
          '--test-id',
          'bad-token-1',
          '--scenario',
          scenarioFile.path,
          '--token',
          'WRONG',
          '--port',
          '${server.port}',
        ],
        stdoutSink: outSink,
        stderrSink: errSink,
      );
      expect(code, 1);
      expect(errSink.buf.toString(), contains('403'));
    });

    test('prepare with missing scenario file exits 66', () async {
      final outSink = _BufferSink();
      final errSink = _BufferSink();
      final code = await runCli(
        [
          'prepare',
          '--test-id',
          'no-file-1',
          '--scenario',
          '${tempDir.path}/does-not-exist.yaml',
          '--token',
          token,
          '--port',
          '${server.port}',
        ],
        stdoutSink: outSink,
        stderrSink: errSink,
      );
      expect(code, 66);
      expect(errSink.buf.toString(),
          contains('scenario file not found'));
    });

    test('report renders Markdown from a synthetic SQLite DB', () async {
      // Build a synthetic per-test SQLite at events/events_rep-1.db
      // populated with a test_started + test_ended bracket so the
      // header renders something meaningful.
      final dbPath = '${tempDir.path}/events_rep-1.db';
      final db = sqlite3.open(dbPath);
      db.execute('''
CREATE TABLE events (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  test_id TEXT NOT NULL,
  scenario_step TEXT,
  site TEXT NOT NULL,
  role INTEGER,
  device_id TEXT NOT NULL,
  device_kind TEXT NOT NULL,
  wall_time_ms INTEGER NOT NULL,
  monotonic_us INTEGER NOT NULL,
  lamport INTEGER NOT NULL,
  event_type TEXT NOT NULL,
  payload TEXT NOT NULL,
  ingest_wall_ms INTEGER NOT NULL
);
''');
      void insert(String type, int wall, Map<String, Object?> p) {
        db.execute(
          'INSERT INTO events (test_id, site, device_id, device_kind, '
          'wall_time_ms, monotonic_us, lamport, event_type, payload, '
          'ingest_wall_ms) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          [
            'rep-1',
            'A',
            'sim-A-1',
            'sim',
            wall,
            wall * 1000,
            wall,
            type,
            jsonEncode(p),
            wall,
          ],
        );
      }

      insert('test_started', 1000, {'scenario': 'demo'});
      insert('test_ended', 5000, {});
      db.dispose();

      final outPath = '${tempDir.path}/report-rep-1.md';
      final outSink = _BufferSink();
      final errSink = _BufferSink();
      final code = await runCli(
        [
          'report',
          '--test-id',
          'rep-1',
          '--out',
          outPath,
          '--db-dir',
          tempDir.path,
        ],
        stdoutSink: outSink,
        stderrSink: errSink,
      );
      expect(code, 0, reason: errSink.buf.toString());
      final md = File(outPath).readAsStringSync();
      expect(md, contains('# Test Report — rep-1'));
      expect(md, contains('| Scenario | demo |'));
      expect(md, contains('| Duration (ms) | 4000 |'));
    });

    test('report exits 66 when the DB file is missing', () async {
      final outSink = _BufferSink();
      final errSink = _BufferSink();
      final code = await runCli(
        [
          'report',
          '--test-id',
          'no-such-db',
          '--out',
          '${tempDir.path}/x.md',
          '--db-dir',
          tempDir.path,
        ],
        stdoutSink: outSink,
        stderrSink: errSink,
      );
      expect(code, 66);
      expect(errSink.buf.toString(), contains('db file not found'));
    });
  });
}
