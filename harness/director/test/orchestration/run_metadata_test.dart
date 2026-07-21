import 'package:harness_director/src/orchestration/run_metadata.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('RunMetadata', () {
    test('toJson includes required + non-null optional fields only', () {
      const m = RunMetadata(
        testId: 't1',
        scenarioId: '01-baseline',
        topology: RunTopology.hardware,
        startedAtMs: 1000,
      );
      expect(m.toJson(), {
        'test_id': 't1',
        'scenario_id': '01-baseline',
        'topology': 'hardware',
        'started_at_ms': 1000,
        'aborted': false,
      });
    });

    test('toJson with ended + aborted + reason', () {
      const m = RunMetadata(
        testId: 't1',
        scenarioId: 'x',
        topology: RunTopology.sim,
        startedAtMs: 1000,
        endedAtMs: 2000,
        aborted: true,
        abortReason: 'preflight failed',
      );
      expect(m.toJson(), {
        'test_id': 't1',
        'scenario_id': 'x',
        'topology': 'sim',
        'started_at_ms': 1000,
        'ended_at_ms': 2000,
        'aborted': true,
        'abort_reason': 'preflight failed',
      });
    });

    test('fromJson round-trips', () {
      const original = RunMetadata(
        testId: 't1',
        scenarioId: 'x',
        topology: RunTopology.hardware,
        startedAtMs: 1000,
        endedAtMs: 2000,
        aborted: true,
        abortReason: 'op cancelled',
      );
      final back = RunMetadata.fromJson(original.toJson());
      expect(back, equals(original));
    });

    test('isActive is true when endedAtMs is null', () {
      const m = RunMetadata(
        testId: 't', scenarioId: 'x', topology: RunTopology.sim, startedAtMs: 0,
      );
      expect(m.isActive, isTrue);
    });

    test('isActive is false once endedAtMs is set', () {
      const m = RunMetadata(
        testId: 't', scenarioId: 'x', topology: RunTopology.sim,
        startedAtMs: 0, endedAtMs: 1,
      );
      expect(m.isActive, isFalse);
    });

    test('equality works as a value type', () {
      const a = RunMetadata(
        testId: 't', scenarioId: 'x', topology: RunTopology.sim, startedAtMs: 1,
      );
      const b = RunMetadata(
        testId: 't', scenarioId: 'x', topology: RunTopology.sim, startedAtMs: 1,
      );
      const c = RunMetadata(
        testId: 't', scenarioId: 'y', topology: RunTopology.sim, startedAtMs: 1,
      );
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
      expect(a, isNot(equals(c)));
    });
  });
}
