import 'package:harness_scenarios/src/assertion/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

const _testId = 't1';

void main() {
  group('ConvergesWithin', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when every device hash matches within the window', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 1000);
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 1500,
          payload: <String, Object?>{'table': 'patients', 'hash': 'H'});
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd2',
          wallTimeMs: 1800,
          payload: <String, Object?>{'table': 'patients', 'hash': 'H'});

      final r = ConvergesWithin(const Duration(seconds: 5))
          .evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when convergence happens after the deadline', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 1000);
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 1500,
          payload: <String, Object?>{'table': 'patients', 'hash': 'H'});
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd2',
          wallTimeMs: 9000,
          payload: <String, Object?>{'table': 'patients', 'hash': 'H'});

      final r = ConvergesWithin(const Duration(seconds: 1))
          .evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['converged_at_ms'], 9000);
    });

    test('fails when devices never agree on a hash', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 1000);
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 1500,
          payload: <String, Object?>{'table': 'patients', 'hash': 'A'});
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd2',
          wallTimeMs: 1800,
          payload: <String, Object?>{'table': 'patients', 'hash': 'B'});

      final r = ConvergesWithin(const Duration(seconds: 5))
          .evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['pending_tables']! as List).contains('patients'),
          isTrue);
    });
  });

  group('AllRolesAgree', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when all roles end with identical lamport/is_deleted', () {
      for (final dev in const ['d1', 'd2', 'd3']) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_applied',
            deviceId: dev,
            wallTimeMs: 1000,
            lamport: 5,
            payload: <String, Object?>{
              'table': 'patients',
              'row_id': 'P1',
              'is_deleted': false,
            });
      }
      final r = AllRolesAgree('patients').evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when one role lags on lamport', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 1000,
          lamport: 5,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'is_deleted': false,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 1000,
          lamport: 4,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'is_deleted': false,
          });
      final r = AllRolesAgree('patients').evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['disagreeing_rows']! as List).contains('P1'), isTrue);
    });

    test('uses only the latest applied state per device', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          lamport: 1,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'is_deleted': false,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 2000,
          lamport: 7,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'is_deleted': true,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 2000,
          lamport: 7,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'is_deleted': true,
          });
      final r = AllRolesAgree('patients').evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('RowConverges', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when every device ends on the same tuple', () {
      for (final dev in const ['d1', 'd2']) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_applied',
            deviceId: dev,
            wallTimeMs: 1000,
            lamport: 9,
            payload: <String, Object?>{'row_id': 'P1', 'is_deleted': false});
      }
      final r = RowConverges('P1').evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when devices end on different tuples', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 1000,
          lamport: 9,
          payload: <String, Object?>{'row_id': 'P1', 'is_deleted': false});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 1000,
          lamport: 9,
          payload: <String, Object?>{'row_id': 'P1', 'is_deleted': true});
      final r = RowConverges('P1').evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['distinct_tuples']! as List).length, 2);
    });

    test('fails when nobody ever applied the row', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 1000,
          lamport: 1,
          payload: <String, Object?>{'row_id': 'OTHER', 'is_deleted': false});
      final r = RowConverges('P1').evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['devices'], 0);
    });
  });

  group('NoDataLoss', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when every write is applied on every other device', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'table': 'patients', 'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 200,
          payload: <String, Object?>{'table': 'patients', 'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd3',
          wallTimeMs: 200,
          payload: <String, Object?>{'table': 'patients', 'row_id': 'P1'});
      final r = NoDataLoss().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when one peer never applied the row', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'table': 'patients', 'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 200,
          payload: <String, Object?>{'table': 'patients', 'row_id': 'P1'});
      // d3 only "exists" via a different event but never applies P1.
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_received',
          deviceId: 'd3',
          wallTimeMs: 150,
          payload: <String, Object?>{'table': 'patients', 'row_id': 'P1'});
      final r = NoDataLoss().evaluate(db, _testId);
      expect(r.pass, isFalse);
      final missing = r.metrics['missing']! as Map;
      expect((missing['patients|P1']! as List).contains('d3'), isTrue);
    });

    test('passes when there are no writes', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'table': 'patients', 'row_id': 'X'});
      final r = NoDataLoss().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('EndToEndLatencyP99', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when p99 latency is under budget', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'table': 't', 'row_id': 'R'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 150,
          payload: <String, Object?>{'table': 't', 'row_id': 'R'});
      final r = EndToEndLatencyP99(under: const Duration(milliseconds: 100))
          .evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when p99 latency exceeds budget', () {
      // 99 pairs at 50ms, then one outlier at 5000ms; p99 is the outlier.
      for (var i = 0; i < 99; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'local_write',
            deviceId: 'd1',
            wallTimeMs: i * 1000,
            payload: <String, Object?>{'table': 't', 'row_id': 'R$i'});
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_applied',
            deviceId: 'd2',
            wallTimeMs: i * 1000 + 50,
            payload: <String, Object?>{'table': 't', 'row_id': 'R$i'});
      }
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 200000,
          payload: <String, Object?>{'table': 't', 'row_id': 'OUT'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 205000,
          payload: <String, Object?>{'table': 't', 'row_id': 'OUT'});
      final r = EndToEndLatencyP99(under: const Duration(milliseconds: 1000))
          .evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['p99_ms'], 5000);
    });

    test('passes vacuously when no write/apply pairs exist', () {
      final r = EndToEndLatencyP99(under: const Duration(seconds: 1))
          .evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('NoLamportRegressions', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when lamport is monotonic per (device,row)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          monotonicUs: 1,
          lamport: 1,
          payload: <String, Object?>{'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 200,
          monotonicUs: 2,
          lamport: 2,
          payload: <String, Object?>{'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 300,
          monotonicUs: 3,
          lamport: 5,
          payload: <String, Object?>{'row_id': 'P1'});
      final r = NoLamportRegressions().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when lamport regresses for a (device,row)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          monotonicUs: 1,
          lamport: 5,
          payload: <String, Object?>{'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 200,
          monotonicUs: 2,
          lamport: 3,
          payload: <String, Object?>{'row_id': 'P1'});
      final r = NoLamportRegressions().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['regressions']! as List).length, 1);
    });

    test('separate (device,row) lamport sequences do not cross-pollute', () {
      // d1/P1 goes 1->2; d1/P2 goes 100->50 (regression on P2 only).
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          monotonicUs: 1,
          lamport: 1,
          payload: <String, Object?>{'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 110,
          monotonicUs: 2,
          lamport: 100,
          payload: <String, Object?>{'row_id': 'P2'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 120,
          monotonicUs: 3,
          lamport: 2,
          payload: <String, Object?>{'row_id': 'P1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 130,
          monotonicUs: 4,
          lamport: 50,
          payload: <String, Object?>{'row_id': 'P2'});
      final r = NoLamportRegressions().evaluate(db, _testId);
      expect(r.pass, isFalse);
      final regs = r.metrics['regressions']! as List;
      expect(regs.length, 1);
      expect((regs.first as Map)['row_id'], 'P2');
    });
  });

  group('MessageCountBelow', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when count is exactly the limit', () {
      for (var i = 0; i < 5; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_sent',
            deviceId: 'd1',
            wallTimeMs: i);
      }
      final r = MessageCountBelow(5).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when count exceeds the limit', () {
      for (var i = 0; i < 11; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_sent',
            deviceId: 'd1',
            wallTimeMs: i);
      }
      final r = MessageCountBelow(10).evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['count'], 11);
    });

    test('ignores other event types', () {
      for (var i = 0; i < 100; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_received',
            deviceId: 'd1',
            wallTimeMs: i);
      }
      final r = MessageCountBelow(0).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('TombstoneWins', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when every tombstone conflict resolves to tombstone', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_detected',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{
            'is_tombstone': true,
            'resolved_to_tombstone': true,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_detected',
          deviceId: 'd2',
          wallTimeMs: 200,
          payload: <String, Object?>{
            'is_tombstone': true,
            'resolved_to_tombstone': true,
          });
      final r = TombstoneWins().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when a tombstone conflict resolves to a live row', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_detected',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{
            'is_tombstone': true,
            'resolved_to_tombstone': false,
          });
      final r = TombstoneWins().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['tombstone_conflicts_total'], 1);
    });

    test('ignores conflicts where neither side was a tombstone', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_detected',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{
            'is_tombstone': false,
            'resolved_to_tombstone': false,
          });
      final r = TombstoneWins().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('NoStuckFullResend', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when every started session completes in time', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'full_resend_started',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'session_id': 's1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'full_resend_completed',
          deviceId: 'd1',
          wallTimeMs: 500,
          payload: <String, Object?>{'session_id': 's1'});
      final r = NoStuckFullResend(within: const Duration(seconds: 5))
          .evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when a session never completes', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'full_resend_started',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'session_id': 's1'});
      final r = NoStuckFullResend(within: const Duration(seconds: 5))
          .evaluate(db, _testId);
      expect(r.pass, isFalse);
      final stuck = r.metrics['stuck']! as List;
      expect((stuck.first as Map)['reason'], 'never_completed');
    });

    test('fails when a session completes after the budget', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'full_resend_started',
          deviceId: 'd1',
          wallTimeMs: 0,
          payload: <String, Object?>{'session_id': 's1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'full_resend_completed',
          deviceId: 'd1',
          wallTimeMs: 60000,
          payload: <String, Object?>{'session_id': 's1'});
      final r = NoStuckFullResend(within: const Duration(seconds: 1))
          .evaluate(db, _testId);
      expect(r.pass, isFalse);
      final stuck = r.metrics['stuck']! as List;
      expect((stuck.first as Map)['reason'], 'too_slow');
      expect((stuck.first as Map)['elapsed_ms'], 60000);
    });
  });
}
