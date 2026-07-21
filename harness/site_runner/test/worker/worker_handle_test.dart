// harness/site_runner/test/worker/worker_handle_test.dart
//
// Tests WorkerHandle against a FAKE process. We construct
// WorkerHandle directly from in-memory streams + sinks rather than
// spawning Process.start. The real Process integration is exercised
// in the manual hardware smoke — spawning a Flutter app in a unit test
// is too slow and brittle.

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ipc/ipc_codec.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';
import 'package:harness_site_runner/src/worker/worker_handle.dart';

void main() {
  group('WorkerHandle', () {
    test('ready completes when ReadyResp arrives', () async {
      final fake = _FakeProcess();
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      fake.emit(const ReadyResp());
      await h.ready.timeout(const Duration(seconds: 1));
    });

    test('sendAction completes when matching ActionResp arrives', () async {
      final fake = _FakeProcess();
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final fut = h.sendAction(
        correlationId: 'c-1', kind: 'CreatePatient', params: {});
      // The supervisor wrote an ActionCmd to stdin.
      final stdinSeen = await fake.stdinReceived.first;
      expect((stdinSeen as ActionCmd).correlationId, 'c-1');

      // Worker sends a response.
      fake.emit(const ActionResp(correlationId: 'c-1', ok: true,
        result: {'row_id': 'P1'}));
      final resp = await fut.timeout(const Duration(seconds: 1));
      expect(resp.ok, isTrue);
      expect(resp.result?['row_id'], 'P1');
    });

    test('sendAction times out when no response arrives', () async {
      final fake = _FakeProcess();
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
        ipcTimeout: const Duration(milliseconds: 50),
      );
      expect(
        () => h.sendAction(
          correlationId: 'c-1', kind: 'CreatePatient', params: {}),
        throwsA(isA<TimeoutException>()),
      );
    });

    test('TetherStatusEvent arrives on tetherEvents stream', () async {
      final fake = _FakeProcess();
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final got = <TetherStatusEvent>[];
      final sub = h.tetherEvents.listen(got.add);
      fake.emit(const TetherStatusEvent(status: 'tethered',
        peerId: 'esp-XX', rssi: -55));
      await Future<void>.delayed(Duration.zero);
      expect(got, hasLength(1));
      expect(got.single.status, 'tethered');
      await sub.cancel();
    });

    test('shutdown sends ShutdownCmd and awaits exit', () async {
      final fake = _FakeProcess();
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final fut = h.shutdown(grace: const Duration(milliseconds: 100));
      // Verify ShutdownCmd was written.
      final seen = await fake.stdinReceived.first;
      expect(seen, isA<ShutdownCmd>());
      // Simulate clean exit.
      fake.completeExit(0);
      await fut.timeout(const Duration(seconds: 1));
    });

    test('shutdown kills the process after grace period', () async {
      final fake = _FakeProcess();
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final fut = h.shutdown(grace: const Duration(milliseconds: 50));
      // Don't complete exit. Grace expires → kill() called.
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(fake.killed, isTrue);
      // Now simulate forced exit so the shutdown future resolves.
      fake.completeExit(143);
      await fut.timeout(const Duration(seconds: 1));
    });

    test('dispose closes streams and fails pending requests', () async {
      final fake = _FakeProcess();
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
      );
      final inFlight = h.sendAction(
          correlationId: 'c-1', kind: 'CreatePatient', params: {});
      await h.dispose();
      expect(inFlight, throwsA(isA<StateError>()));
    });

    test('flushStdin callback fires after each _send', () async {
      final fake = _FakeProcess();
      var flushCount = 0;
      final h = WorkerHandle.fromStreams(
        deviceId: 'sim-A-1',
        stdoutLines: fake.stdoutLines,
        stderrLines: const Stream.empty(),
        stdinSink: fake.stdinSink,
        exitCode: fake.exitCodeFuture,
        kill: fake.kill,
        flushStdin: () async => flushCount++,
      );
      fake.emit(const ReadyResp());
      await h.ready.timeout(const Duration(seconds: 1));
      await h.sendAction(
        correlationId: 'c-1',
        kind: 'X',
        params: {},
      ).timeout(const Duration(seconds: 1), onTimeout: () {
        fake.emit(const ActionResp(correlationId: 'c-1', ok: true));
        return const ActionResp(correlationId: 'c-1', ok: true);
      });
      fake.emit(const ActionResp(correlationId: 'c-1', ok: true));
      await Future<void>.delayed(Duration.zero);
      // At least the ActionCmd send should have triggered one flush.
      expect(flushCount, greaterThanOrEqualTo(1));
    });
  });
}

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
