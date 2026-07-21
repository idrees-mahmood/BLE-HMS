import 'package:harness_shared/shared.dart' show RunTopology;

/// Per-run metadata persisted as a single row in
/// `events_<test_id>.db`'s `run_metadata` table. Records what was
/// launched, when, with what topology, and whether it ended
/// gracefully or via abort. Read by Phase 5's BundleAssembler and
/// by RunsIndex to populate the dashboard's history view.
class RunMetadata {
  /// Matches the SqliteStore's testId (one row per file).
  final String testId;

  /// The scenarioId the operator clicked Run on.
  final String scenarioId;

  /// The topology declared in the launch request.
  final RunTopology topology;

  /// Wall-clock ms when the director issued WsBegin.
  final int startedAtMs;

  /// Wall-clock ms when the run ended (graceful or aborted). `null`
  /// while the run is still in flight.
  final int? endedAtMs;

  /// True iff the run ended via abort (operator-initiated or
  /// preflight failure). `false` for graceful end. Meaningless
  /// while `endedAtMs == null`.
  final bool aborted;

  /// Free-form reason supplied by the operator on abort, or by the
  /// director on preflight failure. Null on graceful end.
  final String? abortReason;

  const RunMetadata({
    required this.testId,
    required this.scenarioId,
    required this.topology,
    required this.startedAtMs,
    this.endedAtMs,
    this.aborted = false,
    this.abortReason,
  });

  /// True iff the run is still in flight (endedAtMs is null).
  bool get isActive => endedAtMs == null;

  Map<String, Object?> toJson() => {
        'test_id': testId,
        'scenario_id': scenarioId,
        'topology': topology.name,
        'started_at_ms': startedAtMs,
        if (endedAtMs != null) 'ended_at_ms': endedAtMs,
        'aborted': aborted,
        if (abortReason != null) 'abort_reason': abortReason,
      };

  factory RunMetadata.fromJson(Map<String, Object?> json) {
    return RunMetadata(
      testId: json['test_id']! as String,
      scenarioId: json['scenario_id']! as String,
      topology: RunTopology.fromWire(json['topology']! as String),
      startedAtMs: json['started_at_ms']! as int,
      endedAtMs: json['ended_at_ms'] as int?,
      aborted: (json['aborted'] as bool?) ?? false,
      abortReason: json['abort_reason'] as String?,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is RunMetadata &&
      other.testId == testId &&
      other.scenarioId == scenarioId &&
      other.topology == topology &&
      other.startedAtMs == startedAtMs &&
      other.endedAtMs == endedAtMs &&
      other.aborted == aborted &&
      other.abortReason == abortReason;

  @override
  int get hashCode => Object.hash(
        testId, scenarioId, topology, startedAtMs, endedAtMs, aborted, abortReason,
      );

  @override
  String toString() =>
      'RunMetadata(test_id: $testId, scenario_id: $scenarioId, '
      'topology: ${topology.name}, started_at_ms: $startedAtMs, '
      'ended_at_ms: $endedAtMs, aborted: $aborted, abort_reason: $abortReason)';
}
