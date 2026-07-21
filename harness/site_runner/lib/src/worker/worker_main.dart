// harness/site_runner/lib/src/worker/worker_main.dart
//
// Child-process entry. Called from main.dart when `--child` is present.
// Parses CLI args, connects to the supervisor's TCP IPC port, sends
// HelloCmd (with token) FIRST, then initialises Flutter + SimPhoneNode,
// sends ReadyResp, and runs the WorkerRuntime until shutdown.
//
// Order is structurally enforced:
//   socket.connect → send Hello → Flutter init → SimPhoneNode setup
//   → send Ready → dispatcher loop → node.stop → socket.close → exit 0
//
// Logs go to stderr; parent supervisor prefixes them with the device
// id when piping to the operator console.

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart' show WidgetsFlutterBinding;
import 'package:hms_offline/features/sync/ble_client.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/proxy_ble_client.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';

import '../ipc/ipc_codec.dart';
import '../ipc/ipc_messages.dart';
import '../scenario/sim_role_runtime.dart';
import '../sim_phone_node.dart';
import 'worker_runtime.dart';

/// Runs the child process from argv. Never returns until the runtime
/// receives ShutdownCmd or the socket closes.
///
/// The entire body runs inside a [runZoned] that redirects every
/// `print()` call to stderr. Without this, Dart `print` (which is
/// what Flutter framework logs like `[SYNC_ENGINE] …` use under the
/// hood) goes to stdout — and on macOS Flutter children stdout is
/// captured by the engine's NSLog redirection and silently drained
/// by the supervisor. Stderr keeps the supervisor's `[worker $deviceId]`
/// prefix so all child diagnostics land in the operator console.
Future<int> runWorker(List<String> args) => runZoned<Future<int>>(
      () => _runWorkerImpl(args),
      zoneSpecification: ZoneSpecification(
        print: (self, parent, zone, line) {
          stderr.writeln(line);
        },
      ),
    );

Future<int> _runWorkerImpl(List<String> args) async {
  final parsed = _parseArgs(args);

  // ── Hello-first ────────────────────────────────────────────────────
  // Connect to supervisor and send Hello BEFORE any Flutter/BLE init.
  // Supervisor's handshake gate reads the first frame strictly —
  // anything that delays this line risks a handshakeTimeout.
  final socket = await Socket.connect(
    InternetAddress.loopbackIPv4,
    parsed.ipcPort,
    timeout: const Duration(seconds: 10),
  );
  socket.setOption(SocketOption.tcpNoDelay, true);

  final hello = HelloCmd(
    deviceId: parsed.deviceId,
    deviceName: parsed.deviceName,
    site: parsed.site,
    pinnedEspDeviceId: parsed.pinnedEspDeviceId,
    token: parsed.ipcToken,
  );
  socket.add(utf8.encode(encodeIpcMessage(hello)));
  await socket.flush();

  // ── Flutter + BLE stack ────────────────────────────────────────────
  // One BLEManager per process → one FlutterReactiveBle singleton per
  // process. Multi-phone races are gone by construction.
  WidgetsFlutterBinding.ensureInitialized();

  final node = SimPhoneNode(
    deviceId: parsed.deviceId,
    deviceName: parsed.deviceName,
    bleManagerFactory: parsed.proxyPort != null
        ? () => ProxyBleClient(
              proxyPort: parsed.proxyPort!,
              phoneUid: parsed.deviceId,
            )
        : () => BLEManager(const MessageHandler()),
    tetherSessionFactory: (BleClient mgr) => TetherSession(
      bleManager: mgr,
      preflight: BlePreflight(),
    ),
    pinnedEspDeviceId: parsed.pinnedEspDeviceId,
  );
  await node.start();
  final runtime = SimRoleRuntime.forNode(
    roleId: parsed.roleId,
    deviceId: parsed.deviceId,
    node: node,
  );

  // socket → IpcMessage stream (replaces stdin)
  final incoming = decodeIpcStream(
    socket.cast<List<int>>().transform(const Utf8Decoder(allowMalformed: true)),
  );

  void send(IpcMessage m) {
    // NO per-message flush. IOSink.flush() sets `_isBound = true` for
    // the duration of the flush, and any subsequent socket.add() during
    // that window throws StateError("StreamSink is bound to a stream").
    // Under bursty load (sync_engine emitting LocalWriteEvent +
    // DataUpdateEvent + ActionResp all on adjacent microtasks) the
    // fire-and-forget flush from the previous send is reliably still
    // running when the next send arrives → crash. TCP_NODELAY is set
    // on the socket (line 66) so the kernel pushes each write promptly
    // without an explicit flush. We only need flush() for the Hello
    // handshake where structural ordering matters.
    try {
      socket.add(utf8.encode(encodeIpcMessage(m)));
    } catch (e) {
      stderr.writeln('[worker ${parsed.deviceId}] ipc send failed: $e');
    }
  }

  // Wire the dispatcher BEFORE sending Ready so the supervisor doesn't
  // see ReadyResp before the WorkerRuntime is ready to handle messages.
  final dispatcher = WorkerRuntime(
    runtime: runtime,
    tetherStatusStream: node.statusStream,
    localWritesStream: node.virtualPhone.syncEngine.localWrites,
    dataUpdatesAppliedStream: node.virtualPhone.syncEngine.dataUpdatesApplied,
    digestAnnouncedStream: node.virtualPhone.syncEngine.digestAnnounced,
    site: parsed.site,
    incoming: incoming,
    send: send,
  );

  // ── ReadyResp ──────────────────────────────────────────────────────
  // Send strictly after Hello (structural) and after WorkerRuntime is
  // wired (semantic). Supervisor's ready future resolves here.
  send(const ReadyResp());

  // Kick the tether AFTER the dispatcher is wired so the first status
  // transitions are captured.
  unawaited(node.beginTether());

  await dispatcher.run();
  await node.stop();
  try {
    await socket.close();
  } catch (_) {/* best-effort */}
  return 0;
}

