// harness/site_runner/lib/src/worker/ble_proxy_spawner.dart
//
// Spawns the ble-proxy binary on supervisor startup. Returns a
// BleProxyHandle once the proxy has bound a port and written it
// to the port-file.

library;

import 'dart:async';
import 'dart:io';

import 'ble_proxy_handle.dart';

class BleProxySpawner {
  /// Path to the ble-proxy binary. When non-empty, used verbatim.
  /// When empty (the default), resolution happens at spawn time in
  /// this order:
  ///   1. `FYP_BLE_PROXY_BIN` env var (absolute path). Set by
  ///      `harness/run.sh`, which is the canonical Mac entrypoint.
  ///   2. Walk up from `Directory.current` until a `tools/ble-proxy/
  ///      .build/release/ble-proxy` is found. Works for any CWD
  ///      inside the repo (incl. flutter's auto-CWD into
  ///      harness/site_runner).
  ///   3. Last-ditch: `tools/ble-proxy/.build/release/ble-proxy`
  ///      relative to CWD (the previous default, kept as a fallback
  ///      so we error with the same message if nothing is found).
  final String executable;
  final Duration startupTimeout;

  const BleProxySpawner({
    this.executable = '',
    this.startupTimeout = const Duration(seconds: 10),
  });

  Future<BleProxyHandle> spawn() async {
    final resolvedExe = executable.isNotEmpty
        ? executable
        : _resolveExecutable();
    if (!await File(resolvedExe).exists()) {
      throw StateError(
          'ble-proxy binary not found at $resolvedExe. '
          'Build it first: `cd tools/ble-proxy && swift build -c release`, '
          'or run via `bash harness/run.sh` which handles the build + sets '
          'FYP_BLE_PROXY_BIN.');
    }
    final tmpDir = await Directory.systemTemp.createTemp('fyp-ble-proxy-');
    final portFile = '${tmpDir.path}/port';
    final proc = await Process.start(
      resolvedExe,
      ['--port-file=$portFile'],
      mode: ProcessStartMode.normal,
    );
    // Pipe proxy's stderr through with a prefix so we can see what it's doing.
    proc.stderr.transform(const SystemEncoding().decoder).listen((chunk) {
      for (final line in chunk.split('\n')) {
        if (line.isEmpty) continue;
        stderr.writeln('[ble-proxy] $line');
      }
    });
    // Drain stdout (the proxy writes only to stderr; stdout would be
    // platform-channel noise if any).
    proc.stdout.drain<void>().catchError((_) {});
    // Race port-file appearance against proc exit.
    final exitFuture = proc.exitCode.then((code) =>
        throw StateError('ble-proxy exited before binding: code=$code'));
    final portFuture = pollPortFile(portFile, timeout: startupTimeout);
    final port = await Future.any<int>([portFuture, exitFuture]);
    return BleProxyHandle(process: proc, port: port);
  }

  /// Resolve the ble-proxy binary at spawn time when no explicit
  /// `executable` was provided. See doc on [executable] for the
  /// resolution order.
  static String _resolveExecutable() {
    final envOverride = Platform.environment['FYP_BLE_PROXY_BIN'];
    if (envOverride != null && envOverride.isNotEmpty) {
      return envOverride;
    }
    // Walk up from CWD looking for tools/ble-proxy/.build/release/ble-proxy.
    // CWD when launched via `flutter run -d macos` from harness/site_runner
    // ends up at harness/site_runner; walking up two levels finds the repo
    // root. Cap at 6 levels so we don't scan toward /.
    var dir = Directory.current;
    for (var depth = 0; depth < 6; depth++) {
      final candidate = File(
        '${dir.path}/tools/ble-proxy/.build/release/ble-proxy',
      );
      if (candidate.existsSync()) return candidate.path;
      final parent = dir.parent;
      if (parent.path == dir.path) break;
      dir = parent;
    }
    // Last-ditch — return the conventional path so the existence check in
    // spawn() produces a clear "not found at <path>" error.
    return 'tools/ble-proxy/.build/release/ble-proxy';
  }
}
