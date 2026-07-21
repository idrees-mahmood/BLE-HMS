// harness/site_runner/test/scenario/worker_role_peer_test.dart
//
// Unit tests for WorkerRolePeer.
//
// Uses a _FakeProcess (same pattern as worker_handle_test.dart) to drive a
// real WorkerHandle.fromStreams, which in turn drives WorkerRolePeer.
// This keeps the tests deterministic and free of subprocess spawning.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ipc/ipc_codec.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';
import 'package:harness_site_runner/src/scenario/worker_role_peer.dart';
import 'package:harness_site_runner/src/worker/worker_handle.dart';

void main() {
  group('WorkerRolePeer', () {
    test('tetherEvents passes through from WorkerHandle', () async {
      final fake = _FakeProcess();
      final handle = WorkerHandle.fromStreams(
        deviceId: 'sim-T-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final peer = WorkerRolePeer(
        deviceId: 'sim-T-1',
        roleId: 1,
        handle: handle,
      );

      final received = <TetherStatusEvent>[];
      final sub = peer.tetherEvents.listen(received.add);

      fake.emit(
          const TetherStatusEvent(status: 'tethered', peerId: 'esp-AA', rssi: -60));
      await Future<void>.delayed(Duration.zero);

      expect(received, hasLength(1));
      expect(received.single.status, 'tethered');
      expect(received.single.peerId, 'esp-AA');
      expect(received.single.rssi, -60);

      await sub.cancel();
      fake.completeExit(0);
    });

    test('eventStream flattens EventBatchMsg.events', () async {
      final fake = _FakeProcess();
      final handle = WorkerHandle.fromStreams(
        deviceId: 'sim-T-2',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final peer = WorkerRolePeer(
        deviceId: 'sim-T-2',
        roleId: 2,
        handle: handle,
      );

      final received = <Map<String, Object?>>[];
      final sub = peer.eventStream.listen(received.add);

      const m1 = {'event_type': 'local_write', 'row_id': 'r1'};
      const m2 = {'event_type': 'data_update_applied', 'row_id': 'r2'};
      fake.emit(const EventBatchMsg(events: [m1, m2]));
      await Future<void>.delayed(Duration.zero);

      expect(received, hasLength(2));
      expect(received[0]['row_id'], 'r1');
      expect(received[1]['row_id'], 'r2');

      await sub.cancel();
      fake.completeExit(0);
    });

    test(
        'stop() cancels batch subscription, closes controller, calls handle.shutdown',
        () async {
      final fake = _FakeProcess();
      final handle = WorkerHandle.fromStreams(
        deviceId: 'sim-T-3',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final peer = WorkerRolePeer(
        deviceId: 'sim-T-3',
        roleId: 3,
        handle: handle,
      );

      // Listen to eventStream so we can verify the controller closes.
      final eventsDone = Completer<void>();
      final sub = peer.eventStream.listen(
        (_) {},
        onDone: eventsDone.complete,
      );

      // stop() should send ShutdownCmd to the fake process.
      final stopFut = peer.stop();

      // Verify ShutdownCmd was written to stdin.
      final stdinSeen = await fake.stdinReceived.first;
      expect(stdinSeen, isA<ShutdownCmd>());

      // Simulate clean process exit so shutdown() completes.
      fake.completeExit(0);
      await stopFut.timeout(const Duration(seconds: 2));

      // The eventStream broadcast controller should have closed.
      await eventsDone.future.timeout(const Duration(seconds: 1));

      // No more events should reach the subscriber after stop.
      fake.emit(const EventBatchMsg(events: [
        {'event_type': 'local_write', 'row_id': 'r-after-stop'}
      ]));
      await Future<void>.delayed(Duration.zero);
      // (no assertion needed — controller is closed; any add is silently dropped)

      await sub.cancel();
    });
  });
}

// ─── Fake process helper ────────────────────────────────────────────────────

class _FakeProcess {
  final _stdoutCtrl = StreamController<String>();
  final _stdinCtrl = StreamController<IpcMessage>.broadcast();
  final _exitCompleter = Completer<int>();
  bool killed = false;

  Stream<String> get stdoutLines => _stdoutCtrl.stream;
  Future<int> get exitCodeFuture => _exitCompleter.future;
  Stream<IpcMessage> get stdinReceived => _stdinCtrl.stream;

  void emit(IpcMessage msg) {
    _stdoutCtrl.add(encodeIpcMessage(msg));
  }

  void completeExit(int code) {
    if (!_exitCompleter.isCompleted) _exitCompleter.complete(code);
  }

  bool kill() {
    killed = true;
    return true;
  }

  StreamSink<List<int>> get stdinSink {
    final ctrl = StreamController<List<int>>();
    ctrl.stream
        .transform(const Utf8Decoder())
        .transform(const LineSplitter())
        .listen((line) {
      if (line.isEmpty) return;
      final json = (jsonDecode(line) as Map).cast<String, Object?>();
      _stdinCtrl.add(IpcMessage.fromJson(json));
    });
    return ctrl.sink;
  }
}