class _ParsedArgs {
  final String deviceId;
  final String deviceName;
  final String site;
  final int roleId;
  final String? pinnedEspDeviceId;
  final int ipcPort;
  final String ipcToken;
  final int? proxyPort;

  const _ParsedArgs({
    required this.deviceId,
    required this.deviceName,
    required this.site,
    required this.roleId,
    required this.ipcPort,
    required this.ipcToken,
    this.pinnedEspDeviceId,
    this.proxyPort,
  });
}

_ParsedArgs _parseArgs(List<String> args) {
  String? deviceId;
  String? deviceName;
  String? site;
  int? roleId;
  String? pinned;
  int? ipcPort;
  String? ipcToken;
  int? proxyPort;

  for (final a in args) {
    if (a == '--child') continue;
    if (a.startsWith('--device-id=')) deviceId = a.substring(12);
    if (a.startsWith('--device-name=')) deviceName = a.substring(14);
    if (a.startsWith('--site=')) site = a.substring(7);
    if (a.startsWith('--role-id=')) {
      final raw = a.substring(10);
      roleId = int.tryParse(raw) ??
          (throw ArgumentError('--role-id must be an integer, got: $raw'));
    }
    if (a.startsWith('--pinned-esp=')) pinned = a.substring(13);
    if (a.startsWith('--ipc-port=')) {
      final raw = a.substring(11);
      ipcPort = int.tryParse(raw) ??
          (throw ArgumentError('--ipc-port must be an integer, got: $raw'));
    }
    if (a.startsWith('--ipc-token=')) ipcToken = a.substring(12);
    if (a.startsWith('--proxy-port=')) {
      final raw = a.substring(13);
      proxyPort = int.tryParse(raw) ??
          (throw ArgumentError('--proxy-port must be an integer, got: $raw'));
    }
  }

  return _ParsedArgs(
    deviceId: deviceId ??
        (throw ArgumentError('--device-id=<id> required for --child mode')),
    deviceName: deviceName ?? deviceId,
    site: site ??
        (throw ArgumentError('--site=<label> required for --child mode')),
    roleId: roleId ??
        (throw ArgumentError('--role-id=<int> required for --child mode')),
    ipcPort: ipcPort ??
        (throw ArgumentError('--ipc-port=<int> required for --child mode')),
    ipcToken: ipcToken ??
        (throw ArgumentError('--ipc-token=<b64> required for --child mode')),
    pinnedEspDeviceId: pinned,
    proxyPort: proxyPort,
  );
}
