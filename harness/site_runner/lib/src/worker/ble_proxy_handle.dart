// harness/site_runner/lib/src/worker/ble_proxy_handle.dart
//
// Supervisor-side wrapper around the running ble-proxy Process. Owns
// the process lifecycle, exposes the proxy's TCP port for clients to
// connect to.

library;

import 'dart:async';
import 'dart:io';

class BleProxyHandle {
  final Process process;
  final int port;
  bool _shuttingDown = false;

  BleProxyHandle({required this.process, required this.port});

  Future<void> shutdown({
    Duration grace = const Duration(seconds: 3),
  }) async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    // Try graceful: connect, send shutdown, wait grace.
    try {
      final s = await Socket.connect(
          InternetAddress.loopbackIPv4, port,
          timeout: const Duration(milliseconds: 500));
      s.add('{"type":"shutdown"}\n'.codeUnits);
      await s.flush();
      await s.close();
    } catch (_) {
      // Fall through to SIGTERM.
    }
    try {
      await process.exitCode.timeout(grace);
    } on TimeoutException {
      process.kill();
      await process.exitCode;
    }
  }
}

/// Polls [path] until the file appears + contains an integer, or until
/// [timeout] elapses. Throws [TimeoutException] if not.
Future<int> pollPortFile(String path,
    {Duration timeout = const Duration(seconds: 5),
    Duration interval = const Duration(milliseconds: 50)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    final f = File(path);
    if (await f.exists()) {
      final raw = (await f.readAsString()).trim();
      final port = int.tryParse(raw);
      if (port != null) return port;
    }
    await Future<void>.delayed(interval);
  }
  throw TimeoutException('port file $path did not appear', timeout);
}
