import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_director/director.dart';
import 'package:harness_shared/shared.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';
import 'package:web_socket_channel/io.dart';

Event _ev(String testId, int wallMs) => Event(
      testId: testId,
      scenarioStep: null,
      site: 'A',
      role: 1,
      deviceId: 'sim-A-1',
      deviceKind: DeviceKind.sim,
      wallTimeMs: wallMs,
      monotonicUs: wallMs,
      lamport: wallMs,
      eventType: EventType.localWrite,
      payload: {'k': 'v', 'n': wallMs},
    );

void main() {
  late Directory tempDir;
  late DirectorServer server;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('director_int_');
    server = await DirectorServer.start(
      port: 0,
      dbDir: tempDir.path,
      token: 'shared-secret',
    );
  });

  tearDown(() async {
    await server.close();
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('GET /health returns 200 ok', () async {
    final r = await http.get(Uri.parse('http://127.0.0.1:${server.port}/health'));
    expect(r.statusCode, 200);
    expect(r.body, 'ok');
  });

  test('end-to-end: client registers, sends 10 events, all persist', () async {
    final ws = IOWebSocketChannel.connect('ws://127.0.0.1:${server.port}');

    // 1. Register.
    ws.sink.add(jsonEncode(WsRegister(
      site: 'A',
      simSlots: 2,
      attachedPhones: const [],
      token: 'shared-secret',
    ).toJson()));

    // 2. Send 10 events for test_id "int-test-1".
    for (var i = 0; i < 10; i++) {
      ws.sink.add(jsonEncode(WsEventBatch(events: [_ev('int-test-1', i)]).toJson()));
    }

    // 3. Close cleanly so the handler drains its stream.
    await ws.sink.close();
    // Give the server a moment to finish persisting before we open
    // the DB ourselves.
    await Future<void>.delayed(const Duration(milliseconds: 100));

    final store = SqliteStore.openForTest('int-test-1', dbDir: tempDir.path);
    addTearDown(store.close);
    expect(store.count(), 10);
    final rows = store.allRowsForTest();
    expect(rows.first['site'], 'A');
    expect(rows.first['device_kind'], 'sim');
    expect(rows.first['payload'], '{"k":"v","n":0}');
    expect(rows.last['wall_time_ms'], 9);
  });

  test('connection with wrong token is rejected; nothing persists', () async {
    final ws = IOWebSocketChannel.connect('ws://127.0.0.1:${server.port}');

    ws.sink.add(jsonEncode(WsRegister(
      site: 'B',
      simSlots: 1,
      attachedPhones: const [],
      token: 'WRONG',
    ).toJson()));
    ws.sink.add(jsonEncode(WsEventBatch(events: [_ev('rejected', 1)]).toJson()));
    await ws.sink.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(File('${tempDir.path}/events_rejected.db').existsSync(), isFalse);
  });
}
