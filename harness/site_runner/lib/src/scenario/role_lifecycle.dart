// Schedules per-role `RolePeer` spawns at each assignment's
// `joinAtMs` offset (relative to the run's anchor wall-clock established
// at `WsBegin`). On successful spawn, reads `peer.runtime` and notifies
// via `onRoleReady`, then emits `WsRoleJoined`. On spawn failure, emits
// `WsRoleLeft { reason: 'ble_failure' }` followed by `WsAbort` so the
// director tears the run down.
//
// `spawnPeer` is injectable so tests can drive the lifecycle without the
// real BLE stack. Production wires it to `LocalRolePeer` (see runner.dart).
//
// `nowMs` and `clockOffsetMs` are also injectable: tests use
// `FakeAsync.elapsed.inMilliseconds` for the former so virtual time and
// the lifecycle's notion of "now" stay in sync. Production reads
// `DateTime.now().millisecondsSinceEpoch` for `nowMs` and the laptop's
// measured `WsClient` skew for `clockOffsetMs`. The director-frame
// `joinedAtMs` stamp is `nowMs + clockOffsetMs`.
//
// Both `abortAll` and `endAll` cancel pending Timers and stop any
// already-spawned peers; `abortAll` is the failure path (also emits
// `WsAbort` indirectly via the spawn-error branch), `endAll` is the
// graceful path used by the runner on healthy run completion. Both are
// idempotent — calling twice is a no-op.

import 'dart:async';
import 'dart:io' show stderr;

import 'package:harness_shared/shared.dart';

import '../dispatch/runtime_facade.dart';
import 'role_peer.dart';

typedef SpawnPeerFn = Future<RolePeer> Function(RoleAssignment role);

class RoleLifecycle {
  final List<RoleAssignment> assignments;
  final SpawnPeerFn spawnPeer;
  final void Function(int roleId, RuntimeFacade runtime) onRoleReady;
  final void Function(WsMessage) outbound;
  final String testId;
  final int anchorWallTimeMs;
  final int Function() nowMs;
  final int Function() clockOffsetMs;

  final Map<int, Timer> _pending = {};
  final Map<int, RolePeer> _peers = {};
  bool _ended = false;

  RoleLifecycle({
    required this.assignments,
    required this.spawnPeer,
    required this.onRoleReady,
    required this.outbound,
    required this.testId,
    required this.anchorWallTimeMs,
    int Function()? nowMs,
    int Function()? clockOffsetMs,
  })  : nowMs = nowMs ?? (() => DateTime.now().millisecondsSinceEpoch),
        clockOffsetMs = clockOffsetMs ?? (() => 0);

  /// For each assignment: if the role's `joinAtMs` has already elapsed
  /// relative to `anchorWallTimeMs`, spawn immediately; otherwise
  /// Timer-schedule the spawn for the remaining delay. Spawns happen
  /// concurrently — `beginAll` returns once all immediate spawns settle
  /// (Timer-deferred ones complete later, asynchronously).
  Future<void> beginAll() async {
    final elapsed = nowMs() - anchorWallTimeMs;
    final immediate = <Future<void>>[];
    for (final a in assignments) {
      final wait = (a.joinAtMs ?? 0) - elapsed;
      if (wait <= 0) {
        immediate.add(_spawn(a));
      } else {
        _pending[a.roleId] = Timer(Duration(milliseconds: wait), () {
          _pending.remove(a.roleId);
          if (_ended) return;
          // Fire-and-forget — emission errors are caught inside `_spawn`.
          unawaited(_spawn(a));
        });
      }
    }
    await Future.wait(immediate);
  }

  Future<void> _spawn(RoleAssignment a) async {
    if (_ended) return;
    final deviceId = a.deviceId ?? 'sim-${a.roleId}';
    stderr.writeln(
        '[RoleLifecycle] spawn START role=${a.roleId} deviceId=$deviceId '
        'joinAt=${a.joinAtMs ?? 0}ms testId=$testId');
    try {
      final peer = await spawnPeer(a);
      if (_ended) {
        // Lifecycle was aborted while spawn was in-flight; clean up the
        // peer we just got rather than leaking it.
        stderr.writeln(
            '[RoleLifecycle] spawn ABANDONED role=${a.roleId}: lifecycle ended '
            'while spawn was in flight');
        await peer.stop();
        return;
      }
      _peers[a.roleId] = peer;
      onRoleReady(a.roleId, peer.runtime);
      stderr.writeln(
          '[RoleLifecycle] spawn OK role=${a.roleId} deviceId=$deviceId '
          '— emitting WsRoleJoined');
      outbound(WsRoleJoined(
        testId: testId,
        roleId: a.roleId,
        deviceId: deviceId,
        joinedAtMs: nowMs() + clockOffsetMs(),
      ));
    } catch (e, st) {
      // If the lifecycle already ended (abort or graceful end) while
      // spawn was in-flight, swallow the failure silently rather than
      // emitting WsRoleLeft+WsAbort on an already-ended run.
      if (_ended) return;
      stderr.writeln(
          '[RoleLifecycle] spawn FAILED role=${a.roleId} deviceId=$deviceId: '
          '$e\n$st');
      outbound(WsRoleLeft(
        testId: testId,
        roleId: a.roleId,
        reason: 'ble_failure',
      ));
      outbound(WsAbort(
        testId: testId,
        reason: 'ble_failure on role ${a.roleId}: $e',
      ));
    }
  }

  /// Failure-path teardown: cancel pending Timers, stop spawned peers.
  /// Idempotent — second call is a no-op.
  Future<void> abortAll() async {
    if (_ended) return;
    _ended = true;
    for (final t in _pending.values) {
      t.cancel();
    }
    _pending.clear();
    final peers = _peers.values.toList(growable: false);
    _peers.clear();
    for (final p in peers) {
      await p.stop();
    }
  }

  /// Graceful-end teardown — same shape as [abortAll] but conceptually
  /// "the run finished normally". Does not emit `WsAbort`. Idempotent.
  Future<void> endAll() async {
    if (_ended) return;
    _ended = true;
    for (final t in _pending.values) {
      t.cancel();
    }
    _pending.clear();
    final peers = _peers.values.toList(growable: false);
    _peers.clear();
    for (final p in peers) {
      await p.stop();
    }
  }
}
