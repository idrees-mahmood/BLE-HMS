import 'package:harness_scenarios/src/assertion/edits_lostlessness.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

const _testId = 't1';

void main() {
  group('EditsLostlessness', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('passes when every local_write has a matching data_update_applied '
        'on another device', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'content_hash': 'abc',
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'phB',
          wallTimeMs: 1500,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'content_hash': 'abc',
          });
      final r = EditsLostlessness().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('passes when local_write became a conflict_raised on the peer', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_raised',
          deviceId: 'phB',
          wallTimeMs: 1500,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'remote_device_id': 'phA',
          });
      final r = EditsLostlessness().evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when a local_write has no matching applied or raised', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P_LOST',
          });
      final r = EditsLostlessness().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.diagnostic, contains('P_LOST'));
      expect(r.metrics['total_writes'], 1);
    });

    test('fails when only a same-device data_update_applied exists '
        '(self-apply does not count)', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'phA', // same device — must not satisfy the write
          wallTimeMs: 1500,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
          });
      final r = EditsLostlessness().evaluate(db, _testId);
      expect(r.pass, isFalse);
      expect(r.diagnostic, contains('P1'));
    });

    test('fails when conflict_raised names a different remote_device_id', () {
      // phA writes, phB raises a conflict but blames phC, not phA — so
      // phA's edit is still unaccounted for.
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'conflict_raised',
          deviceId: 'phB',
          wallTimeMs: 1500,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'remote_device_id': 'phC',
          });
      final r = EditsLostlessness().evaluate(db, _testId);
      expect(r.pass, isFalse);
    });

    test('fails when content_hash mismatches between write and apply', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'content_hash': 'aaa',
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'phB',
          wallTimeMs: 1500,
          payload: <String, Object?>{
            'table': 'patients',
            'row_id': 'P1',
            'content_hash': 'bbb', // different edit landed
          });
      final r = EditsLostlessness().evaluate(db, _testId);
      expect(r.pass, isFalse);
    });

    test('passes vacuously when there are no local_write events', () {
      final r = EditsLostlessness().evaluate(db, _testId);
      expect(r.pass, isTrue);
      expect(r.diagnostic, contains('no local_write'));
    });
  });
}
