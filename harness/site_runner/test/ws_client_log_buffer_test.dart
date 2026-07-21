import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/log_buffer.dart';
import 'package:harness_site_runner/src/ws_client.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Stand up a tiny WS server that records every received frame. Mirrors
/// the helper used by ws_client_test.dart but exposes the lifecycle so
/// we can stop and restart it on the same port.
class _TestServer {
  HttpServer? _server;
  final List<String> received = [];
  int port = 0;

  Future<void> start({int? port}) async {
    final handler = webSocketHandler((WebSocketChannel ws, String? _) {
      ws.stream.listen(
        (frame) => received
            .add(frame is String ? frame : utf8.decode(frame as List<int>)),
        onError: (_) {},
        cancelOnError: true,
      );
    });
    _server = await shelf_io.serve(handler, '127.0.0.1', port ?? 0);
    this.port = _server!.port;
  }

  Future<void> stop() async {
    await _server?.close(force: true);
    _server = null;
  }
}

Event _ev(String testId, int lamport) => Event(
      testId: testId,
      scenarioStep: null,
      site: 'A',
      role: 1,
      deviceId: 'd',
      deviceKind: DeviceKind.sim,
      wallTimeMs: 1700000000000 + lamport,
      monotonicUs: lamport * 1000,
      lamport: lamport,
      eventType: EventType.localWrite,
      payload: {'seq': lamport},
    );

/// Pull every event out of received `event_batch` frames, in arrival order.
List<Event> _flattenBatches(List<String> received) {
  final out = <Event>[];
  for (final raw in received) {
    final json = jsonDecode(raw) as Map<String, Object?>;
    if (json['type'] != 'event_batch') continue;
    final msg = WsMessage.fromJson(json) as WsEventBatch;
    out.addAll(msg.events);
  }
  return out;
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('ws_logbuf_test_');
  });

  tearDown(() async {
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  });

  group('WsClient + LogBuffer', () {
    test('killing WS mid-stream and reconnecting loses no events', () async {
      final s = _TestServer();
      await s.start();
      addTearDown(() => s.stop());

      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      var client = WsClient(
        url: 'ws://127.0.0.1:${s.port}/',
        site: 'A',
        simSlots: 2,
        attachedPhones: const [],
        token: 'secret',
        logBuffer: buf,
      );
      await client.connectAndRegister();
      await client.emitEvents([_ev('t1', 1), _ev('t1', 2)]);
      await client.drainOnce();
      // Allow the server to record the in-flight frames.
      await Future<void>.delayed(const Duration(milliseconds: 30));

      // Kill the WS server and dispose the live client — simulates a
      // hard mid-stream failure (laptop also crashes / restarts).
      final firstPort = s.port;
      await s.stop();
      await client.dispose();

      // Spin up a brand-new offline client (no connect call yet) and
      // queue more events. They go straight to disk because there is
      // no socket to drain through.
      client = WsClient(
        url: 'ws://127.0.0.1:$firstPort/',
        site: 'A',
        simSlots: 2,
        attachedPhones: const [],
        token: 'secret',
        logBuffer: buf,
      );
      await client.emitEvents([_ev('t1', 3), _ev('t1', 4)]);
      await client.drainOnce();
      // Buffer must have something on disk — proves nothing was lost.
      expect(await buf.currentSize(), greaterThan(0));

      // Restart the server on the same port and reconnect.
      await s.start(port: firstPort);
      await client.connectAndRegister();
      await client.drainOnce();
      // Allow the drained batch to arrive.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await client.dispose();

      final delivered = _flattenBatches(s.received);
      final lamports = delivered.map((e) => e.lamport).toSet();
      expect(lamports, containsAll({1, 2, 3, 4}),
          reason: 'every emitted event must reach the server across reconnect');
      expect(await buf.currentSize(), 0,
          reason: 'buffer must drain to empty after successful flush');
    });

    test('buffer accepts events while disconnected', () async {
      final s = _TestServer();
      await s.start();
      addTearDown(() => s.stop());

      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't2');
      final client = WsClient(
        url: 'ws://127.0.0.1:${s.port}/',
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'secret',
        logBuffer: buf,
      );
      // Note: never call connectAndRegister — emit while fully offline.
      await client.emitEvents([_ev('t2', 1), _ev('t2', 2), _ev('t2', 3)]);
      // Nothing went to the wire.
      expect(s.received, isEmpty);
      // But everything is on disk waiting.
      final pending = <Event>[];
      await buf.flush((batch) async {
        pending.addAll(batch);
        return true;
      });
      expect(pending.map((e) => e.lamport), [1, 2, 3]);
    });

    test('reconnect drains buffered events', () async {
      final s = _TestServer();
      await s.start();
      addTearDown(() => s.stop());

      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't3');
      // Pre-seed the buffer as if a previous instance had crashed before
      // it could ship its events.
      await buf.enqueue(_ev('t3', 10));
      await buf.enqueue(_ev('t3', 11));
      await buf.enqueue(_ev('t3', 12));

      final client = WsClient(
        url: 'ws://127.0.0.1:${s.port}/',
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'secret',
        logBuffer: buf,
      );
      await client.connectAndRegister();
      await client.drainOnce();
      // Allow the drained batch to arrive on the server.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await client.dispose();

      final delivered = _flattenBatches(s.received);
      expect(delivered.map((e) => e.lamport), [10, 11, 12]);
      expect(await buf.currentSize(), 0);
    });
  });
}
