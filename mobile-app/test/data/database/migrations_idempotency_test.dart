import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';

void main() {
  test('patients gains parent_lamport, parent_row_hash, row_leaf_hash, '
      'conflict_pending and loses version', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final cols = await db
        .customSelect('PRAGMA table_info(patients);')
        .map((r) => r.read<String>('name'))
        .get();
    expect(cols, contains('parent_lamport'));
    expect(cols, contains('parent_row_hash'));
    expect(cols, contains('row_leaf_hash'));
    expect(cols, contains('conflict_pending'));
    expect(cols, isNot(contains('version')));
  });

  test('schema v4 ADD COLUMN against existing columns raises duplicate-column',
      () async {
    // Idempotency rationale (mirrors `migration_v1_to_v2_test.dart`):
    // in-memory NativeDatabase instances cannot literally be reopened, so
    // we can't roll user_version back and force the migration to re-run
    // in-process. Instead we open a freshly-created v4 DB (createAll has
    // already added the four new columns) and run the same ALTER TABLE
    // ADD COLUMN statements the v3→v4 migration would issue. They MUST
    // raise the "duplicate column" SQLite error our `_safeAddColumn`
    // helper is designed to swallow.
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    // Touch the DB to force open + onCreate.
    await db.customSelect('SELECT 1').get();

    for (final col in [
      ('parent_lamport', 'INTEGER NULL'),
      ('parent_row_hash', "TEXT NULL"),
      ('row_leaf_hash', 'TEXT NULL'),
      ('conflict_pending', 'INTEGER NOT NULL DEFAULT 0'),
    ]) {
      Object? caught;
      try {
        await db.customStatement(
          'ALTER TABLE "patients" ADD COLUMN "${col.$1}" ${col.$2}',
        );
      } catch (e) {
        caught = e;
      }
      expect(
        caught,
        isNotNull,
        reason: 'ALTER ADD COLUMN ${col.$1} on a v4 patients table must '
            'throw; if this passes silently the duplicate-column guard '
            'in _safeAddColumn is no longer being exercised.',
      );
      expect(
        caught.toString(),
        contains('duplicate column'),
        reason: 'ALTER ADD COLUMN ${col.$1} on a v4 patients table must '
            'raise duplicate-column for _safeAddColumn to swallow.',
      );
    }

    // Drop guard: running DROP COLUMN twice on `version` (already absent
    // in v4) must raise "no such column" — the error `_safeDropColumn`
    // swallows.
    Object? caught;
    try {
      await db.customStatement('ALTER TABLE "patients" DROP COLUMN "version"');
    } catch (e) {
      caught = e;
    }
    expect(
      caught,
      isNotNull,
      reason: 'ALTER DROP COLUMN "version" on a v4 patients table must '
          'throw "no such column"; if this passes silently the guard '
          'in _safeDropColumn is no longer being exercised.',
    );
    expect(
      caught.toString().toLowerCase(),
      anyOf(contains('no such column'), contains('no column named')),
    );
  });
}
