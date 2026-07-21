import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';

// NOTE: do NOT import `package:drift/drift.dart` here — it exports an
// `isNotNull` constant that shadows the `flutter_test` matcher of the
// same name (see migrations_conflict_branches_test.dart for rationale).
// All Drift types we need ride in on the AppDatabase facade.

void main() {
  group('schema v8 — device_metadata.show_conflict_toasts', () {
    test('column exists with the expected default after fresh createAll',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      final cols = await db
          .customSelect('PRAGMA table_info(device_metadata_table);')
          .map((r) => (
                name: r.read<String>('name'),
                defaultValue: r.readNullable<String>('dflt_value'),
              ))
          .get();
      final toastCol = cols.firstWhere((c) => c.name == 'show_conflict_toasts');
      // SQLite stores BOOL defaults as the integer literal `1` (TRUE).
      expect(
        toastCol.defaultValue,
        '1',
        reason: 'show_conflict_toasts must default to true (1)',
      );
    });

    test(
        'addColumn against a v8 DB that already has the column raises '
        '"duplicate column" — _safeAddColumn guard is exercised', () async {
      // Mirrors the migration-guard coverage: we open
      // a freshly-created DB (already at schemaVersion) and run the
      // exact DDL the v7→v8 migration would issue. The error MUST
      // contain "duplicate column" so `_safeAddColumn` swallows it on
      // a re-run (a stale `user_version` PRAGMA against a DB whose
      // DDL already has the column).
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      // Touch the DB to force open + onCreate (createAll runs).
      await db.customSelect('SELECT 1').get();

      Object? caught;
      try {
        await db.customStatement(
          'ALTER TABLE "device_metadata_table" '
          'ADD COLUMN "show_conflict_toasts" INTEGER NOT NULL DEFAULT 1',
        );
      } catch (e) {
        caught = e;
      }
      expect(
        caught,
        isNotNull,
        reason: 'ADD COLUMN show_conflict_toasts on a v8 DB must throw; '
            'if it silently succeeds the duplicate-column guard in '
            '_safeAddColumn is no longer being exercised.',
      );
      expect(
        caught.toString().toLowerCase(),
        contains('duplicate column'),
        reason: 'ADD COLUMN show_conflict_toasts on a v8 DB must raise '
            '"duplicate column" for _safeAddColumn to swallow.',
      );
    });

    test('DAO getShowConflictToasts returns true on a freshly-seeded device',
        () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await db.customStatement(
        'INSERT INTO device_metadata_table '
        '(device_id, device_name, lamport_clock, last_sync_time, device_type, '
        'first_seen_at, last_acked_lamport_per_peer) '
        "VALUES ('d1', 'Test', 0, NULL, 'phone', "
        "${DateTime.now().millisecondsSinceEpoch ~/ 1000}, '{}')",
      );

      final v = await db.deviceMetadataDao.getShowConflictToasts();
      expect(v, isTrue);
    });

    test(
        'DAO setShowConflictToasts persists and round-trips via '
        'getShowConflictToasts', () async {
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);

      await db.customStatement(
        'INSERT INTO device_metadata_table '
        '(device_id, device_name, lamport_clock, last_sync_time, device_type, '
        'first_seen_at, last_acked_lamport_per_peer) '
        "VALUES ('d1', 'Test', 0, NULL, 'phone', "
        "${DateTime.now().millisecondsSinceEpoch ~/ 1000}, '{}')",
      );

      await db.deviceMetadataDao.setShowConflictToasts(false);
      expect(await db.deviceMetadataDao.getShowConflictToasts(), isFalse);

      await db.deviceMetadataDao.setShowConflictToasts(true);
      expect(await db.deviceMetadataDao.getShowConflictToasts(), isTrue);
    });

    test('getShowConflictToasts defaults to true when no row is seeded',
        () async {
      // Defensive default — see DAO doc comment. A fresh install that
      // hasn't onboarded yet still surfaces inbound toasts.
      final db = AppDatabase.forTesting(NativeDatabase.memory());
      addTearDown(db.close);
      expect(await db.deviceMetadataDao.getShowConflictToasts(), isTrue);
    });
  });
}
