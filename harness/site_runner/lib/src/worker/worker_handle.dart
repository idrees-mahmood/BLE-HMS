// harness/site_runner/lib/src/worker/worker_handle.dart
//
// Supervisor-side wrapper around one child worker. Owns the Process,
// demuxes stdout into typed streams (tether events, event batches,
// action/query responses), and exposes a request/response API for
// the supervisor's NodeDispatcher to call.
//
// Constructed in two ways:
//   - `fromStreams(...)` for tests (inject fake stdout/stdin/exitCode)
//   - via WorkerSpawner in production (Process.start + real pipes)

library;

import 'dart:async';
import 'dart:convert';
import 'dart:io' show stderr;

import '../ipc/ipc_codec.dart';
import '../ipc/ipc_messages.dart';

class WorkerHandle {
  final String deviceId;
  final Duration ipcTimeout;

  final Completer<void> _readyCompleter = Completer<void>();
  final StreamController<TetherStatusEvent> _tetherCtrl =
      StreamController<TetherStatusEvent>.broadcast();
  final StreamController<EventBatchMsg> _eventCtrl =
      StreamController<EventBatchMsg>.broadcast();
  final Map<String, Completer<ActionResp>> _pendingActions = {};
  final Map<String, Completer<QueryResp>> _pendingQueries = {};
  final Map<String, Timer> _actionTimers = {};
  final Map<String, Timer> _queryTimers = {};

  late final StreamSubscription<IpcMessage> _stdoutSub;
  late final StreamSubscription<String> _stderrSub;
  final StreamSink<List<int>> _stdinSink;
  final Future<int> _exitCode;
  final bool Function() _kill;
  // Optional flush callback invoked after every write to _stdinSink.
  // Production passes proc.stdin.flush; tests omit it (StreamController
  // sinks have synchronous delivery and don't need a flush).
  final Future<void> Function()? _flush;
  bool _shuttingDown = false;

  /// Completes when the child sends [ReadyResp].
  Future<void> get ready => _readyCompleter.future;

  /// Stream of tether-state transitions from the child.
  Stream<TetherStatusEvent> get tetherEvents => _tetherCtrl.stream;

  /// Stream of pre-serialised event batches from the child's
  /// SyncEngine instrumentation.
  Stream<EventBatchMsg> get eventBatches => _eventCtrl.stream;

  /// Resolves with the child's process exit code (0 = clean,
  /// non-zero = crash or SIGTERM).
  Future<int> get exitCode => _exitCode;

  WorkerHandle.fromStreams({
    required this.deviceId,
    required Stream<String> stdoutLines,
    required Stream<String> stderrLines,
    required StreamSink<List<int>> stdinSink,
    required Future<int> exitCode,
    required bool Function() kill,
    Duration? ipcTimeout,
    Future<void> Function()? flushStdin,
  })  : ipcTimeout = ipcTimeout ?? const Duration(seconds: 30),
        _stdinSink = stdinSink,
        _exitCode = exitCode,
        _kill = kill,
        _flush = flushStdin {
    _stdoutSub = decodeIpcStream(stdoutLines).listen(_onMessage);
    _stderrSub = stderrLines.listen((line) {
      stderr.writeln('[worker $deviceId] $line');
    });
    // On exit, fail any in-flight requests so callers don't hang,
    // and tear down stream resources so a crashed-child path doesn't
    // leak _stdoutSub / _stderrSub / _tetherCtrl / _eventCtrl until
    // the supervisor itself exits. _teardown is idempotent via the
    // controller `isClosed` checks.
    _exitCode.then((code) {
      stderr.writeln('[worker $deviceId] exited code=$code');
      _failPending(StateError('worker $deviceId exited code=$code'));
      if (!_shuttingDown) {
        // ignore: discarded_futures
        _teardown();
      }
    });
  }

  void _onMessage(IpcMessage msg) {
    switch (msg) {
      case ReadyResp():
        if (!_readyCompleter.isCompleted) _readyCompleter.complete();
      case TetherStatusEvent():
        _tetherCtrl.add(msg);
      case EventBatchMsg():
        _eventCtrl.add(msg);
      case ActionResp():
        _actionTimers.remove(msg.correlationId)?.cancel();
        final c = _pendingActions.remove(msg.correlationId);
        if (c != null && !c.isCompleted) c.complete(msg);
      case QueryResp():
        _queryTimers.remove(msg.correlationId)?.cancel();
        final c = _pendingQueries.remove(msg.correlationId);
        if (c != null && !c.isCompleted) c.complete(msg);
      case LogLine():
        stderr.writeln('[worker $deviceId ${msg.level}] ${msg.message}');
      // Worker-only IpcMessages we never expect on this side; drop.
      case HelloCmd():
      case BeginTetherCmd():
      case ActionCmd():
      case QueryCmd():
      case ShutdownCmd():
        break;
    }
  }

