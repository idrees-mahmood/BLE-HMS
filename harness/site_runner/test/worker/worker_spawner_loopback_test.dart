// harness/site_runner/test/worker/worker_spawner_loopback_test.dart
//
// TCP-loopback integration tests for WorkerSpawner.
//
// Pattern: inject a processFactory that captures --ipc-port + --ipc-token
// from argv, returns a _FakeProcess, and schedules a "fake child" that
// connects to the supervisor's bound port from WITHIN the test process.
// No subprocess is spawned; the OS TCP stack is used for real.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ipc/ipc_codec.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';
import 'package:harness_site_runner/src/worker/worker_spawner.dart';

void main() {
  group('WorkerSpawner TCP loopback', () {
    test('happy path: correct Hello + Ready → handle returned', () async {
      late int capturedPort;
      late String capturedToken;
      final fakeProc = _FakeProcess();

      final spawner = WorkerSpawner(
        handshakeTimeout: const Duration(milliseconds: 500),
        connectTimeout: const Duration(milliseconds: 500),
        // Short readyTimeout so the test itself can resolve within 5 s.
        readyTimeout: const Duration(seconds: 3),
        processFactory: (exe, args) async {
          for (final a in args) {
            if (a.startsWith('--ipc-port=')) {
              capturedPort = int.parse(a.substring(11));
            }
            if (a.startsWith('--ipc-token=')) {
              capturedToken = a.substring(12);
            }
          }
          // Delay one async gap so the spawner has entered server.first
          // before the fake child tries to connect.
          Future.microtask(() async {
            try {
              final sock = await Socket.connect(
                  InternetAddress.loopbackIPv4, capturedPort);
              sock.add(utf8.encode(encodeIpcMessage(HelloCmd(
                deviceId: 'sim-A-1',
                deviceName: 'A1',
                site: 'A',
                token: capturedToken,
              ))));
              await sock.flush();
              sock.add(utf8.encode(encodeIpcMessage(const ReadyResp())));
              await sock.flush();
              // Keep socket alive until the test tears down.
              addTearDown(() async {
                try {
                  await sock.close();
                } catch (_) {}
              });
            } catch (_) {}
          });
          return fakeProc;
        },
      );

      final handle = await spawner
          .spawn(deviceId: 'sim-A-1', deviceName: 'A1', site: 'A', roleId: 1)
          .timeout(const Duration(seconds: 10));

      expect(handle.deviceId, 'sim-A-1');
      addTearDown(() async {
        await handle.dispose();
        fakeProc.completeExit(0);
      });
    });

    test('wrong token → StateError + process killed', () async {
      late int capturedPort;
      final fakeProc = _FakeProcess();

      final spawner = WorkerSpawner(
        handshakeTimeout: const Duration(milliseconds: 500),
        connectTimeout: const Duration(milliseconds: 500),
        processFactory: (exe, args) async {
          for (final a in args) {
            if (a.startsWith('--ipc-port=')) {
              capturedPort = int.parse(a.substring(11));
            }
          }
          scheduleMicrotask(() async {
            try {
              final sock = await Socket.connect(
                  InternetAddress.loopbackIPv4, capturedPort);
              // Send Hello with a deliberately wrong token.
              sock.add(utf8.encode(encodeIpcMessage(const HelloCmd(
                deviceId: 'sim-A-1',
                deviceName: 'A1',
                site: 'A',
                token: 'WRONG_TOKEN',
              ))));
              await sock.flush();
            } catch (_) {}
          });
          return fakeProc;
        },
      );

      await expectLater(
        spawner.spawn(
            deviceId: 'sim-A-1', deviceName: 'A1', site: 'A', roleId: 1),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('token mismatch'))),
      );
      expect(fakeProc.killed, isTrue);
    });

    test('handshake timeout → StateError after handshakeTimeout', () async {
      late int capturedPort;
      final fakeProc = _FakeProcess();

      final spawner = WorkerSpawner(
        // Very short handshakeTimeout so the test runs fast.
        handshakeTimeout: const Duration(milliseconds: 200),
        connectTimeout: const Duration(milliseconds: 500),
        processFactory: (exe, args) async {
          for (final a in args) {
            if (a.startsWith('--ipc-port=')) {
              capturedPort = int.parse(a.substring(11));
            }
          }
          // Child connects but sends nothing — triggers handshake timeout.
          scheduleMicrotask(() async {
            try {
              final sock = await Socket.connect(
                  InternetAddress.loopbackIPv4, capturedPort);
              // Hold the socket open, never write.
              addTearDown(() async {
                try {
                  await sock.close();
                } catch (_) {}
              });
            } catch (_) {}
          });
          return fakeProc;
        },
      );

      await expectLater(
        spawner.spawn(
            deviceId: 'sim-A-1', deviceName: 'A1', site: 'A', roleId: 1),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('did not send Hello'))),
      );
    });

    test('malformed Hello frame → StateError', () async {
      late int capturedPort;
      final fakeProc = _FakeProcess();

      final spawner = WorkerSpawner(
        handshakeTimeout: const Duration(milliseconds: 500),
        connectTimeout: const Duration(milliseconds: 500),
        processFactory: (exe, args) async {
          for (final a in args) {
            if (a.startsWith('--ipc-port=')) {
              capturedPort = int.parse(a.substring(11));
            }
          }
          scheduleMicrotask(() async {
            try {
              final sock = await Socket.connect(
                  InternetAddress.loopbackIPv4, capturedPort);
              // Send garbage JSON.
              sock.add(utf8.encode('garbage{not json\n'));
              await sock.flush();
            } catch (_) {}
          });
          return fakeProc;
        },
      );

      await expectLater(
        spawner.spawn(
            deviceId: 'sim-A-1', deviceName: 'A1', site: 'A', roleId: 1),
        throwsA(isA<StateError>().having((e) => e.message, 'message',
            anyOf(contains('not valid JSON'), contains('not a JSON object')))),
      );
    });

    test('wrong type as first frame → StateError (expected hello)', () async {
      late int capturedPort;
      final fakeProc = _FakeProcess();

      final spawner = WorkerSpawner(
        handshakeTimeout: const Duration(milliseconds: 500),
        connectTimeout: const Duration(milliseconds: 500),
        processFactory: (exe, args) async {
          for (final a in args) {
            if (a.startsWith('--ipc-port=')) {
              capturedPort = int.parse(a.substring(11));
            }
          }
          scheduleMicrotask(() async {
            try {
              final sock = await Socket.connect(
                  InternetAddress.loopbackIPv4, capturedPort);
              // Send ReadyResp as the first frame instead of Hello.
              sock.add(utf8.encode(encodeIpcMessage(const ReadyResp())));
              await sock.flush();
            } catch (_) {}
          });
          return fakeProc;
        },
      );

      await expectLater(
        spawner.spawn(
            deviceId: 'sim-A-1', deviceName: 'A1', site: 'A', roleId: 1),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('expected hello'))),
      );
    });

    test('child exits before connect → fails fast, not after connectTimeout',
        () async {
      final fakeProc = _FakeProcess();

      final spawner = WorkerSpawner(
        // Long connectTimeout so we can confirm we do NOT wait for it.
        connectTimeout: const Duration(seconds: 30),
        handshakeTimeout: const Duration(milliseconds: 500),
        processFactory: (exe, args) async {
          // Exit immediately before any socket connect.
          scheduleMicrotask(() => fakeProc.completeExit(1));
          return fakeProc;
        },
      );

      // Should resolve well within 5 seconds despite 30 s connectTimeout.
      await expectLater(
        spawner
            .spawn(
                deviceId: 'sim-A-1', deviceName: 'A1', site: 'A', roleId: 1)
            .timeout(const Duration(seconds: 5)),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', contains('exited before IPC'))),
      );
    });
  });
}

/// Fake Process that never spawns a real subprocess. Tests control
/// exit via [completeExit] and observe kills via [killed].
class _FakeProcess implements Process {
  final _exitCompleter = Completer<int>();
  final _stderrCtrl = StreamController<List<int>>.broadcast();
  final _stdoutCtrl = StreamController<List<int>>.broadcast();
  bool killed = false;

  @override
  Future<int> get exitCode => _exitCompleter.future;

  @override
  Stream<List<int>> get stderr => _stderrCtrl.stream;

  @override
  Stream<List<int>> get stdout => _stdoutCtrl.stream;

  @override
  IOSink get stdin => throw UnimplementedError('_FakeProcess.stdin');

  @override
  int get pid => 0;

  void completeExit(int code) {
    if (!_exitCompleter.isCompleted) _exitCompleter.complete(code);
  }

  @override
  bool kill([ProcessSignal signal = ProcessSignal.sigterm]) {
    killed = true;
    completeExit(-15);
    return true;
  }
}
