// Immutable summary of a scenario run from a single laptop's
// perspective. Lives in `harness_shared` (rather than the
// site_runner) because both halves of the orchestrator need the same
// shape:
//
//   - Laptop side: `RunStateBroadcaster` (in site_runner) consumes
//     inbound WsMessage frames and emits a Stream<RunStateSnapshot>;
//     F6 local screen renders this directly.
//   - Director side: aggregates per-laptop snapshots over the
//     dashboard WebSocket; F5 dashboard SPA renders the same JSON
//     shape consumed identically.
//
// Two-place definition would invite drift under timing edge cases.
// Hoisting to shared makes visualisation parity structural, not
// coincidental.

import 'wire/ws_messages.dart';

/// Immutable summary of a scenario run from a single laptop's
/// perspective.
///
/// Lifecycle:
///   1. No run active                → all run-scoped fields null,
///                                     `isActive == false`.
///   2. WsBegin received             → `testId`, `topology`,
///                                     `startedAt` set; `scenarioStep`
///                                     defaults to 'setup'.
///   3. WsStep received              → `scenarioStep` updates.
///   4. WsEnd received (graceful)    → `endedAt` set; `aborted=false`.
///   5. WsAbort + WsEnd(aborted)     → `endedAt` set; `aborted=true`,
///                                     `abortReason` populated.
///
/// `clockOffsetMs` is sourced from the WsClient and represents the
/// laptop→director wall-clock skew estimate. `null` until the
/// `WsRegisterAck` lands (or stays `null` on pre-skew directors).
class RunStateSnapshot {
  /// The `test_id` of the currently-active run, or `null` if no run.
  final String? testId;

  /// The topology declared in `WsBegin`. `null` if no run is active.
  final RunTopology? topology;

  /// The current scenario step label (from `WsBegin`'s implicit
  /// `setup` step or the most recent `WsStep`). `null` if no run.
  final String? scenarioStep;

  /// Wall-clock when the run started on this laptop. `null` if no run.
  final DateTime? startedAt;

  /// Wall-clock when the run ended (graceful or aborted). `null`
  /// while the run is still active.
  final DateTime? endedAt;

  /// True iff the run ended via `WsAbort` rather than gracefully.
  final bool aborted;

  /// Free-form reason supplied by the operator on abort. Not
  /// presentation-grade — render with reasonable line breaks.
  final String? abortReason;

  /// Laptop→director wall-clock skew estimate (ms). See
  /// `WsClient.clockOffsetMs`. `null` if not yet known.
  final int? clockOffsetMs;

  const RunStateSnapshot({
    this.testId,
    this.topology,
    this.scenarioStep,
    this.startedAt,
    this.endedAt,
    this.aborted = false,
    this.abortReason,
    this.clockOffsetMs,
  });

  /// Initial state: no run active.
  factory RunStateSnapshot.idle({int? clockOffsetMs}) =>
      RunStateSnapshot(clockOffsetMs: clockOffsetMs);

  /// True when a run has started and not yet ended.
  bool get isActive => testId != null && endedAt == null;

  RunStateSnapshot copyWith({
    String? testId,
    RunTopology? topology,
    String? scenarioStep,
    DateTime? startedAt,
    DateTime? endedAt,
    bool? aborted,
    String? abortReason,
    int? clockOffsetMs,
    bool clearRun = false,
  }) {
    if (clearRun) {
      return RunStateSnapshot(
        clockOffsetMs: clockOffsetMs ?? this.clockOffsetMs,
      );
    }
    return RunStateSnapshot(
      testId: testId ?? this.testId,
      topology: topology ?? this.topology,
      scenarioStep: scenarioStep ?? this.scenarioStep,
      startedAt: startedAt ?? this.startedAt,
      endedAt: endedAt ?? this.endedAt,
      aborted: aborted ?? this.aborted,
      abortReason: abortReason ?? this.abortReason,
      clockOffsetMs: clockOffsetMs ?? this.clockOffsetMs,
    );
  }

  /// JSON serialisation. The director consumes this verbatim when
  /// fanning state to `/dashboard/ws`; the dashboard's JS client
  /// renders it identically to the local F6 screen. It is wrapped on the
  /// wire as `{kind: 'run_state', snapshot: <this JSON>}`.
  Map<String, Object?> toJson() => {
        if (testId != null) 'test_id': testId,
        if (topology != null) 'topology': topology!.name,
        if (scenarioStep != null) 'scenario_step': scenarioStep,
        if (startedAt != null)
          'started_at_ms': startedAt!.millisecondsSinceEpoch,
        if (endedAt != null) 'ended_at_ms': endedAt!.millisecondsSinceEpoch,
        if (aborted) 'aborted': true,
        if (abortReason != null) 'abort_reason': abortReason,
        if (clockOffsetMs != null) 'clock_offset_ms': clockOffsetMs,
      };

  /// Reverse of [toJson]. Used by the director when receiving
  /// per-laptop snapshots and by the dashboard JS (via a generated
  /// TypeScript mirror). An empty map round-trips to
  /// `RunStateSnapshot.idle()` — the dashboard treats `{}` as "no
  /// run active".
  factory RunStateSnapshot.fromJson(Map<String, Object?> j) => RunStateSnapshot(
        testId: j['test_id'] as String?,
        topology: j['topology'] == null
            ? null
            : RunTopology.fromWire(j['topology']! as String),
        scenarioStep: j['scenario_step'] as String?,
        startedAt: j['started_at_ms'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(j['started_at_ms']! as int),
        endedAt: j['ended_at_ms'] == null
            ? null
            : DateTime.fromMillisecondsSinceEpoch(j['ended_at_ms']! as int),
        aborted: (j['aborted'] as bool?) ?? false,
        abortReason: j['abort_reason'] as String?,
        clockOffsetMs: j['clock_offset_ms'] as int?,
      );
}
