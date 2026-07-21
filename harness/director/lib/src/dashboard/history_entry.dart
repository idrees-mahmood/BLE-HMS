import 'package:harness_shared/shared.dart' show RunTopology;

/// One row in the dashboard's History list. Pushed to the browser
/// in `history_update` envelopes.
///
/// Sourced by `RunsIndex.scan()` walking `events_*.db` files in the
/// director's `dbDir`. Assertion counts come from counting
/// event_type='assertion' rows whose payload's `pass` field is true
/// or false. In-progress runs have `endedAtMs == null`.
class HistoryEntry {
  final String testId;
  final String scenarioId;
  final RunTopology topology;
  final int startedAtMs;
  final int? endedAtMs;
  final bool aborted;
  final String? abortReason;
  final int assertionsPassed;
  final int assertionsFailed;

  const HistoryEntry({
    required this.testId,
    required this.scenarioId,
    required this.topology,
    required this.startedAtMs,
    this.endedAtMs,
    required this.aborted,
    this.abortReason,
    required this.assertionsPassed,
    required this.assertionsFailed,
  });

  int get assertionsTotal => assertionsPassed + assertionsFailed;

  Map<String, Object?> toJson() => {
        'test_id': testId,
        'scenario_id': scenarioId,
        'topology': topology.name,
        'started_at_ms': startedAtMs,
        if (endedAtMs != null) 'ended_at_ms': endedAtMs,
        'aborted': aborted,
        if (abortReason != null) 'abort_reason': abortReason,
        'assertions': {
          'passed': assertionsPassed,
          'failed': assertionsFailed,
          'total': assertionsTotal,
        },
      };

  @override
  bool operator ==(Object other) =>
      other is HistoryEntry &&
      other.testId == testId &&
      other.scenarioId == scenarioId &&
      other.topology == topology &&
      other.startedAtMs == startedAtMs &&
      other.endedAtMs == endedAtMs &&
      other.aborted == aborted &&
      other.abortReason == abortReason &&
      other.assertionsPassed == assertionsPassed &&
      other.assertionsFailed == assertionsFailed;

  @override
  int get hashCode => Object.hash(
        testId,
        scenarioId,
        topology,
        startedAtMs,
        endedAtMs,
        aborted,
        abortReason,
        assertionsPassed,
        assertionsFailed,
      );
}
