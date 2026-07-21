/// Tests for `RowCountParity` — per-device row count equality.
///
/// Semantics: for each device, count distinct row_ids in `table` whose
/// **latest-Lamport event** (across `local_write` + `data_update_applied`)
/// is NOT a delete. Combines `local_write` + `data_update_applied`.
/// Conflict branches stay OUT of the count (one logical row = one count).
///
/// Assertion passes when every device's count == expected AND at least
/// one device exists.
library;

import 'package:harness_scenarios/src/assertion/primitives.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

const _testId = 't1';

void main() {
  group('RowCountParity', () {
    late Database db;
    setUp(() {
      db = sqlite3.openInMemory();
      createEventsSchema(db);
    });
    tearDown(() => db.dispose());

    test('describe() emits primitive + params', () {
      final a = RowCountParity(table: 'patient', expected: 12);
      expect(a.describe(), {
        'primitive': 'RowCountParity',
        'params': {'table': 'patient', 'expected': 12},
      });
    });

    test('passes when both devices have 12 distinct row_ids', () {
      // Device A writes P1..P12 locally; device B sees each as
      // data_update_applied (mirrors the 12-record-late-join scenario).
      for (var i = 1; i <= 12; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'local_write',
            deviceId: 'phA',
            wallTimeMs: 1000 + i,
            lamport: i,
            payload: <String, Object?>{
              'table': 'patient',
              'row_id': 'P$i',
            });
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_applied',
            deviceId: 'phB',
            wallTimeMs: 2000 + i,
            lamport: i,
            payload: <String, Object?>{
              'table': 'patient',
              'row_id': 'P$i',
            });
      }
      final r =
          RowCountParity(table: 'patient', expected: 12).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when one device is short by one row', () {
      for (var i = 1; i <= 12; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'local_write',
            deviceId: 'phA',
            wallTimeMs: 1000 + i,
            lamport: i,
            payload: <String, Object?>{
              'table': 'patient',
              'row_id': 'P$i',
            });
      }
      // phB only saw 11 of them.
      for (var i = 1; i <= 11; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'data_update_applied',
            deviceId: 'phB',
            wallTimeMs: 2000 + i,
            lamport: i,
            payload: <String, Object?>{
              'table': 'patient',
              'row_id': 'P$i',
            });
      }
      final r =
          RowCountParity(table: 'patient', expected: 12).evaluate(db, _testId);
      expect(r.pass, isFalse);
    });

    test('excludes a row whose highest-Lamport event is a delete', () {
      // phA writes P1 (lamport 1), then deletes it (lamport 5).
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          lamport: 1,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
            'is_deleted': false,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1500,
          lamport: 5,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
            'is_deleted': true,
          });
      // phA also has P2..P12 alive.
      for (var i = 2; i <= 12; i++) {
        seedEvent(db,
            testId: _testId,
            eventType: 'local_write',
            deviceId: 'phA',
            wallTimeMs: 2000 + i,
            lamport: 10 + i,
            payload: <String, Object?>{
              'table': 'patient',
              'row_id': 'P$i',
            });
      }
      // Expect 11 (P2..P12), so expected:11 should pass; expected:12 fails.
      expect(
        RowCountParity(table: 'patient', expected: 11)
            .evaluate(db, _testId)
            .pass,
        isTrue,
      );
      expect(
        RowCountParity(table: 'patient', expected: 12)
            .evaluate(db, _testId)
            .pass,
        isFalse,
      );
    });

    test('counts a row whose latest event is a re-add after a delete', () {
      // delete at lamport 2, re-create at lamport 5 — latest is NOT a
      // delete, so row counts.
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          lamport: 2,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
            'is_deleted': true,
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1500,
          lamport: 5,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
            'is_deleted': false,
          });
      final r =
          RowCountParity(table: 'patient', expected: 1).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('combines local_write + data_update_applied on the same device', () {
      // phA writes P1 locally (lamport 1) then applies a remote update
      // raising it to lamport 7 — still one logical row.
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          lamport: 1,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
          });
      seedEvent(db,
          testId: _testId,
          eventType: 'data_update_applied',
          deviceId: 'phA',
          wallTimeMs: 2000,
          lamport: 7,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
          });
      final r =
          RowCountParity(table: 'patient', expected: 1).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('ignores rows from other tables', () {
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          lamport: 1,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
          });
      // medical_record entries must NOT contribute to the patient count.
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1100,
          lamport: 2,
          payload: <String, Object?>{
            'table': 'medical_record',
            'row_id': 'R1',
          });
      final r =
          RowCountParity(table: 'patient', expected: 1).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });

    test('fails when no device has any rows', () {
      final r =
          RowCountParity(table: 'patient', expected: 0).evaluate(db, _testId);
      expect(r.pass, isFalse,
          reason: 'assertion requires at least one device to exist');
    });

    test('device with NO rows in table fails parity', () {
      // Critical for 12-record-late-join: if role 2 never converges
      // because BLE failed, it has zero patient events. RowCountParity
      // must SURFACE this as a mismatch, not silently pass because the
      // device is missing from the SQL result.
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          lamport: 1,
          payload: {'table': 'patient', 'row_id': 'P1', 'is_deleted': false});
      // phB exists (has SOME event for the test) but no patient writes.
      seedEvent(db,
          testId: _testId,
          eventType: 'peer_connect',
          deviceId: 'phB',
          wallTimeMs: 1500,
          lamport: 0,
          payload: const {'peer': 'esp-XX'});
      final r =
          RowCountParity(table: 'patient', expected: 1).evaluate(db, _testId);
      expect(r.pass, isFalse,
          reason: 'phB has 0 patient rows; must NOT silently pass');
    });

    test('treats missing is_deleted as not deleted (V1 payloads)', () {
      // Some SyncEngine emit paths may omit is_deleted entirely; the
      // primitive must coalesce to "alive".
      seedEvent(db,
          testId: _testId,
          eventType: 'local_write',
          deviceId: 'phA',
          wallTimeMs: 1000,
          lamport: 1,
          payload: <String, Object?>{
            'table': 'patient',
            'row_id': 'P1',
            // is_deleted intentionally absent
          });
      final r =
          RowCountParity(table: 'patient', expected: 1).evaluate(db, _testId);
      expect(r.pass, isTrue);
    });
  });
}
