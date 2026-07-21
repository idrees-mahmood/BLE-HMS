import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';

// NOTE: do NOT import `package:drift/drift.dart` here — it exports an
// `isNotNull` constant that shadows the `flutter_test` matcher of the
// same name, silently turning `expect(x, isNotNull)` into a column
// expression comparison and making the assertion pass for the wrong
// reason. If Drift types become necessary, import them explicitly with
// a `show` clause.

void main() {
  test(
      'vital_signs gains row_leaf_hash + corrects_vital_id, loses version, '
      'no parent_* / conflict_pending columns', () async {
    // Vital signs are a G-Set: rows are immutable once
    // written so concurrent edits cannot conflict. That means *no*
    // `parent_lamport`, `parent_row_hash`, or `conflict_pending`
    // columns — unlike patients (v4) and medical_records (v5).
    // Corrections are modelled as new rows with a self-referential
    // FK via `corrects_vital_id`.
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final cols = await db
        .customSelect('PRAGMA table_info(vital_signs);')
        .map((r) => r.read<String>('name'))
        .get();
    expect(cols, contains('row_leaf_hash'));
    expect(cols, contains('corrects_vital_id'));
    expect(cols, isNot(contains('version')));
    expect(cols, isNot(contains('parent_lamport')));
    expect(cols, isNot(contains('parent_row_hash')));
    expect(cols, isNot(contains('conflict_pending')));
  });

  test('schema v6 ADD COLUMN against existing columns raises duplicate-column',
      () async {
    // Idempotency rationale: mirrors the patients and medical_records
    // migration tests — we cannot reopen an in-memory NativeDatabase
    // to roll user_version back, so we open a freshly-created v6 DB
    // (createAll has already added the two new columns to
    // vital_signs) and run the same ALTER TABLE ADD COLUMN statements
    // the v5→v6 migration would issue. They MUST raise the "duplicate
    // column" SQLite error our `_safeAddColumn` helper is designed to
    // swallow.
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    // Touch the DB to force open + onCreate.
    await db.customSelect('SELECT 1').get();

    for (final col in [
      ('row_leaf_hash', 'TEXT NULL'),
      ('corrects_vital_id', 'TEXT NULL'),
    ]) {
      Object? caught;
      try {
        await db.customStatement(
          'ALTER TABLE "vital_signs" ADD COLUMN "${col.$1}" ${col.$2}',
        );
      } catch (e) {
        caught = e;
      }
      // Guard the string-content assertion behind isNotNull — if the
      // ADD COLUMN somehow succeeds (e.g. the schema regressed) we
      // want the test to fail loudly here rather than silently pass
      // a `contains` check against the literal string "null".
      expect(
        caught,
        isNotNull,
        reason: 'ALTER ADD COLUMN ${col.$1} on a v6 vital_signs '
            'table must throw; if this passes silently the '
            'duplicate-column guard in _safeAddColumn is no longer '
            'being exercised.',
      );
      expect(
        caught.toString(),
        contains('duplicate column'),
        reason: 'ALTER ADD COLUMN ${col.$1} on a v6 vital_signs '
            'table must raise duplicate-column for _safeAddColumn to '
            'swallow.',
      );
    }

    // Drop guard: running DROP COLUMN twice on `version` (already
    // absent in v6) must raise "no such column" — the error
    // `_safeDropColumn` swallows.
    Object? caught;
    try {
      await db.customStatement(
        'ALTER TABLE "vital_signs" DROP COLUMN "version"',
      );
    } catch (e) {
      caught = e;
    }
    expect(
      caught,
      isNotNull,
      reason: 'ALTER DROP COLUMN "version" on a v6 vital_signs '
          'table must throw "no such column"; if this passes silently '
          'the guard in _safeDropColumn is no longer being exercised.',
    );
    expect(
      caught.toString().toLowerCase(),
      anyOf(contains('no such column'), contains('no column named')),
    );
  });
}
