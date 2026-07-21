import 'package:harness_director/src/dashboard/history_entry.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('HistoryEntry', () {
    test('toJson with completed run', () {
      const e = HistoryEntry(
        testId: 'demo-2026-05-22T143000Z-abcd',
        scenarioId: 'demo',
        topology: RunTopology.sim,
        startedAtMs: 1000,
        endedAtMs: 2000,
        aborted: false,
        assertionsPassed: 4,
        assertionsFailed: 0,
      );
      expect(e.toJson(), {
        'test_id': 'demo-2026-05-22T143000Z-abcd',
        'scenario_id': 'demo',
        'topology': 'sim',
        'started_at_ms': 1000,
        'ended_at_ms': 2000,
        'aborted': false,
        'assertions': {'passed': 4, 'failed': 0, 'total': 4},
      });
    });

    test('toJson with aborted run includes abort_reason', () {
      const e = HistoryEntry(
        testId: 't',
        scenarioId: 'x',
        topology: RunTopology.hardware,
        startedAtMs: 1000,
        endedAtMs: 2000,
        aborted: true,
        abortReason: 'preflight failed',
        assertionsPassed: 0,
        assertionsFailed: 0,
      );
      final json = e.toJson();
      expect(json['aborted'], true);
      expect(json['abort_reason'], 'preflight failed');
    });

    test('toJson with in-progress run (endedAtMs null)', () {
      const e = HistoryEntry(
        testId: 't',
        scenarioId: 'x',
        topology: RunTopology.sim,
        startedAtMs: 1000,
        aborted: false,
        assertionsPassed: 0,
        assertionsFailed: 0,
      );
      final json = e.toJson();
      expect(json.containsKey('ended_at_ms'), isFalse);
    });

    test('equality + hashCode', () {
      const a = HistoryEntry(
        testId: 't', scenarioId: 'x', topology: RunTopology.sim,
        startedAtMs: 1, aborted: false,
        assertionsPassed: 0, assertionsFailed: 0,
      );
      const b = HistoryEntry(
        testId: 't', scenarioId: 'x', topology: RunTopology.sim,
        startedAtMs: 1, aborted: false,
        assertionsPassed: 0, assertionsFailed: 0,
      );
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });
  });
}
