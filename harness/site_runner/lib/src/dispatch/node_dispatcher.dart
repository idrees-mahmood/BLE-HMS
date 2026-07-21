/// Per-laptop router that consumes a `WsClient.inbound` stream of
/// `WsMessage`s, dispatches `WsActionRequest` / `WsQueryRequest` onto
/// the matching `RuntimeFacade` via the `ActionRegistry` /
/// `QueryRegistry`, and ships the resulting responses out via the
/// `outbound` callback.
///
/// Concurrency contract:
///   * Same `targetDeviceId` → requests execute serially in FIFO. A
///     VirtualPhone backs each runtime with a Drift database that does
///     not tolerate overlapping writes from independent zones.
///   * Different `targetDeviceId` → requests run concurrently. Two
///     phones at the same site can act in parallel.
///   * Queries and actions share the same per-device queue — a query
///     issued after an in-flight action waits for the action to settle.
///     This preserves causality (the query sees post-action state).
///
/// Late-join lifecycle: `registerRuntime` and
/// `unregisterRuntime` allow the `RoleLifecycle` to add or drop
/// runtimes as nodes reach Tethered / leave during a run. Requests
/// against an unregistered device resolve to an `ok=false` response
/// with `code: 'device_not_found'`.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:io' show stderr;

import 'package:harness_shared/shared.dart';

import 'action_registry.dart';
import 'query_registry.dart';
import 'runtime_facade.dart';

class NodeDispatcher {
  final ActionRegistry actionRegistry;
  final QueryRegistry queryRegistry;
  final Stream<WsMessage> inbound;
  final void Function(WsMessage) outbound;

  /// Mutable so `registerRuntime` / `unregisterRuntime` can update
  /// membership without rebuilding the dispatcher. Caller-supplied
  /// maps that need to stay read-only should pass `{...map}` rather
  /// than a const literal.
  final Map<String, RuntimeFacade> _runtimes;

  StreamSubscription<WsMessage>? _sub;
  bool _started = false;

  /// Per-device FIFO. Tasks are zero-arg `Future`-returning thunks
  /// that perform the dispatch + outbound send when invoked.
  final Map<String, Queue<Future<void> Function()>> _queues = {};
  final Set<String> _busy = <String>{};

  NodeDispatcher({
    required this.actionRegistry,
    required this.queryRegistry,
    required this.inbound,
    required this.outbound,
    required Map<String, RuntimeFacade> runtimes,
  }) : _runtimes = Map<String, RuntimeFacade>.of(runtimes);

  /// Insert (or replace) the runtime bound to [deviceId]. Idempotent —
  /// re-registering the same id swaps the runtime without disturbing
  /// any in-flight or queued task. New requests after this call route
  /// to the new runtime.
  void registerRuntime(String deviceId, RuntimeFacade runtime) {
    _runtimes[deviceId] = runtime;
  }

  /// Drop the runtime bound to [deviceId]. Any tasks already enqueued
  /// against it will resolve with `device_not_found` when the queue
  /// reaches them. No-op if the id isn't registered.
  void unregisterRuntime(String deviceId) {
    _runtimes.remove(deviceId);
  }

  /// True iff a runtime is currently registered under [deviceId].
  /// Mainly for tests / diagnostics — the dispatcher itself uses
  /// `_runtimes[id]` directly.
  bool hasRuntime(String deviceId) => _runtimes.containsKey(deviceId);

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _sub = inbound.listen(_onMessage);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
    _started = false;
  }

  void _onMessage(WsMessage m) {
    switch (m) {
      case WsActionRequest req:
        _enqueue(req.targetDeviceId, () => _runAction(req));
      case WsQueryRequest req:
        _enqueue(req.targetDeviceId, () => _runQuery(req));
      default:
        // Other envelope kinds are handled elsewhere in the site
        // runner (lifecycle, events, begin/abort). Drop here.
        break;
    }
  }

  void _enqueue(String deviceId, Future<void> Function() task) {
    final q = _queues.putIfAbsent(deviceId, () => Queue());
    q.add(task);
    _drain(deviceId);
  }

  void _drain(String deviceId) {
    if (_busy.contains(deviceId)) return;
    final q = _queues[deviceId];
    if (q == null || q.isEmpty) return;
    _busy.add(deviceId);
    final next = q.removeFirst();
    unawaited(
      next().whenComplete(() {
        _busy.remove(deviceId);
        _drain(deviceId);
      }),
    );
  }

  Future<void> _runAction(WsActionRequest req) async {
    final rt = _runtimes[req.targetDeviceId];
    if (rt == null) {
      stderr.writeln(
          '[NodeDispatcher] action ${req.kind} corr=${req.correlationId} → '
          'device_not_found target=${req.targetDeviceId} '
          '(known runtimes=${_runtimes.keys.toList()})');
      outbound(
        WsActionResponse(
          correlationId: req.correlationId,
          ok: false,
          error: WsErrorBody(
            code: 'device_not_found',
            message: 'no runtime registered for ${req.targetDeviceId}',
          ),
        ),
      );
      return;
    }
    stderr.writeln(
        '[NodeDispatcher] action ${req.kind} corr=${req.correlationId} → '
        'dispatch on ${req.targetDeviceId} (role=${rt.roleId})');
    final res = await actionRegistry.dispatch(req, rt);
    stderr.writeln(
        '[NodeDispatcher] action ${req.kind} corr=${req.correlationId} ← '
        'ok=${res.ok}${res.error != null ? " error=${res.error!.code}: ${res.error!.message}" : ""}');
    outbound(res);
  }

  Future<void> _runQuery(WsQueryRequest req) async {
    final rt = _runtimes[req.targetDeviceId];
    if (rt == null) {
      stderr.writeln(
          '[NodeDispatcher] query ${req.kind} corr=${req.correlationId} → '
          'device_not_found target=${req.targetDeviceId} '
          '(known runtimes=${_runtimes.keys.toList()})');
      outbound(
        WsQueryResponse(
          correlationId: req.correlationId,
          ok: false,
          error: WsErrorBody(
            code: 'device_not_found',
            message: 'no runtime registered for ${req.targetDeviceId}',
          ),
        ),
      );
      return;
    }
    stderr.writeln(
        '[NodeDispatcher] query ${req.kind} corr=${req.correlationId} → '
        'dispatch on ${req.targetDeviceId} (role=${rt.roleId})');
    final res = await queryRegistry.dispatch(req, rt);
    stderr.writeln(
        '[NodeDispatcher] query ${req.kind} corr=${req.correlationId} ← '
        'ok=${res.ok}${res.error != null ? " error=${res.error!.code}: ${res.error!.message}" : ""}');
    outbound(res);
  }
}
