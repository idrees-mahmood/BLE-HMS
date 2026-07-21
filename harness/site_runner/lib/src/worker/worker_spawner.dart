// harness/site_runner/lib/src/worker/worker_spawner.dart
//
// Production spawner. Binds a loopback TCP ServerSocket, generates a
// 128-bit handshake token, then spawns the SAME running flutter binary
// with --child + identity + --ipc-port + --ipc-token args.
//
// Why TCP instead of stdin/stdout?
// On macOS, Flutter's engine NSLog-redirects the child's stdout pipe.
// proc.stdout receives nothing, the old stdin/stdout IPC never
// delivers ReadyResp, and the supervisor SIGTERMs after 30 s.
// TCP loopback is unaffected.
//
// Security stance:
// - Loopback-only (InternetAddress.loopbackIPv4).
// - Ephemeral port selected by the kernel (port: 0).
// - 128-bit Random.secure() token, base64url-encoded.
// - ServerSocket closed in finally on every path.
// - Token visible in process argv to same-user processes (ps/procfs).
//   Acceptable trust boundary for the evaluation harness.

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../ipc/ipc_messages.dart';
import 'worker_handle.dart';

class WorkerSpawner {
  /// Path to the flutter binary to spawn. Defaults to
  /// [Platform.resolvedExecutable] so a packaged .app bundle spawns
  /// itself; can be overridden for tests.
  final String executable;
  final Duration readyTimeout;

  /// How long to wait for the child to connect after spawn.
  final Duration connectTimeout;

  /// How long to wait for the Hello frame after the socket is
  /// accepted. Bounds a connected-but-silent process so it cannot
  /// hang spawn indefinitely.
  final Duration handshakeTimeout;

  /// Injectable process factory for tests. Defaults to Process.start
  /// with ProcessStartMode.normal.
  final Future<Process> Function(String exe, List<String> args)?
      processFactory;

  const WorkerSpawner({
    String? executable,
    this.readyTimeout = const Duration(seconds: 30),
    this.connectTimeout = const Duration(seconds: 30),
    this.handshakeTimeout = const Duration(seconds: 5),
    this.processFactory,
  }) : executable = executable ?? '';

  Future<WorkerHandle> spawn({
    required String deviceId,
    required String deviceName,
    required String site,
    required int roleId,
    String? pinnedEspDeviceId,
    int? proxyPort,
  }) async {
    // 1. Bind loopback ephemeral port. Only one connection is
    //    expected; ServerSocket closed in finally on every path.
    final server =
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);

