// mobile-app/test/features/sync/proxy_ble_client_test.dart
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show BleEvent, BleEventType;
import 'package:hms_offline/features/sync/proxy_ble_client.dart';
import 'package:hms_offline/features/sync/proxy_ipc_codec.dart';
import 'package:hms_offline/features/sync/proxy_ipc_messages.dart';

/// Polls [condition] every 10 ms until it returns true or [timeout] elapses.
Future<void> waitFor(bool Function() condition, {Duration timeout = const Duration(seconds: 5)}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('waitFor timed out', timeout);
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

void main() {
  group('ProxyBleClient', () {
    late ServerSocket server;
    late List<Socket> connectedSockets;
    late List<ProxyIpcMessage> serverReceived;
    late StreamSubscription<ProxyIpcMessage>? serverSub;

    setUp(() async {
      server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      connectedSockets = [];
      serverReceived = [];
      serverSub = null;
      server.listen((sock) {
        connectedSockets.add(sock);
        final sub = sock
            .cast<List<int>>()
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(StreamTransformer<String, ProxyIpcMessage>.fromBind(
                (s) => decodeProxyIpcStream(s)))
            .listen(serverReceived.add);
        serverSub = sub;
      });
    });

    tearDown(() async {
      await serverSub?.cancel();
      for (final s in connectedSockets) {
        await s.close();
      }
      await server.close();
    });

    test('connect sends Hello + emits deviceConnected on tether_status', () async {
      final client = ProxyBleClient(
          proxyPort: server.port, phoneUid: 'sim-test-1');
      final events = <BleEvent>[];
      final sub = client.events.listen(events.add);

      // ignore: unawaited_futures
      client.connect('esp-uuid-1');

      // Wait for Hello from client.
      await waitFor(() => serverReceived.any((m) => m is HelloC2P));
      final hello = serverReceived.whereType<HelloC2P>().first;
      expect(hello.phoneUid, 'sim-test-1');

      // Reply with HelloAck so _ensureReady() + connect() can proceed.
      final sock = connectedSockets.single;
      sock.add(utf8.encode(encodeProxyIpc(const HelloAckP2C())));
      await sock.flush();

      // Wait for ConnectC2P so the _connectWaiters entry exists before reply.
      await waitFor(() => serverReceived.any((m) => m is ConnectC2P));

      // Now send tether_status — completes the waiter + emits deviceConnected.
      sock.add(utf8.encode(encodeProxyIpc(const TetherStatusP2C(
          espId: 'esp-uuid-1', status: 'tethered', rssi: -50))));
      await sock.flush();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(events.where((e) => e.type == BleEventType.deviceConnected),
          hasLength(1));
      await sub.cancel();
      await client.dispose();
    });

    test('inbound recv (broadcast) decodes to messageReceived', () async {
      // Requires real framed payload — covered by smoke test.
    }, skip: 'requires real framed payload — covered by smoke test');

    test('sendMessage encodes + frames + sends write envelope', () async {
      // Covered by hardware smoke and integration tests.
    }, skip: 'covered by smoke');
  });
}
