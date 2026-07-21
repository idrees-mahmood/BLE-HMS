import 'package:harness_director/src/orchestration/run_request.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('RunRequest.fromJson', () {
    test('parses minimal body (no idempotency_key)', () {
      final r = RunRequest.fromJson({
        'scenario_id': '01-baseline-convergence',
        'topology': 'hardware',
      });
      expect(r.scenarioId, '01-baseline-convergence');
      expect(r.topology, RunTopology.hardware);
      expect(r.idempotencyKey, isNull);
    });

    test('parses full body with idempotency_key', () {
      final r = RunRequest.fromJson({
        'scenario_id': '02-partition-heal',
        'topology': 'sim',
        'idempotency_key': 'uuid-v4-abc',
      });
      expect(r.scenarioId, '02-partition-heal');
      expect(r.topology, RunTopology.sim);
      expect(r.idempotencyKey, 'uuid-v4-abc');
    });

    test('throws on missing scenario_id', () {
      expect(
        () => RunRequest.fromJson({'topology': 'sim'}),
        throwsA(isA<FormatException>().having(
          (e) => e.message, 'message', contains('scenario_id'),
        )),
      );
    });

    test('throws on empty scenario_id', () {
      expect(
        () => RunRequest.fromJson({'scenario_id': '', 'topology': 'sim'}),
        throwsA(isA<FormatException>().having(
          (e) => e.message, 'message', contains('scenario_id'),
        )),
      );
    });

    test('throws on missing topology', () {
      expect(
        () => RunRequest.fromJson({'scenario_id': 'x'}),
        throwsA(isA<FormatException>().having(
          (e) => e.message, 'message', contains('topology'),
        )),
      );
    });

    test('throws on unknown topology', () {
      expect(
        () => RunRequest.fromJson({'scenario_id': 'x', 'topology': 'martian'}),
        throwsA(isA<FormatException>().having(
          (e) => e.message, 'message', contains('martian'),
        )),
      );
    });

    test('throws on non-string idempotency_key', () {
      expect(
        () => RunRequest.fromJson({
          'scenario_id': 'x',
          'topology': 'sim',
          'idempotency_key': 42,
        }),
        throwsA(isA<FormatException>().having(
          (e) => e.message, 'message', contains('idempotency_key'),
        )),
      );
    });

    test('throws on empty idempotency_key', () {
      expect(
        () => RunRequest.fromJson({
          'scenario_id': 'x',
          'topology': 'sim',
          'idempotency_key': '',
        }),
        throwsA(isA<FormatException>().having(
          (e) => e.message, 'message', contains('non-empty'),
        )),
      );
    });
  });

  group('RunRequest.toJson', () {
    test('round-trips without idempotency_key', () {
      const req = RunRequest(
        scenarioId: 'x',
        topology: RunTopology.hardware,
      );
      final json = req.toJson();
      expect(json, {'scenario_id': 'x', 'topology': 'hardware'});
      final back = RunRequest.fromJson(json);
      expect(back.scenarioId, 'x');
      expect(back.topology, RunTopology.hardware);
    });

    test('round-trips with idempotency_key', () {
      const req = RunRequest(
        scenarioId: 'x',
        topology: RunTopology.sim,
        idempotencyKey: 'k1',
      );
      final json = req.toJson();
      expect(json, {
        'scenario_id': 'x',
        'topology': 'sim',
        'idempotency_key': 'k1',
      });
    });
  });

  group('RunRequest equality', () {
    test('two requests with identical fields are equal', () {
      const a = RunRequest(
        scenarioId: 'x', topology: RunTopology.sim, idempotencyKey: 'k1',
      );
      const b = RunRequest(
        scenarioId: 'x', topology: RunTopology.sim, idempotencyKey: 'k1',
      );
      expect(a, equals(b));
      expect(a.hashCode, b.hashCode);
    });

    test('different idempotency_key → unequal', () {
      const a = RunRequest(
        scenarioId: 'x', topology: RunTopology.sim, idempotencyKey: 'k1',
      );
      const b = RunRequest(
        scenarioId: 'x', topology: RunTopology.sim, idempotencyKey: 'k2',
      );
      expect(a, isNot(equals(b)));
    });

    test('different scenario_id → unequal', () {
      const a = RunRequest(scenarioId: 'x', topology: RunTopology.sim);
      const b = RunRequest(scenarioId: 'y', topology: RunTopology.sim);
      expect(a, isNot(equals(b)));
    });

    test('different topology → unequal', () {
      const a = RunRequest(scenarioId: 'x', topology: RunTopology.sim);
      const b = RunRequest(scenarioId: 'x', topology: RunTopology.hardware);
      expect(a, isNot(equals(b)));
    });

    test('usable as a Map key', () {
      final m = <RunRequest, int>{};
      m[const RunRequest(scenarioId: 'x', topology: RunTopology.sim)] = 1;
      expect(
        m[const RunRequest(scenarioId: 'x', topology: RunTopology.sim)],
        1,
        reason: 'value equality must make Map lookup work',
      );
    });
  });
}
