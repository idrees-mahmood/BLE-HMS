import 'dart:convert';

import 'package:harness_scenarios/src/assertion/assertion.dart';
import 'package:harness_scenarios/src/assertion/assertion_runner.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:test/test.dart';

import '_schema_helper.dart';

class _AlwaysPass extends Assertion {
  @override
  String get name => 'always_pass';
  @override
  AssertionResult evaluate(Database db, String testId) =>
      const AssertionResult.pass('ok');
  @override
  Map<String, Object?> describe() =>
      {'primitive': '_AlwaysPass', 'params': <String, Object?>{}};
}

class _AlwaysFail extends Assertion {
  @override
  String get name => 'always_fail';
  @override
  AssertionResult evaluate(Database db, String testId) =>
      const AssertionResult.fail(
        'nope',
        metrics: <String, Object?>{'why': 42, 'tag': 'x'},
      );
  @override
  Map<String, Object?> describe() =>
      {'primitive': '_AlwaysFail', 'params': <String, Object?>{}};
}

class _Throws extends Assertion {
  @override
  String get name => 'throws';
  @override
  AssertionResult evaluate(Database db, String testId) =>
      throw StateError('boom');
  @override
  Map<String, Object?> describe() =>
      {'primitive': '_Throws', 'params': <String, Object?>{}};
}

class _SeesEvents extends Assertion {
  @override
  String get name => 'sees_events';
  @override
  AssertionResult evaluate(Database db, String testId) {
    final r = db.select(
      "SELECT COUNT(*) AS c FROM events "
      "WHERE test_id = ? AND event_type = 'local_write'",
      <Object?>[testId],
    );
    final count = r.single['c'] as int;
    return count > 0
        ? AssertionResult.pass('saw $count writes')
        : const AssertionResult.fail('no writes');
  }
  @override
  Map<String, Object?> describe() =>
      {'primitive': '_SeesEvents', 'params': <String, Object?>{}};
}

void main() {
  group('AssertionRunner', () {
    late Database db;

    setUp(() {
      db = sqlite3.open(':memory:');
      createEventsSchema(db);
    });

    tearDown(() => db.dispose());

    test('writes one assertion row per result with pass/diagnostic/metrics',
        () {
      final runner = AssertionRunner(
        db: db,
        testId: 't1',
        now: () => 1000,
      );
      final results = runner.run([_AlwaysPass(), _AlwaysFail()]);

      expect(results.length, 2);
      expect(results[0].pass, isTrue);
      expect(results[1].pass, isFalse);

      final rows = db.select(
        "SELECT payload, event_type FROM events "
        "WHERE test_id = 't1' AND event_type = 'assertion' ORDER BY id",
      );
      expect(rows.length, 2);
      final p0 = jsonDecode(rows[0]['payload'] as String) as Map;
      final p1 = jsonDecode(rows[1]['payload'] as String) as Map;
      expect(p0['name'], 'always_pass');
      expect(p0['pass'], isTrue);
      expect(p0['diagnostic'], 'ok');
      expect(p0['metrics'], <String, Object?>{});
      expect(p1['name'], 'always_fail');
      expect(p1['pass'], isFalse);
      expect(p1['diagnostic'], 'nope');
      expect(p1['metrics'], <String, Object?>{'why': 42, 'tag': 'x'});
    });

    test('an assertion that throws is captured as a fail row, not propagated',
        () {
      final runner = AssertionRunner(db: db, testId: 't2', now: () => 1);
      final results = runner.run([_Throws()]);
      expect(results.single.pass, isFalse);
      expect(results.single.diagnostic, contains('assertion threw'));

      final rows = db.select(
        "SELECT payload FROM events "
        "WHERE test_id = 't2' AND event_type = 'assertion'",
      );
      expect(rows.length, 1);
      final p = jsonDecode(rows.single['payload'] as String) as Map;
      expect(p['pass'], isFalse);
      expect(p['name'], 'throws');
    });

    test('assertions read seeded events and produce a pass when expected', () {
      seedEvent(
        db,
        testId: 't3',
        eventType: 'local_write',
        deviceId: 'd1',
        wallTimeMs: 500,
        payload: const <String, Object?>{'table': 'patient', 'row_id': 'P1'},
      );
      final runner = AssertionRunner(db: db, testId: 't3', now: () => 999);
      final results = runner.run([_SeesEvents()]);
      expect(results.single.pass, isTrue);
      expect(results.single.diagnostic, 'saw 1 writes');
    });

    test('only rows for this testId become assertion rows', () {
      // Pre-existing rows for a different testId must not be counted.
      seedEvent(
        db,
        testId: 'other',
        eventType: 'local_write',
        deviceId: 'd1',
        wallTimeMs: 1,
      );
      final runner = AssertionRunner(db: db, testId: 't4', now: () => 7);
      runner.run([_AlwaysPass()]);

      final mine = db.select(
        "SELECT COUNT(*) AS c FROM events "
        "WHERE test_id = 't4' AND event_type = 'assertion'",
      );
      final theirs = db.select(
        "SELECT COUNT(*) AS c FROM events "
        "WHERE test_id = 'other' AND event_type = 'assertion'",
      );
      expect(mine.single['c'], 1);
      expect(theirs.single['c'], 0);
    });

    test('wall_time_ms on assertion rows comes from the injected clock', () {
      var t = 50;
      final runner = AssertionRunner(
        db: db,
        testId: 't5',
        now: () => t++,
      );
      runner.run([_AlwaysPass(), _AlwaysFail(), _AlwaysPass()]);
      final rows = db.select(
        "SELECT wall_time_ms FROM events "
        "WHERE test_id = 't5' AND event_type = 'assertion' ORDER BY id",
      );
      expect(rows.map((r) => r['wall_time_ms']).toList(), [50, 51, 52]);
    });
  });
}