    Process? proc;
    Socket? socket;
    try {
      // 2. Generate 128-bit handshake token.
      final rng = Random.secure();
      final tokenBytes = Uint8List.fromList(
          List<int>.generate(16, (_) => rng.nextInt(256)));
      final tokenB64 = base64Url.encode(tokenBytes);

      // 3. Spawn child with IPC coordinates in argv.
      final exe =
          executable.isEmpty ? Platform.resolvedExecutable : executable;
      final args = <String>[
        '--child',
        // Disable Dart VM service in child to avoid port conflicts.
        '--enable-vm-service=false',
        '--device-id=$deviceId',
        '--device-name=$deviceName',
        '--site=$site',
        '--role-id=$roleId',
        '--ipc-port=${server.port}',
        '--ipc-token=$tokenB64',
        if (pinnedEspDeviceId != null) '--pinned-esp=$pinnedEspDeviceId',
        if (proxyPort != null) '--proxy-port=$proxyPort',
      ];
      final factory = processFactory ??
          ((e, a) => Process.start(e, a, mode: ProcessStartMode.normal));
      proc = await factory(exe, args);

      // 4. Race: first accept vs child exit.
      // If the child exits before connecting we want to fail fast,
      // not wait the full connectTimeout.
      final exitCompleter = Completer<Socket>();
      final exitWatch = proc.exitCode.then((code) {
        if (!exitCompleter.isCompleted) {
          exitCompleter.completeError(StateError(
              'worker $deviceId exited before IPC connect: code=$code'));
        }
      });

      final acceptFuture = server
          .first
          .timeout(
            connectTimeout,
            onTimeout: () => throw TimeoutException(
                'worker $deviceId did not connect within $connectTimeout'),
          )
          .then((s) {
        if (!exitCompleter.isCompleted) exitCompleter.complete(s);
        return s;
      });

      // Suppress unhandled errors on the branches that lose the race.
      // exitWatch: void return, plain catchError is fine.
      // acceptFuture: returns Socket — we never use this unawaited
      // copy, but we need catchError to return Socket to satisfy
      // the type checker. Rethrowing means the error propagates to
      // the zone error handler; that's fine because exitCompleter
      // already holds the error we care about.
      unawaited(exitWatch.catchError((_) {}));
      // ignore: unawaited_futures
      acceptFuture.ignore();

      socket = await exitCompleter.future;
      socket.setOption(SocketOption.tcpNoDelay, true);

      // 5. Handshake: bespoke first-frame read.
      // NOT decodeIpcStream (which silently drops malformed frames).
      // We use a StreamIterator so we can consume exactly one line
      // then pass the remainder to WorkerHandle.
      final lines = socket
          .cast<List<int>>()
          .transform(const Utf8Decoder(allowMalformed: true))
          .transform(const LineSplitter());
      final iterator = StreamIterator<String>(lines);

      late final bool hasFirst;
      try {
        hasFirst = await iterator.moveNext().timeout(handshakeTimeout);
      } on TimeoutException {
        throw StateError(
            'worker $deviceId did not send Hello within $handshakeTimeout');
      }
      if (!hasFirst) {
        throw StateError(
            'worker $deviceId closed socket before sending Hello');
      }
      final firstLine = iterator.current;

      final Map<String, Object?> firstJson;
      try {
        final decoded = jsonDecode(firstLine);
        if (decoded is! Map<String, Object?>) {
          throw StateError(
              'worker $deviceId Hello frame is not a JSON object: '
              '$firstLine');
        }
        firstJson = decoded;
      } on FormatException catch (e) {
        throw StateError(
            'worker $deviceId Hello frame is not valid JSON: $e');
      }

      if (firstJson['type'] != 'hello') {
        throw StateError(
            'worker $deviceId first frame had type=${firstJson['type']}, '
            'expected hello');
      }

      final hello = HelloCmd.fromJson(firstJson);
      if (hello.token == null) {
        throw StateError('worker $deviceId Hello missing token field');
      }
      // Regular == is fine: single-shot rendezvous, no timing oracle.
      if (hello.token != tokenB64) {
        throw StateError(
            'worker $deviceId IPC handshake failed: token mismatch');
      }

      // 6. Build the rest-of-stream from the iterator's tail.
      // Re-append '\n' to each line: LineSplitter strips newlines, but
      // WorkerHandle passes the stream to decodeIpcStream which uses
      // '\n' as the frame boundary. Without it, no messages are parsed.
      final restLines = _drainIterator(iterator).map((l) => '$l\n');

      // 7. Silently drain proc.stdout — it's the NSLog dump hole on
      //    macOS. Supervisor doesn't care about it.
      unawaited(proc.stdout
          .drain<void>()
          .catchError((_) {/* ignore */}));

      // 8. Construct WorkerHandle over the TCP socket. Capture non-null
      // local references so the kill/flush closures don't crash if the
      // outer `socket?`/`proc?` vars are ever re-assigned on a race path.
      final sockRef = socket;
      final procRef = proc;
      final handle = WorkerHandle.fromStreams(
        deviceId: deviceId,
        stdoutLines: restLines,
        stderrLines: procRef.stderr
            .transform(const Utf8Decoder(allowMalformed: true))
            .transform(const LineSplitter()),
        stdinSink: sockRef,
        exitCode: procRef.exitCode,
        kill: () {
          try {
            sockRef.destroy();
          } catch (_) {/* best-effort */}
          try {
            return procRef.kill();
          } catch (_) {
            return false;
          }
        },
        flushStdin: () => sockRef.flush(),
      );

      // 9. Await ReadyResp within readyTimeout.
      try {
        await handle.ready.timeout(readyTimeout);
      } on TimeoutException {
        await handle.dispose();
        rethrow;
      }

      return handle;
    } catch (e) {
      // Clean up on any failure path before re-throwing.
      try {
        socket?.destroy();
      } catch (_) {}
      try {
        proc?.kill();
      } catch (_) {}
      rethrow;
    } finally {
      // ServerSocket MUST close on every path — happy, timeout, auth
      // failure, child-exit race. This is the single enforced close.
      try {
        await server.close();
      } catch (_) {}
    }
  }
}

/// Yield the remaining elements of [iterator] until exhausted.
/// Cancellation propagates back to the underlying socket stream.
Stream<String> _drainIterator(StreamIterator<String> iterator) async* {
  try {
    while (await iterator.moveNext()) {
      yield iterator.current;
    }
  } finally {
    await iterator.cancel();
  }
}
