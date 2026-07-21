import 'package:harness_scenarios/src/assertion/metric_queries.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

const _testId = 't1';

void main() {
  late Database db;
  setUp(() {
    db = sqlite3.openInMemory();
    createEventsSchema(db);
  });
  tearDown(() => db.dispose());

  // ---------------------------------------------------------------------------
  // 1. latestAppliedPerRolePerRow
  // ---------------------------------------------------------------------------

  group('latestAppliedPerRolePerRow', () {
    test('returns the latest apply per (device, row) tuple', () {
      // Two devices, two rows; later wall_time_ms wins.
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          lamport: 1,
          payload: {'table': 'patient', 'row_id': 'r1', 'is_deleted': false});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 200,
          lamport: 2,
          payload: {'table': 'patient', 'row_id': 'r1', 'is_deleted': true});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 150,
          lamport: 3,
          payload: {'table': 'patient', 'row_id': 'r1', 'is_deleted': false});

      final rows = latestAppliedPerRolePerRow(db, _testId);
      expect(rows, hasLength(2));
      final byDev = {for (final r in rows) r.deviceId: r};
      expect(byDev['d1']!.lamport, 2);
      expect(byDev['d1']!.isDeleted, isTrue);
      expect(byDev['d1']!.wallTimeMs, 200);
      expect(byDev['d2']!.lamport, 3);
      expect(byDev['d2']!.isDeleted, isFalse);
    });

    test('skips rows missing table or row_id and returns empty when none seen',
        () {
      // Malformed: no row_id.
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: {'table': 'patient'});
      final empty = latestAppliedPerRolePerRow(db, _testId);
      expect(empty, isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // 2. digestsByDeviceTable
  // ---------------------------------------------------------------------------

  group('digestsByDeviceTable', () {
    test('keeps only the latest digest per (device, table)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: {'table': 'patient', 'hash': 'h1'});
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 200,
          payload: {'table': 'patient', 'hash': 'h2'});
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd2',
          wallTimeMs: 110,
          payload: {'table': 'patient', 'hash': 'h2'});

      final digests = digestsByDeviceTable(db, _testId);
      expect(digests, hasLength(2));
      final byDev = {for (final r in digests) r.deviceId: r};
      expect(byDev['d1']!.hash, 'h2');
      expect(byDev['d1']!.wallTimeMs, 200);
      expect(byDev['d2']!.hash, 'h2');
    });

    test('skips malformed digest payloads (missing table or hash)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: {'table': 'patient'}); // no hash
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd2',
          wallTimeMs: 110,
          payload: {'hash': 'h1'}); // no table
      expect(digestsByDeviceTable(db, _testId), isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // 3. eventsByType
  // ---------------------------------------------------------------------------

  group('eventsByType', () {
    test('returns only events of the requested type, ordered by wall_time_ms',
        () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 200,
          payload: {'table': 'patient', 'row_id': 'r2'});
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: {'table': 'patient', 'row_id': 'r1'});
      // Different type — must be excluded.
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 50,
          payload: {'table': 'patient', 'hash': 'h1'});

      final writes = eventsByType(db, _testId, 'local_write');
      expect(writes, hasLength(2));
      expect(writes[0].wallTimeMs, 100);
      expect(writes[1].wallTimeMs, 200);
      expect(writes[0].payload['row_id'], 'r1');
    });

    test('isolates results by test_id', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 100);
      seedEvent(db,
          testId: 'other_test',
          eventType: 'local_write',
          deviceId: 'd2',
          wallTimeMs: 100);
      final mine = eventsByType(db, _testId, 'local_write');
      expect(mine, hasLength(1));
      expect(mine.single.deviceId, 'd1');
    });
  });

  // ---------------------------------------------------------------------------
  // 4. peerPairsForDigests
  // ---------------------------------------------------------------------------

  group('peerPairsForDigests', () {
    test('returns each peer pair exactly once regardless of order', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: {'peer_a_device': 'd1', 'peer_b_device': 'd2'});
      // Same pair, different ordering — must collapse.
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd2',
          wallTimeMs: 110,
          payload: {'peer_a_device': 'd2', 'peer_b_device': 'd1'});
      // A genuinely new pair.
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 120,
          payload: {'peer_a_device': 'd1', 'peer_b_device': 'd3'});

      final pairs = peerPairsForDigests(db, _testId);
      expect(pairs, hasLength(2));
      final keys = pairs.map((p) => p.key).toSet();
      expect(keys, {'d1|d2', 'd1|d3'});
    });

    test('returns empty list when no digest_compared events exist', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_announced',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: {'table': 'patient', 'hash': 'h1'});
      expect(peerPairsForDigests(db, _testId), isEmpty);
    });
  });

  // ---------------------------------------------------------------------------
  // 5. lastWriteWallTime
  // ---------------------------------------------------------------------------

  group('lastWriteWallTime', () {
    test('returns the maximum wall_time_ms across local_write events', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 100);
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd2',
          wallTimeMs: 350);
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'd1',
          wallTimeMs: 200);
      // Other event types must not contribute.
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 9999);

      expect(lastWriteWallTime(db, _testId), 350);
    });

    test('returns null when no local_write events exist', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: {'table': 'patient', 'row_id': 'r1'});
      expect(lastWriteWallTime(db, _testId), isNull);
    });
  });
}
