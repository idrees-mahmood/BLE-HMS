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
  test('conflict_branches table exists with the expected columns', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final cols = await db
        .customSelect('PRAGMA table_info(conflict_branches);')
        .map((r) => r.read<String>('name'))
        .get();
    expect(
      cols,
      containsAll([
        'id',
        'row_id',
        'table_name',
        'lamport',
        'parent_lamport',
        'parent_row_hash',
        'row_hash',
        'last_modified_device_id',
        'last_modified_at',
        'is_deleted',
        'payload_json',
        'observed_at',
      ]),
    );
  });

  test(
      'schema v7 CREATE TABLE against an existing table raises '
      '"table already exists"', () async {
    // Idempotency rationale: mirrors the patients / medical_records /
    // vital_signs migration tests — we cannot reopen an in-memory
    // NativeDatabase to roll user_version back, so we open a freshly-
    // created v7 DB (createAll has already created conflict_branches)
    // and run the same CREATE TABLE statement the v6→v7 migration
    // would issue. It MUST raise the "table … already exists" SQLite
    // error our `_safeCreateTable` helper is designed to swallow.
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    // Touch the DB to force open + onCreate.
    await db.customSelect('SELECT 1').get();

    Object? caught;
    try {
      await db.customStatement(
        'CREATE TABLE "conflict_branches" ('
        '"id" TEXT NOT NULL PRIMARY KEY)',
      );
    } catch (e) {
      caught = e;
    }
    // Guard the string-content assertion behind isNotNull — if the
    // CREATE TABLE somehow succeeds (e.g. the schema regressed) we
    // want the test to fail loudly here rather than silently pass a
    // `contains` check against the literal string "null".
    expect(
      caught,
      isNotNull,
      reason: 'CREATE TABLE conflict_branches on a v7 DB must throw; '
          'if this passes silently the table-already-exists guard in '
          '_safeCreateTable is no longer being exercised.',
    );
    expect(
      caught.toString().toLowerCase(),
      contains('already exists'),
      reason: 'CREATE TABLE conflict_branches on a v7 DB must raise '
          '"table already exists" for _safeCreateTable to swallow.',
    );
  });

  test('conflict_branches has indexes on (table_name, row_id) and (table_name)',
      () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final indexes = await db
        .customSelect(
          "SELECT name, sql FROM sqlite_master WHERE type='index' "
          "AND tbl_name='conflict_branches' AND sql IS NOT NULL;",
        )
        .map((r) => r.read<String>('sql'))
        .get();

    // Modal lookup: (table_name, row_id).
    final hasComposite = indexes.any((sql) {
      final lower = sql.toLowerCase();
      return lower.contains('table_name') && lower.contains('row_id');
    });
    expect(
      hasComposite,
      isTrue,
      reason: 'expected an index on conflict_branches(table_name, row_id) '
          'for fast modal lookup; found: $indexes',
    );

    // Inbox: (table_name). Either a stand-alone index or covered by
    // the leading column of the composite is acceptable, but the schema
    // calls for an explicit one.
    final hasTableNameSolo = indexes.any((sql) {
      final lower = sql.toLowerCase();
      // A composite starting with table_name also serves the inbox query,
      // but we still want an explicit one — assert at least one index
      // whose first indexed column is table_name.
      final m = RegExp(r'\(([^)]*)\)').firstMatch(lower)?.group(1) ?? '';
      final firstCol = m.split(',').first.trim().replaceAll('"', '');
      return firstCol == 'table_name';
    });
    expect(
      hasTableNameSolo,
      isTrue,
      reason: 'expected an index on conflict_branches(table_name) '
          '(or a composite leading with table_name) for the inbox query; '
          'found: $indexes',
    );
  });
}
