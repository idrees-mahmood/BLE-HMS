import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/ws_client.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:web_socket_channel/web_socket_channel.dart';

/// Stand up a tiny WebSocket server that records every received frame
/// for the test to inspect. Mimics the home-PC director shape from
/// Phase 1 without dragging in the harness_director package as a dep.
Future<({HttpServer server, List<String> received, int port})>
    _startEchoServer() async {
  final received = <String>[];
  final handler = webSocketHandler((WebSocketChannel ws, String? _) {
    ws.stream.listen(
      (frame) => received
          .add(frame is String ? frame : utf8.decode(frame as List<int>)),
    );
  });
  final server = await shelf_io.serve(handler, '127.0.0.1', 0);
  return (server: server, received: received, port: server.port);
}

void main() {
  group('WsClient', () {
    test('connect + register sends a WsRegister frame', () async {
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final client = WsClient(
        url: 'ws://127.0.0.1:${s.port}/',
        site: 'A',
        simSlots: 2,
        attachedPhones: const ['phone-1'],
        token: 'secret',
      );
      await client.connectAndRegister();
      // Allow the frame to land on the server side.
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await client.dispose();
      expect(s.received, hasLength(1));
      final json = jsonDecode(s.received.first) as Map<String, Object?>;
      expect(json['type'], 'register');
      expect(json['site'], 'A');
      expect(json['sim_slots'], 2);
      expect(json['attached_phones'], ['phone-1']);
      expect(json['token'], 'secret');
    });

    test('register frame carries local_time_ms', () async {
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final tBefore = DateTime.now().millisecondsSinceEpoch;
      final client = WsClient(
        url: 'ws://127.0.0.1:${s.port}/',
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'secret',
      );
      await client.connectAndRegister();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      final tAfter = DateTime.now().millisecondsSinceEpoch;
      await client.dispose();
      final json = jsonDecode(s.received.first) as Map<String, Object?>;
      final lt = json['local_time_ms'] as int;
      expect(lt, greaterThanOrEqualTo(tBefore));
      expect(lt, lessThanOrEqualTo(tAfter));
    });

    test('clockOffsetMs is null until WsRegisterAck arrives', () async {
      // Echo server does not respond — only records. clockOffsetMs
      // therefore stays null. This pins the "no ack, unknown skew"
      // semantic so downstream code can detect the unknown state.
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final client = WsClient(
        url: 'ws://127.0.0.1:${s.port}/',
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'secret',
      );
      await client.connectAndRegister();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(client.clockOffsetMs, isNull);
      await client.dispose();
    });

    test('clockOffsetMs is computed when WsRegisterAck arrives', () async {
      // Server stub that echoes a WsRegisterAck with a deliberate
      // +1000 ms offset injected into server_recv_time_ms.
      final received = <String>[];
      final handler = webSocketHandler((WebSocketChannel ws, String? _) {
        ws.stream.listen((frame) {
          final raw = frame is String ? frame : utf8.decode(frame as List<int>);
          received.add(raw);
          final json = jsonDecode(raw) as Map<String, Object?>;
          if (json['type'] == 'register') {
            final clientSend = json['local_time_ms'] as int;
            ws.sink.add(jsonEncode({
              'type': 'register_ack',
              'client_send_time_ms': clientSend,
              'server_recv_time_ms': clientSend + 1000,
            }));
          }
        });
      });
      final server = await shelf_io.serve(handler, '127.0.0.1', 0);
      addTearDown(() => server.close(force: true));

      final client = WsClient(
        url: 'ws://127.0.0.1:${server.port}/',
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'secret',
      );
      await client.connectAndRegister();
      // Wait long enough for the ack to land.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      // RTT is small (loopback, ~ a few ms), so skew should be ~1000
      // minus rtt/2. Allow ±50 ms slack for jittery test machines.
      expect(client.clockOffsetMs, isNotNull);
      expect(client.clockOffsetMs!, greaterThan(900));
      expect(client.clockOffsetMs!, lessThanOrEqualTo(1000));
      await client.dispose();
    });

    test('emitEvents batches multiple events into one EventBatch frame',
        () async {
      final s = await _startEchoServer();
      addTearDown(() => s.server.close(force: true));

      final client = WsClient(
        url: 'ws://127.0.0.1:${s.port}/',
        site: 'A',
        simSlots: 2,
        attachedPhones: const [],
        token: 'secret',
      );
      await client.connectAndRegister();

      Event ev(String testId) => Event(
            testId: testId,
            scenarioStep: null,
            site: 'A',
            role: 1,
            deviceId: 'd',
            deviceKind: DeviceKind.sim,
            wallTimeMs: 0,
            monotonicUs: 0,
            lamport: 0,
            eventType: EventType.localWrite,
            payload: const {},
          );
      await client.emitEvents([ev('t1'), ev('t1'), ev('t1')]);
      await Future<void>.delayed(const Duration(milliseconds: 30));
      await client.dispose();
      // Server received: 1 register + 1 batch = 2 frames.
      expect(s.received, hasLength(2));
      final batch = jsonDecode(s.received.last) as Map<String, Object?>;
      expect(batch['type'], 'event_batch');
      expect((batch['events'] as List), hasLength(3));
    });
  });
}
