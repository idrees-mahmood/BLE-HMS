import 'package:harness_scenarios/src/assertion/extended_primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

const _testId = 't1';

void main() {
  group('MeshFanOutEfficiency', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when avg fan-out meets the floor', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'mesh_forward',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'message_id': 'm1', 'fan_out': 4});
      seedEvent(db,
          testId: _testId,
          eventType: 'mesh_forward',
          deviceId: 'd1',
          wallTimeMs: 200,
          payload: <String, Object?>{'message_id': 'm2', 'fan_out': 6});
      final r = MeshFanOutEfficiency(min: 3.0).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when avg fan-out is below the floor', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'mesh_forward',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'message_id': 'm1', 'fan_out': 1});
      seedEvent(db,
          testId: _testId,
          eventType: 'mesh_forward',
          deviceId: 'd1',
          wallTimeMs: 200,
          payload: <String, Object?>{'message_id': 'm2', 'fan_out': 1});
      final r = MeshFanOutEfficiency(min: 2.0).evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['unique_messages'], 2);
    });

    test('takes max fan-out per unique message_id', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'mesh_forward',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'message_id': 'm1', 'fan_out': 1});
      seedEvent(db,
          testId: _testId,
          eventType: 'mesh_forward',
          deviceId: 'd1',
          wallTimeMs: 110,
          payload: <String, Object?>{'message_id': 'm1', 'fan_out': 5});
      final r = MeshFanOutEfficiency(min: 4.0).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('AntiEntropyRoundCount', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when no peer pair hits the round ceiling', () {
      for (var i = 0; i < 3; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'digest_compared',
            deviceId: 'd1',
            wallTimeMs: i * 100,
            payload: <String, Object?>{
              'peer_a_device': 'd1',
              'peer_b_device': 'd2',
              'hash_match': true,
            });
      }
      final r = AntiEntropyRoundCount(below: 5).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when a peer pair oscillates above the ceiling', () {
      for (var i = 0; i < 6; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'digest_compared',
            deviceId: 'd1',
            wallTimeMs: i * 100,
            payload: <String, Object?>{
              'peer_a_device': 'd1',
              'peer_b_device': 'd2',
              'hash_match': false,
            });
      }
      final r = AntiEntropyRoundCount(below: 5).evaluate(db, _testId);
      expect(r.pass, isFalse);
      final hot = r.metrics['hot_pairs']! as Map;
      expect(hot.length, 1);
    });

    test('canonicalises pair order (a,b) == (b,a)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{
            'peer_a_device': 'd1',
            'peer_b_device': 'd2',
            'hash_match': true,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd2',
          wallTimeMs: 200,
          payload: <String, Object?>{
            'peer_a_device': 'd2',
            'peer_b_device': 'd1',
            'hash_match': true,
          });
      final r = AntiEntropyRoundCount(below: 10).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('BandwidthBudget', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when total bytes are within budget', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_sent',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'byte_size': 200});
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_sent',
          deviceId: 'd1',
          wallTimeMs: 200,
          payload: <String, Object?>{'byte_size': 300});
      final r = BandwidthBudget(below: 1000).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when total bytes exceed budget', () {
      for (var i = 0; i < 5; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_sent',
            deviceId: 'd1',
            wallTimeMs: i * 10,
            payload: <String, Object?>{'byte_size': 300});
      }
      final r = BandwidthBudget(below: 1000).evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['total_bytes'], 1500);
    });

    test('skips events without a byte_size field', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_sent',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'table': 't', 'row_id': 'R'});
      final r = BandwidthBudget(below: 0).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('PerTableConvergence', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when every device agrees on the table', () {
      for (final dev in const ['d1', 'd2']) {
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
      final r =
          PerTableConvergence('patients').evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails and reports slowest device on disagreement', () {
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
          wallTimeMs: 9999,
          lamport: 4,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'is_deleted': false,
          });
      final r =
          PerTableConvergence('patients').evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.metrics['slowest_device'], 'd2');
      expect(r.metrics['slowest_apply_ms'], 9999);
    });

    test('passes vacuously when no applies for the table', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          lamport: 1,
          payload: <String, Object?>{
            'table': 'other',
            'row_id': 'X',
          });
      final r =
          PerTableConvergence('patients').evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('ConflictResolutionDeterminism', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when all roles pick the same winner per (row,lamport)', () {
      for (final dev in const ['d1', 'd2', 'd3']) {
        seedEvent(db,
            testId: _testId,
            eventType: 'conflict_detected',
            deviceId: dev,
            wallTimeMs: 100,
            payload: <String, Object?>{
              'row_id': 'P1',
              'lamport': 7,
              'winner': 'd1',
            });
      }
      final r = ConflictResolutionDeterminism().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when roles disagree on the winner', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_detected',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{
            'row_id': 'P1',
            'lamport': 7,
            'winner': 'd1',
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_detected',
          deviceId: 'd2',
          wallTimeMs: 100,
          payload: <String, Object?>{
            'row_id': 'P1',
            'lamport': 7,
            'winner': 'd2',
          });
      final r = ConflictResolutionDeterminism().evaluate(db, _testId);
      expect(r.pass, isFalse);
      final divergent = r.metrics['divergent']! as Map;
      expect(divergent.containsKey('P1|7'), isTrue);
    });

    test('passes vacuously when there are no conflicts', () {
      final r = ConflictResolutionDeterminism().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('TombstoneFinality', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when no live update follows a tombstone on a device', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          monotonicUs: 1,
          payload: <String, Object?>{
            'row_id': 'P1',
            'is_deleted': false,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 200,
          monotonicUs: 2,
          payload: <String, Object?>{
            'row_id': 'P1',
            'is_deleted': true,
          });
      final r = TombstoneFinality().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when a live update follows a tombstone', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          monotonicUs: 1,
          payload: <String, Object?>{
            'row_id': 'P1',
            'is_deleted': true,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 200,
          monotonicUs: 2,
          payload: <String, Object?>{
            'row_id': 'P1',
            'is_deleted': false,
          });
      final r = TombstoneFinality().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['violations']! as List).length, 1);
    });

    test('isolates per-device finality (one device tomb, other live)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd1',
          wallTimeMs: 100,
          monotonicUs: 1,
          payload: <String, Object?>{
            'row_id': 'P1',
            'is_deleted': true,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 200,
          monotonicUs: 1,
          payload: <String, Object?>{
            'row_id': 'P1',
            'is_deleted': false,
          });
      final r = TombstoneFinality().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('DigestRoundCooldownObserved', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when consecutive mismatches are spaced out', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 0,
          payload: <String, Object?>{
            'peer_a_device': 'd1',
            'peer_b_device': 'd2',
            'hash_match': false,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 35000,
          payload: <String, Object?>{
            'peer_a_device': 'd1',
            'peer_b_device': 'd2',
            'hash_match': false,
          });
      final r = DigestRoundCooldownObserved(const Duration(seconds: 30))
          .evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when consecutive mismatches violate the cooldown', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 0,
          payload: <String, Object?>{
            'peer_a_device': 'd1',
            'peer_b_device': 'd2',
            'hash_match': false,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 5000,
          payload: <String, Object?>{
            'peer_a_device': 'd1',
            'peer_b_device': 'd2',
            'hash_match': false,
          });
      final r = DigestRoundCooldownObserved(const Duration(seconds: 30))
          .evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['violations']! as List).length, 1);
    });

    test('matching digests do not count toward cooldown', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 0,
          payload: <String, Object?>{
            'peer_a_device': 'd1',
            'peer_b_device': 'd2',
            'hash_match': true,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'digest_compared',
          deviceId: 'd1',
          wallTimeMs: 1000,
          payload: <String, Object?>{
            'peer_a_device': 'd1',
            'peer_b_device': 'd2',
            'hash_match': true,
          });
      final r = DigestRoundCooldownObserved(const Duration(seconds: 30))
          .evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('DataUpdateOrderingPerSender', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when applies are in non-decreasing send_seq', () {
      for (var i = 1; i <= 3; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_applied',
            deviceId: 'd2',
            wallTimeMs: i * 100,
            monotonicUs: i,
            payload: <String, Object?>{
              'sender_device_id': 'd1',
              'send_seq': i,
            });
      }
      final r = DataUpdateOrderingPerSender().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails on a strict regression in send_seq', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 100,
          monotonicUs: 1,
          payload: <String, Object?>{
            'sender_device_id': 'd1',
            'send_seq': 5,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 200,
          monotonicUs: 2,
          payload: <String, Object?>{
            'sender_device_id': 'd1',
            'send_seq': 3,
          });
      final r = DataUpdateOrderingPerSender().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['violations']! as List).length, 1);
    });

    test('tolerates retries (duplicate send_seq)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 100,
          monotonicUs: 1,
          payload: <String, Object?>{
            'sender_device_id': 'd1',
            'send_seq': 5,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'd2',
          wallTimeMs: 200,
          monotonicUs: 2,
          payload: <String, Object?>{
            'sender_device_id': 'd1',
            'send_seq': 5,
          });
      final r = DataUpdateOrderingPerSender().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });

  group('NoBufferOverflow', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when no overflow events are emitted', () {
      for (final op in const ['enqueue', 'dequeue', 'expire']) {
        seedEvent(db,
            testId: _testId,
            eventType: 'queue_op',
            deviceId: 'd1',
            wallTimeMs: 100,
            payload: <String, Object?>{'op': op});
      }
      final r = NoBufferOverflow().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when an overflow is emitted', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'queue_op',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'op': 'overflow'});
      final r = NoBufferOverflow().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect((r.metrics['overflows']! as List).length, 1);
    });

    test('reports per-device overflow event ids', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'queue_op',
          deviceId: 'd1',
          wallTimeMs: 100,
          payload: <String, Object?>{'op': 'overflow'});
      seedEvent(db,
          testId: _testId,
          eventType: 'queue_op',
          deviceId: 'd2',
          wallTimeMs: 200,
          payload: <String, Object?>{'op': 'overflow'});
      final r = NoBufferOverflow().evaluate(db, _testId);
      expect(r.pass, isFalse);
      final overflows = r.metrics['overflows']! as List;
      expect(overflows.length, 2);
      final devices = overflows.map((m) => (m as Map)['device']).toSet();
      expect(devices, equals({'d1', 'd2'}));
    });
  });
}
