import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import 'package:harness_shared/shared.dart';

import 'auth.dart';
import 'orchestration/run_registry.dart';
import 'sqlite_store.dart';

/// Per-connection state machine for one site laptop.
///
/// Lifecycle:
///   1. First message must be [WsRegister] with a valid token —
///      otherwise the connection is dropped (handler returns).
///      The handler additionally records the registration in
///      [registry] (when supplied) and announces itself via
///      [onRegistered] so the server can route outbound coordinator
///      commands back through this handler's [send].
///   2. Subsequent messages are routed:
///        * [WsEventBatch]     → SqliteStore keyed by each event's test_id.
///        * [WsReady]          → [registry.markReady] (orchestration ack).
///        * [WsPrepareResult]  → [onPrepareResult] callback if wired.
///        * [WsStep]/[WsEnd] inbound from a laptop are accepted but
///          not yet acted on by the director (Phase 6 will wire these
///          into per-test step transitions in the SQL store).
///   3. On stream close, the handler unregisters from [registry]
///      (when supplied) and announces departure via [onUnregistered];
///      per-test stores are closed automatically.
///
/// This class is transport-agnostic: it accepts a Stream<String> of
/// JSON-encoded WsMessages and a `send` callback. The real WebSocket
/// glue lives in `server.dart`.
class ConnectionHandler {
  final TokenChecker _token;
  final String _dbDir;
  final int Function() _ingestWallMs;
  final Map<String, SqliteStore> _stores = {};
  bool _registered = false;
  String? _site;

  /// Optional shared registry. When supplied, Register and Ready
  /// frames update it so the [RunCoordinator] can address the right
  /// laptops. When null (e.g. Phase 1 unit tests) the handler still
  /// works as a passive event sink.
  final RunRegistry? _registry;

  /// Optional callback fired once the laptop has successfully
  /// registered. The server uses this to add the handler's [send]
  /// adapter to its per-site channel map; the coordinator then
  /// reaches this connection by site.
  final void Function(String site, ConnectionHandler handler)? _onRegistered;

  /// Optional callback fired when the connection terminates so the
  /// server can drop the per-site channel entry.
  final void Function(String site, ConnectionHandler handler)? _onUnregistered;

  /// Optional callback fired when a [WsPrepareResult] frame arrives
  /// from the laptop. The [RunCoordinator] wires this to
  /// [RunCoordinator.handlePrepareResult] so it can route the result
  /// to its pending launch completers. When null (e.g. unit tests that
  /// don't exercise the launch flow), inbound WsPrepareResult frames
  /// are silently dropped.
  final void Function(WsPrepareResult result, String site)? _onPrepareResult;

  /// Optional callback fired when a [WsActionResponse] frame arrives
  /// from the laptop. The server wires this to
  /// [RunCoordinator.onActionResponse]; tests can leave it null.
  final void Function(WsActionResponse res)? _onActionResponse;

  /// Optional callback fired when a [WsQueryResponse] frame arrives.
  /// The server wires this to [RunCoordinator.onQueryResponse], which
  /// fans out to the per-test QueryDispatcher Completers that the
  /// dashboard's DB Inspector waits on.
  final void Function(WsQueryResponse res)? _onQueryResponse;

  /// Optional callback fired when a [WsRoleJoined] frame arrives. The
  /// server wires this to [RunCoordinator.onRoleJoined].
  final void Function(WsRoleJoined msg)? _onRoleJoined;

  /// Optional callback fired when a [WsRoleLeft] frame arrives. The
  /// server wires this to [RunCoordinator] to trigger an abort path.
  final void Function(WsRoleLeft msg)? _onRoleLeft;

  /// Optional callback fired AFTER a batch containing at least one
  /// `digest_announced` event has been persisted. Carries the unique
  /// testIds the batch touched. The server wires this to
  /// [RunCoordinator.onDigestPersisted] so the coordinator can run a
  /// live convergence check and end the test early instead of waiting
  /// for the auto-end timer.
  final void Function(String testId)? _onDigestPersisted;

  /// Outbound send adapter. Wired by [run] and exposed via [send].
  /// Null when the handler is idle (between constructor and [run]).
  void Function(String)? _outbound;

  ConnectionHandler({
    required TokenChecker token,
    required String dbDir,
    int Function()? ingestWallMs,
    RunRegistry? registry,
    void Function(String site, ConnectionHandler handler)? onRegistered,
    void Function(String site, ConnectionHandler handler)? onUnregistered,
    void Function(WsPrepareResult result, String site)? onPrepareResult,
    void Function(WsActionResponse res)? onActionResponse,
    void Function(WsQueryResponse res)? onQueryResponse,
    void Function(WsRoleJoined msg)? onRoleJoined,
    void Function(WsRoleLeft msg)? onRoleLeft,
    void Function(String testId)? onDigestPersisted,
  })  : _token = token,
        _dbDir = dbDir,
        _ingestWallMs = ingestWallMs ?? wallTimeMs,
        _registry = registry,
        _onRegistered = onRegistered,
        _onUnregistered = onUnregistered,
        _onPrepareResult = onPrepareResult,
        _onActionResponse = onActionResponse,
        _onQueryResponse = onQueryResponse,
        _onRoleJoined = onRoleJoined,
        _onRoleLeft = onRoleLeft,
        _onDigestPersisted = onDigestPersisted;

  /// The site this connection registered as, or null if not yet
  /// registered. Used by tests; the server reads it via the
  /// [onRegistered] callback.
  String? get site => _site;

