import 'package:harness_scenarios/src/assertion/ripple_depth_bound.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

const _testId = 't1';

void _raise(
  Database db, {
  required int t,
  String table = 'patients',
  String rowId = 'P1',
  String device = 'd1',
}) {
  seedEvent(
    db,
    testId: _testId,
    eventType: 'conflict_raised',
    deviceId: device,
    wallTimeMs: t,
    monotonicUs: t,
    payload: <String, Object?>{'table': table, 'row_id': rowId},
  );
}

void _resolve(
  Database db, {
  required int t,
  String table = 'patients',
  String rowId = 'P1',
  String device = 'd1',
}) {
  seedEvent(
    db,
    testId: _testId,
    eventType: 'conflict_resolved_local',
    deviceId: device,
    wallTimeMs: t,
    monotonicUs: t,
    payload: <String, Object?>{'table': table, 'row_id': rowId},
  );
}

void main() {
  group('RippleDepthBound', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes vacuously when no conflict events exist', () {
      final r = RippleDepthBound().evaluate(db, _testId);
      expect(r.pass, isTrue);
      expect(r.diagnostic, contains('no conflict events'));
    });

    test('depth 1 — single raise+resolve passes default bound (3)', () {
      _raise(db, t: 1000);
      _resolve(db, t: 2000);
      final r = RippleDepthBound().evaluate(db, _testId);
      expect(r.pass, isTrue);
      expect(r.metrics, isEmpty); // pass has empty metrics
    });

    test('serial raise+resolve cycles stay at depth 1', () {
      // Three sequential raise → resolve cycles on the same row.
      // Counter never exceeds 1 because each resolve decrements before
      // the next raise.
      _raise(db, t: 1000);
      _resolve(db, t: 2000);
      _raise(db, t: 3000);
      _resolve(db, t: 4000);
      _raise(db, t: 5000);
      _resolve(db, t: 6000);
      final r = RippleDepthBound(bound: 1).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('overlapping raises stack — fails when depth exceeds bound', () {
      // Four raises before any resolve → depth peaks at 4 > bound 3.
      _raise(db, t: 1000);
      _raise(db, t: 1100);
      _raise(db, t: 1200);
      _raise(db, t: 1300); // depth = 4 here
      _resolve(db, t: 2000);
      final r = RippleDepthBound().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['max_depth'], 4);
      expect(r.metrics['bound'], 3);
      expect(r.metrics['worst_row'], 'patients/P1');
      expect(r.diagnostic, contains('patients/P1'));
      expect(r.diagnostic, contains('4'));
    });

    test('configurable bound — same data passes when bound is looser', () {
      _raise(db, t: 1000);
      _raise(db, t: 1100);
      _raise(db, t: 1200); // depth = 3
      final tight = RippleDepthBound(bound: 2).evaluate(db, _testId);
      expect(tight.pass, isFalse);
      expect(tight.metrics['max_depth'], 3);
      final loose = RippleDepthBound(bound: 5).evaluate(db, _testId);
      expect(loose.pass, isTrue);
    });

    test('per-row isolation — one hot row does not shadow a cold row', () {
      // Cold row P1 stays at depth 1.
      _raise(db, t: 1000, rowId: 'P1');
      _resolve(db, t: 2000, rowId: 'P1');
      // Hot row P2 climbs to 4.
      for (var i = 0; i < 4; i++) {
        _raise(db, t: 3000 + i * 10, rowId: 'P2');
      }
      final r = RippleDepthBound().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['worst_row'], 'patients/P2');
      final perRow = r.metrics['per_row_max_depth']! as Map;
      expect(perRow['patients/P1'], 1);
      expect(perRow['patients/P2'], 4);
    });

    test('resolve below zero is clamped (extra resolves do not underflow)',
        () {
      // Two resolves with no raises → depth must floor at 0, not -2.
      _resolve(db, t: 1000);
      _resolve(db, t: 2000);
      _raise(db, t: 3000); // depth = 1, not -1
      final r = RippleDepthBound(bound: 0).evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['max_depth'], 1);
    });
  });
}
