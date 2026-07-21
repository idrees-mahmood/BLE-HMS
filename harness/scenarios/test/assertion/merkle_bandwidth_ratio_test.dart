import 'package:harness_scenarios/src/assertion/merkle_bandwidth_ratio.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

const _testId = 't1';

/// Seed [n] unique `(table, row_id)` `data_update_applied` events so the
/// assertion has a row universe to size the flat baseline against.
void _seedRows(Database db, int n, {String table = 'patients'}) {
  for (var i = 0; i < n; i++) {
    seedEvent(
      db,
      testId: _testId,
      eventType: 'data_update_applied',
      deviceId: 'd1',
      wallTimeMs: 1000 + i,
      payload: <String, Object?>{'table': table, 'row_id': 'R$i'},
    );
  }
}

void main() {
  group('MerkleBandwidthRatio', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when actual_bytes < baseline × ratio', () {
      // 10 rows × 300 B = 3000 B baseline; ratio 0.5 → threshold 1500 B.
      _seedRows(db, 10);
      // Seed 4 events at 100 B = 400 B total — well under 1500 B.
      for (final type in const <String>[
        'merkle_walk_request_sent',
        'merkle_walk_response_received',
        'row_request_sent',
        'data_update_sent',
      ]) {
        seedEvent(
          db,
          testId: _testId,
          eventType: type,
          deviceId: 'd1',
          wallTimeMs: 2000,
          payload: <String, Object?>{'byte_size': 100},
        );
      }
      final r = MerkleBandwidthRatio().evaluate(db, _testId);
      expect(r.pass, isTrue);
      expect(r.diagnostic, contains('actual=400B'));
      expect(r.diagnostic, contains('baseline=3000B'));
    });

    test('fails when actual exceeds baseline × ratio', () {
      _seedRows(db, 10); // baseline = 3000 B, threshold @ 0.5 = 1500 B.
      // 2000 B in Merkle traffic — exceeds threshold.
      seedEvent(
        db,
        testId: _testId,
        eventType: 'merkle_walk_request_sent',
        deviceId: 'd1',
        wallTimeMs: 2000,
        payload: <String, Object?>{'byte_size': 2000},
      );
      final r = MerkleBandwidthRatio().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['actual_bytes'], 2000);
      expect(r.metrics['baseline_bytes'], 3000);
      expect(r.metrics['row_count'], 10);
      final ratioVal = r.metrics['actual_over_baseline']! as double;
      expect(ratioVal, closeTo(2 / 3, 1e-9));
    });

    test('handles empty event log gracefully (vacuous pass)', () {
      final r = MerkleBandwidthRatio().evaluate(db, _testId);
      expect(r.pass, isTrue);
      expect(r.diagnostic, contains('vacuous'));
    });

    test('respects configurable ratio and perRowEstimateBytes', () {
      // 5 rows × 100 B/row = 500 B baseline, ratio 0.8 → threshold 400 B.
      _seedRows(db, 5);
      // 350 B actual — should pass under the looser params.
      seedEvent(
        db,
        testId: _testId,
        eventType: 'merkle_walk_response_received',
        deviceId: 'd1',
        wallTimeMs: 2000,
        payload: <String, Object?>{'byte_size': 350},
      );
      final lenient = MerkleBandwidthRatio(
        ratio: 0.8,
        perRowEstimateBytes: 100,
      ).evaluate(db, _testId);
      expect(lenient.pass, isTrue);
      expect(lenient.metrics, isEmpty); // pass results carry no metrics

      // Same data, default params: baseline = 5×300 = 1500 B,
      // threshold @ 0.5 = 750 B — 350 B still passes comfortably.
      final strict = MerkleBandwidthRatio().evaluate(db, _testId);
      expect(strict.pass, isTrue);

      // Tighten ratio to 0.2 → threshold = 300 B; 350 B should now fail.
      final veryStrict =
          MerkleBandwidthRatio(ratio: 0.2).evaluate(db, _testId);
      expect(veryStrict.pass, isFalse);
      expect(veryStrict.metrics['ratio_threshold'], 0.2);
    });

    test('diagnostic surfaces actual vs baseline and ratio components', () {
      _seedRows(db, 4); // baseline = 1200 B; threshold @ 0.5 = 600 B.
      seedEvent(
        db,
        testId: _testId,
        eventType: 'row_request_sent',
        deviceId: 'd1',
        wallTimeMs: 2000,
        payload: <String, Object?>{'byte_size': 800},
      );
      final r = MerkleBandwidthRatio().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.diagnostic, contains('actual=800B'));
      expect(r.diagnostic, contains('baseline=1200B'));
      expect(r.diagnostic, contains('rows=4'));
      expect(r.diagnostic, contains('300B'));
      expect(r.diagnostic, contains('ratio=0.5'));
      final perType = r.metrics['per_type_bytes']! as Map;
      expect(perType['row_request_sent'], 800);
    });

    test('only counts events with a byte_size payload field', () {
      _seedRows(db, 2); // baseline = 600 B, threshold @ 0.5 = 300 B.
      // Two events: one with byte_size, one without. Only the first
      // contributes.
      seedEvent(
        db,
        testId: _testId,
        eventType: 'merkle_walk_request_sent',
        deviceId: 'd1',
        wallTimeMs: 2000,
        payload: <String, Object?>{'byte_size': 50},
      );
      seedEvent(
        db,
        testId: _testId,
        eventType: 'merkle_walk_response_received',
        deviceId: 'd1',
        wallTimeMs: 2001,
        payload: <String, Object?>{'note': 'no byte_size here'},
      );
      final r = MerkleBandwidthRatio().evaluate(db, _testId);
      expect(r.pass, isTrue);
      expect(r.diagnostic, contains('actual=50B'));
    });
  });
}
