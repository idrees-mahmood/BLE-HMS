import 'dart:async';

/// Serializes async operations per key: at most one task runs at a time
/// for a given key, in FIFO order. Tasks under different keys run
/// concurrently.
///
/// Why this exists (2026-06-02): during a large reconciliation the sync
/// layer fires many concurrent `writeCharacteristicWithResponse` calls at
/// a single connected device. The Android GATT stack cannot service
/// overlapping writes on one connection — it fails a write
/// (`WriteCharacteristicFailure`) and tears the link down with status 22
/// (`GATT_CONN_TERMINATE_LOCAL_HOST`), which aborts the sync mid-flight and
/// restarts it on reconnect (the "1 of 11 records" backfill stall). Routing
/// every device write through `run(deviceId, …)` keeps ≤1 write in flight
/// per device, so heavy reconciliation merely takes longer instead of
/// collapsing the connection.
class SerialTaskQueue {
  /// Per-key tail of the run chain. Each entry is a future that completes
  /// (never with an error — failures are absorbed) when the last enqueued
  /// task for that key has finished, so the next task can chain off it.
  final Map<String, Future<void>> _tails = <String, Future<void>>{};

  /// Enqueue [task] under [key]. It starts only after every previously
  /// enqueued task for the same key has completed. The returned future
  /// mirrors [task]'s own result or error — a failing task is surfaced to
  /// its caller but does not stall or break the queue for later tasks.
  Future<T> run<T>(String key, Future<T> Function() task) {
    final prior = _tails[key] ?? Future<void>.value();
    final completer = Completer<T>();

    // Chain after `prior`. The chain link itself never throws (the task's
    // outcome is funnelled to `completer`), so one failed task cannot break
    // the serialization for subsequent tasks on this key.
    final next = prior.then((_) async {
      try {
        completer.complete(await task());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });

    _tails[key] = next;
    // Drop the key once this is the last task to finish, so the map does
    // not grow unbounded across many short-lived peers.
    next.whenComplete(() {
      if (identical(_tails[key], next)) _tails.remove(key);
    });

    return completer.future;
  }
}