  /// Push an outbound [WsMessage] over this connection's WebSocket.
  /// The [RunCoordinator] funnels Begin/Step/End commands through
  /// this method via the per-site channel map that the server
  /// maintains. No-op (with a [StateError] guard) when the handler
  /// has not yet been driven by [run].
  Future<void> send(WsMessage msg) async {
    final out = _outbound;
    if (out == null) {
      throw StateError('ConnectionHandler.send called before run()');
    }
    out(jsonEncode(msg.toJson()));
  }

  /// Process the incoming stream until it closes, sending replies via
  /// [send]. Resolves when the stream is done.
  Future<void> run({
    required Stream<String> incoming,
    required void Function(String) send,
  }) async {
    _outbound = send;
    try {
      await for (final raw in incoming) {
        final msg = _decode(raw);
        if (msg == null) continue; // malformed → drop silently
        if (!_registered) {
          if (msg is! WsRegister) {
            // Protocol violation — first message must be Register.
            return;
          }
          if (!_token.accept(msg.token)) {
            // Auth failed — close connection.
            return;
          }
          _registered = true;
          _site = msg.site;
          stderr.writeln('[director] WsRegister from site ${msg.site}: '
              'simSlots=${msg.simSlots}, '
              'attachedPhones=${msg.attachedPhones}, '
              'availableEsps=${msg.availableEsps}');
          _registry?.register(msg);
          _onRegistered?.call(msg.site, this);
          final ack = WsRegisterAck(
            clientSendTimeMs: msg.localTimeMs,
            serverRecvTimeMs: DateTime.now().millisecondsSinceEpoch,
          );
          send(jsonEncode(ack.toJson()));
          continue;
        }
        // Post-init re-registration: treated as a capacity update
        // (the laptop's BLE scan picked up an ESP that wasn't visible
        // at first connect, or a sim slot freed/took, etc). Token
        // re-checked because a malicious client could otherwise
        // hijack a registered site's slot. Site label is locked to
        // the original on this connection; any mismatch is silently
        // dropped rather than rewriting registry state under another
        // laptop's name. No WsRegisterAck — clock skew is already
        // pinned.
        if (msg is WsRegister) {
          if (!_token.accept(msg.token)) continue;
          if (msg.site != _site) continue;
          stderr.writeln('[director] WsRegister UPDATE from site ${msg.site}: '
              'simSlots=${msg.simSlots}, '
              'attachedPhones=${msg.attachedPhones}, '
              'availableEsps=${msg.availableEsps}');
          _registry?.register(msg);
          continue;
        }
        if (msg is WsEventBatch) {
          _persist(msg.events);
        } else if (msg is WsReady) {
          // Laptop has finished local PREPARE for this test_id.
          _registry?.markReady(msg.site, msg.testId);
        } else if (msg is WsPrepareResult) {
          // Laptop has finished local preflight for this test_id; route
          // to the coordinator's Completer for that (testId, site) pair.
          // Safe on stale/unknown testIds — handlePrepareResult is
          // defensive against that case.
          final site = _site;
          if (site != null && _onPrepareResult != null) {
            _onPrepareResult!(msg, site);
          }
        } else if (msg is WsActionResponse) {
          // Laptop replied to a director-issued WsActionRequest. The
          // coordinator's ActionScheduler keyed on correlationId
          // resolves the in-flight entry; unknown ids are dropped.
          _onActionResponse?.call(msg);
        } else if (msg is WsQueryResponse) {
          // Laptop replied to a director-issued WsQueryRequest (DB
          // Inspector). Coordinator's QueryDispatcher resolves the
          // matching Completer.
          _onQueryResponse?.call(msg);
        } else if (msg is WsRoleJoined) {
          // Late-joining role finished its tether handshake — release
          // any actions the ActionScheduler deferred for it.
          _onRoleJoined?.call(msg);
        } else if (msg is WsRoleLeft) {
          // Role departure (BLE failure / abort signal). Route to the
          // coordinator's abort path; tests that don't wire it leave
          // this a no-op.
          _onRoleLeft?.call(msg);
        }
        // Inbound Begin/Step/End from a laptop are silently ignored
        // at this phase; the director is the producer of those, not
        // the consumer.
      }
    } finally {
      final s = _site;
      if (s != null) {
        _registry?.unregister(s);
        _onUnregistered?.call(s, this);
      }
      for (final store in _stores.values) {
        store.close();
      }
      _stores.clear();
      _outbound = null;
    }
  }

  WsMessage? _decode(String raw) {
    try {
      final json = jsonDecode(raw) as Map<String, Object?>;
      return WsMessage.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  void _persist(List<Event> events) {
    final ingest = _ingestWallMs();
    // Track which testIds saw a digest_announced event so we can fire
    // the convergence-check hook ONCE per batch per testId, not per
    // event. A batch typically carries 3 digest events (one per table)
    // from a single announceDigest() call — they're already correlated
    // so the coordinator only needs one nudge per batch.
    final touchedByDigest = <String>{};
    for (final e in events) {
      if (e.testId.isEmpty) {
        // Pre-test or untagged emissions (e.g. PeerDiscoveryBridge before
        // Phase 4 testId overlay lands) are dropped here rather than
        // written to an orphan events_.db. Until run events carry the active
        // test_id, these unscoped events are observation-only.
        continue;
      }
      final store = _stores.putIfAbsent(
        e.testId,
        () => SqliteStore.openForTest(e.testId, dbDir: _dbDir),
      );
      store.insert(e, ingestWallMs: ingest);
      if (e.eventType == EventType.digestAnnounced) {
        touchedByDigest.add(e.testId);
      }
    }
    final cb = _onDigestPersisted;
    if (cb != null) {
      for (final testId in touchedByDigest) {
        cb(testId);
      }
    }
  }
}
