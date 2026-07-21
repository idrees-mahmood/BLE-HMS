/// Director-side query channel. Sends a WsQueryRequest to a target
/// site's NodeDispatcher and resolves the matching WsQueryResponse
/// (correlated by correlationId, bounded by a 10s timeout).
///
/// Used by the dashboard's Database Inspector panel — clicking
/// "Refresh Patients" on a role fires a `ListPatients` query, the
/// laptop's `SimRoleRuntime.listPatients()` runs against the real
/// Drift DB, and the JSON `rows` come back to the dashboard.
///
/// Mirrors the action side ([ActionScheduler.onResponse]) but with
/// per-call Completers instead of an onOutcome stream, since the
/// HTTP route awaits a single response per query.
library;

import 'dart:async';
import 'dart:io' show stderr;

import 'package:harness_shared/shared.dart';

typedef QueryOutbound = void Function(WsQueryRequest req);

class QueryDispatcher {
  final QueryOutbound outbound;
  final Duration timeout;
  final String Function() newCorrelationId;

  final Map<String, Completer<WsQueryResponse>> _inFlight = {};
  final Map<String, Timer> _timeouts = {};
  bool _disposed = false;

  static int _seq = 0;
  static String _genId() =>
      'q-${DateTime.now().microsecondsSinceEpoch}-${++_seq}';

  QueryDispatcher({
    required this.outbound,
    this.timeout = const Duration(seconds: 10),
    String Function()? newCorrelationId,
  }) : newCorrelationId = newCorrelationId ?? _genId;

  /// Send a query and await its response. Throws `TimeoutException` if
  /// no response arrives within [timeout].
  Future<WsQueryResponse> sendQuery({
    required String targetDeviceId,
    required String kind,
    Map<String, Object?> params = const {},
  }) {
    if (_disposed) {
      return Future.error(StateError('QueryDispatcher disposed'));
    }
    final id = newCorrelationId();
    final completer = Completer<WsQueryResponse>();
    _inFlight[id] = completer;
    _timeouts[id] = Timer(timeout, () {
      _timeouts.remove(id);
      final c = _inFlight.remove(id);
      if (c != null && !c.isCompleted) {
        c.completeError(TimeoutException(
            'WsQueryRequest($kind → $targetDeviceId) timed out after '
            '${timeout.inSeconds}s'));
      }
    });
    stderr.writeln(
        '[QueryDispatcher] emit $kind corr=$id → $targetDeviceId');
    outbound(WsQueryRequest(
      correlationId: id,
      targetDeviceId: targetDeviceId,
      kind: kind,
      params: params,
    ));
    return completer.future;
  }

  /// Director's connection handler calls this for every inbound
  /// WsQueryResponse. Resolves the matching in-flight Completer.
  /// Unknown correlationIds (response after timeout, stale frame) are
  /// dropped.
  void onResponse(WsQueryResponse res) {
    _timeouts.remove(res.correlationId)?.cancel();
    final c = _inFlight.remove(res.correlationId);
    if (c == null) {
      stderr.writeln(
          '[QueryDispatcher] UNKNOWN response corr=${res.correlationId} '
          '(timed out or stale)');
      return;
    }
    stderr.writeln(
        '[QueryDispatcher] resolve corr=${res.correlationId} '
        'ok=${res.ok}${res.error != null ? " error=${res.error!.code}" : ""}');
    if (!c.isCompleted) c.complete(res);
  }

  Future<void> dispose() async {
    _disposed = true;
    for (final t in _timeouts.values) {
      t.cancel();
    }
    _timeouts.clear();
    for (final c in _inFlight.values) {
      if (!c.isCompleted) {
        c.completeError(StateError('QueryDispatcher disposed mid-flight'));
      }
    }
    _inFlight.clear();
  }
}