  /// Send an ActionCmd, await the matching ActionResp.
  /// Throws [TimeoutException] after [timeout] (or [ipcTimeout] if omitted).
  Future<ActionResp> sendAction({
    required String correlationId,
    required String kind,
    required Map<String, Object?> params,
    Duration? timeout,
  }) {
    if (_pendingActions.containsKey(correlationId)) {
      return Future.error(StateError(
          'duplicate correlationId=$correlationId already in flight'));
    }
    final effectiveTimeout = timeout ?? ipcTimeout;
    final c = Completer<ActionResp>();
    _pendingActions[correlationId] = c;
    _actionTimers[correlationId] = Timer(effectiveTimeout, () {
      _actionTimers.remove(correlationId);
      final pending = _pendingActions.remove(correlationId);
      if (pending != null && !pending.isCompleted) {
        pending.completeError(TimeoutException(
            'action $kind corr=$correlationId timed out after '
            '${effectiveTimeout.inSeconds}s'));
      }
    });
    _send(ActionCmd(correlationId: correlationId, kind: kind, params: params));
    return c.future;
  }

  /// Send a QueryCmd, await the matching QueryResp.
  /// Throws [TimeoutException] after [timeout] (or [ipcTimeout] if omitted).
  Future<QueryResp> sendQuery({
    required String correlationId,
    required String kind,
    required Map<String, Object?> params,
    Duration? timeout,
  }) {
    if (_pendingQueries.containsKey(correlationId)) {
      return Future.error(StateError(
          'duplicate correlationId=$correlationId already in flight'));
    }
    final effectiveTimeout = timeout ?? ipcTimeout;
    final c = Completer<QueryResp>();
    _pendingQueries[correlationId] = c;
    _queryTimers[correlationId] = Timer(effectiveTimeout, () {
      _queryTimers.remove(correlationId);
      final pending = _pendingQueries.remove(correlationId);
      if (pending != null && !pending.isCompleted) {
        pending.completeError(TimeoutException(
            'query $kind corr=$correlationId timed out after '
            '${effectiveTimeout.inSeconds}s'));
      }
    });
    _send(QueryCmd(correlationId: correlationId, kind: kind, params: params));
    return c.future;
  }

  /// Send a Hello so the worker can validate (or just log) the
  /// supervisor's view of identity.
  void sendHello({
    required String deviceName,
    required String site,
    String? pinnedEspDeviceId,
  }) {
    _send(HelloCmd(
      deviceId: deviceId,
      deviceName: deviceName,
      site: site,
      pinnedEspDeviceId: pinnedEspDeviceId,
    ));
  }

  /// Send ShutdownCmd, await clean exit. If the child doesn't exit
  /// within [grace], send SIGTERM (process.kill) and await the
  /// forced exit.
  Future<void> shutdown({Duration grace = const Duration(seconds: 5)}) async {
    if (_shuttingDown) return;
    _shuttingDown = true;
    _send(const ShutdownCmd());
    try {
      await _exitCode.timeout(grace);
    } on TimeoutException {
      stderr.writeln('[worker $deviceId] grace expired — sending SIGTERM');
      _kill();
      await _exitCode;
    }
    await _teardown();
  }

  /// Public alias for [_teardown]. Called by [WorkerSpawner] when the
  /// ready-timeout fires so that subscriptions and stream controllers are
  /// closed before the handle is discarded.
  Future<void> dispose() => _teardown();

  void _send(IpcMessage msg) {
    _stdinSink.add(utf8.encode(encodeIpcMessage(msg)));
    // Fire-and-forget flush: forces the encoded line to the child's stdin
    // pipe immediately. Without this, macOS pipes between parent and child
    // Dart processes can buffer bytes indefinitely and the worker waits
    // forever. Tests omit the callback (StreamController sinks deliver
    // synchronously and don't need it).
    if (_flush != null) {
      // Fire-and-forget but swallow async errors so EPIPE (child crashed
      // mid-write) doesn't become an uncaught error that crashes the
      // supervisor. The next _send/sendAction will fail through the
      // exitCode → _failPending path anyway.
      _flush!().catchError((Object _) {/* EPIPE etc. */});
    }
  }

  void _failPending(Object error) {
    for (final c in _pendingActions.values) {
      if (!c.isCompleted) c.completeError(error);
    }
    _pendingActions.clear();
    for (final t in _actionTimers.values) {
      t.cancel();
    }
    _actionTimers.clear();
    for (final c in _pendingQueries.values) {
      if (!c.isCompleted) c.completeError(error);
    }
    _pendingQueries.clear();
    for (final t in _queryTimers.values) {
      t.cancel();
    }
    _queryTimers.clear();
  }

  Future<void> _teardown() async {
    // Cancel subscriptions without awaiting — async* generators may not
    // complete their cancel future until the source stream closes.
    _stdoutSub.cancel(); // ignore: unawaited_futures
    _stderrSub.cancel(); // ignore: unawaited_futures
    if (!_tetherCtrl.isClosed) await _tetherCtrl.close();
    if (!_eventCtrl.isClosed) await _eventCtrl.close();
    _failPending(StateError('worker $deviceId disposed'));
  }
}
