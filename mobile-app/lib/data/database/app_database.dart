import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'daos/conflict_branches_dao.dart';
import 'daos/device_metadata_dao.dart';
import 'daos/medical_records_dao.dart';
import 'daos/message_queue_dao.dart';
import 'daos/patients_dao.dart';
import 'daos/staff_profiles_dao.dart';
import 'daos/sync_logs_dao.dart';
import 'daos/vital_signs_dao.dart';
import 'tables/conflict_branches_table.dart';
import 'tables/device_metadata_table.dart';
import 'tables/medical_records_table.dart';
import 'tables/message_queue_table.dart';
import 'tables/patients_table.dart';
import 'tables/staff_profiles_table.dart';
import 'tables/sync_logs_table.dart';
import 'tables/vital_signs_table.dart';

part 'app_database.g.dart';

@DriftDatabase(
  tables: [
    Patients,
    MedicalRecords,
    VitalSigns,
    DeviceMetadataTable,
    SyncLogs,
    MessageQueue,
    StaffProfiles,
    ConflictBranches,
  ],
  daos: [
    PatientsDao,
    MedicalRecordsDao,
    VitalSignsDao,
    DeviceMetadataDao,
    SyncLogsDao,
    MessageQueueDao,
    StaffProfilesDao,
    ConflictBranchesDao,
  ],
)
class AppDatabase extends _$AppDatabase {
  AppDatabase() : super(_openConnection());

  AppDatabase.forTesting(super.executor);

  @override
  int get schemaVersion => 9;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          if (from < 2) {
            await _safeAddColumn(
              m,
              deviceMetadataTable,
              deviceMetadataTable.lastAckedLamportPerPeer,
            );
          }
          if (from < 3) {
            await _safeAddColumn(m, syncLogs, syncLogs.metadata);
          }
          if (from < 4) {
            // patients — parent-match conflict-resilience columns.
            await _safeAddColumn(m, patients, patients.parentLamport);
            await _safeAddColumn(m, patients, patients.parentRowHash);
            await _safeAddColumn(m, patients, patients.rowLeafHash);
            await _safeAddColumn(m, patients, patients.conflictPending);
            await _safeDropColumn(m, 'patients', 'version');
          }
          if (from < 5) {
            // medical_records — same conflict-resilience columns as
            // patients gained in v4. A fresh install that
            // hops 0 → 5 hits both the `from < 4` and `from < 5`
            // branches sequentially, so patients is migrated first
            // and medical_records second.
            await _safeAddColumn(
              m,
              medicalRecords,
              medicalRecords.parentLamport,
            );
            await _safeAddColumn(
              m,
              medicalRecords,
              medicalRecords.parentRowHash,
            );
            await _safeAddColumn(
              m,
              medicalRecords,
              medicalRecords.rowLeafHash,
            );
            await _safeAddColumn(
              m,
              medicalRecords,
              medicalRecords.conflictPending,
            );
            await _safeDropColumn(m, 'medical_records', 'version');
          }
          if (from < 6) {
            // vital_signs — append-only G-Set table. Unlike patients
            // and medical_records, vitals get NO `parent_*` columns
            // and NO `conflict_pending` flag: rows are immutable
            // once written so concurrent edits cannot conflict by
            // construction. We add only the Merkle leaf cache and
            // the self-referential `corrects_vital_id` FK that
            // supports G-Set corrections. `version`
            // drops here as it did for the other two tables.
            await _safeAddColumn(m, vitalSigns, vitalSigns.rowLeafHash);
            await _safeAddColumn(m, vitalSigns, vitalSigns.correctsVitalId);
            await _safeDropColumn(m, 'vital_signs', 'version');
          }
          if (from < 7) {
            // conflict_branches — conflict-branch schema migration. New table holding
            // unresolved branches awaiting user resolution.
            // Created via `_safeCreateTable` so a re-run of the
            // migration (or a fresh install hopping past v7) is
            // idempotent. The composite + table-only indexes
            // accompany the table because Drift's `createTable`
            // creates indexes declared in the table definition only
            // for an `onCreate` path, not when invoked from
            // `onUpgrade`.
            await _safeCreateTable(m, conflictBranches);
            await _safeCreateIndex(
              m,
              'idx_conflict_branches_table_row',
              'CREATE INDEX IF NOT EXISTS '
                  '"idx_conflict_branches_table_row" '
                  'ON "conflict_branches" ("table_name", "row_id")',
            );
            await _safeCreateIndex(
              m,
              'idx_conflict_branches_table',
              'CREATE INDEX IF NOT EXISTS '
                  '"idx_conflict_branches_table" '
                  'ON "conflict_branches" ("table_name")',
            );
          }
          if (from < 8) {
            // device_metadata — conflict-notification setting. Adds the
            // `show_conflict_toasts` boolean (default true) consumed by
            // [ConflictToastHost] to suppress inbound 4 s "Concurrent
            // edit" SnackBars when the user opts out. Idempotent
            // wrapper handles re-runs the same way as v4 / v5 / v6.
            await _safeAddColumn(
              m,
              deviceMetadataTable,
              deviceMetadataTable.showConflictToasts,
            );
          }
          if (from < 9) {
            // synced_at — device-local first-sync-arrival wall-clock on the
            // three clinical tables, for manual convergence measurement.
            // Nullable (null = created locally, never received), excluded
            // from every content/leaf hash, so adding it cannot change any
            // row's Merkle leaf or manufacture divergence. Idempotent
            // wrapper handles re-runs the same way as v4–v8.
            await _safeAddColumn(m, patients, patients.syncedAt);
            await _safeAddColumn(m, medicalRecords, medicalRecords.syncedAt);
            await _safeAddColumn(m, vitalSigns, vitalSigns.syncedAt);
          }
        },
        beforeOpen: (details) async {
          // Indexes on conflict_branches are not part of the Drift
          // table definition (Drift's index DSL is limited), so they
          // would otherwise be missed by `createAll` on a fresh
          // install. Creating them here with `IF NOT EXISTS` makes
          // both fresh-install and upgrade paths converge on the
          // same final schema.
          await _safeCreateIndex(
            Migrator(this),
            'idx_conflict_branches_table_row',
            'CREATE INDEX IF NOT EXISTS '
                '"idx_conflict_branches_table_row" '
                'ON "conflict_branches" ("table_name", "row_id")',
          );
          await _safeCreateIndex(
            Migrator(this),
            'idx_conflict_branches_table',
            'CREATE INDEX IF NOT EXISTS '
                '"idx_conflict_branches_table" '
                'ON "conflict_branches" ("table_name")',
          );
        },
      );
}

/// Idempotent variant of [Migrator.addColumn]. Swallows the
/// "duplicate column name" SQLite error so a re-run of the migration
/// (or a stale `user_version` PRAGMA against a DB whose DDL already
/// has the column — common when the table definition was added in one
/// dev build but [AppDatabase.schemaVersion] was bumped in another)
/// completes successfully and lets `user_version` advance.
///
/// We match on the error *message* rather than `on SqliteException`
/// because [NativeDatabase.createInBackground] runs SQLite in a
/// separate isolate; the original `SqliteException` is serialised
/// across the isolate boundary and re-thrown as a remote exception
/// type that doesn't match `on SqliteException`. The message text is
/// preserved end-to-end, so a string check is the only reliable
/// classifier.
///
/// Any error whose message doesn't contain "duplicate column" is
/// rethrown unchanged.
Future<void> _safeAddColumn(
  Migrator m,
  TableInfo table,
  GeneratedColumn column,
) async {
  try {
    await m.addColumn(table, column);
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('duplicate column')) {
      debugPrint('[DB] migration: column on ${table.actualTableName} '
          'already exists, skipping addColumn ($e)');
      return;
    }
    rethrow;
  }
}

/// Idempotent variant of `ALTER TABLE … DROP COLUMN`. This app bundles
/// `sqlite3_flutter_libs` ≥ 3.45, so DROP COLUMN is always available
/// — the guard exists purely to make repeated migration runs idempotent.
/// Running DROP COLUMN against an already-dropped column raises "no such
/// column" (or "no column named …"); we swallow that exact case so a
/// re-run completes successfully and lets `user_version` advance.
///
/// We catch by message text — the same pattern as [_safeAddColumn]: the isolate boundary in
/// [NativeDatabase.createInBackground] re-throws SQLite exceptions as a
/// generic remote type, so `on SqliteException` does not match).
///
/// Takes `table` and `column` as raw strings because the column's
/// `GeneratedColumn` no longer exists on the Drift table class after
/// it's removed from the schema definition — there's no typed reference
/// to pass.
Future<void> _safeDropColumn(
  Migrator m,
  String table,
  String column,
) async {
  try {
    await m.database.customStatement(
      'ALTER TABLE "$table" DROP COLUMN "$column"',
    );
  } catch (e) {
    final msg = e.toString().toLowerCase();
    final ok =
        msg.contains('no such column') || msg.contains('no column named');
    if (ok) {
      debugPrint('[DB] migration: column $column on $table already absent, '
          'skipping dropColumn ($e)');
      return;
    }
    rethrow;
  }
}

/// Idempotent variant of [Migrator.createTable]. Swallows the
/// "table … already exists" SQLite error so a re-run of the migration
/// (or a stale `user_version` PRAGMA against a DB whose DDL already
/// has the table) completes successfully and lets `user_version`
/// advance.
///
/// We match on the error *message* rather than `on SqliteException`
/// for the same reason as [_safeAddColumn] / [_safeDropColumn]: the
/// isolate boundary in [NativeDatabase.createInBackground] re-throws
/// SQLite exceptions as a generic remote type, so `on SqliteException`
/// does not match. The message text is preserved end-to-end, so a
/// string check is the only reliable classifier.
Future<void> _safeCreateTable(Migrator m, TableInfo table) async {
  try {
    await m.createTable(table);
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('already exists')) {
      debugPrint(
        '[DB] migration: table ${table.actualTableName} already exists, '
        'skipping createTable ($e)',
      );
      return;
    }
    rethrow;
  }
}

/// Idempotent variant of `CREATE INDEX`. The statement is expected to
/// be `CREATE INDEX IF NOT EXISTS …` already; this helper just adds
/// the same defensive "already exists" guard the other helpers use,
/// in case some SQLite build still raises on the redundant call.
Future<void> _safeCreateIndex(
  Migrator m,
  String name,
  String sql,
) async {
  try {
    await m.database.customStatement(sql);
  } catch (e) {
    final msg = e.toString().toLowerCase();
    if (msg.contains('already exists')) {
      debugPrint(
        '[DB] migration: index $name already exists, skipping ($e)',
      );
      return;
    }
    rethrow;
  }
}

LazyDatabase _openConnection() {
  return LazyDatabase(() async {
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, 'hms.db'));

    // If the file exists but is corrupt from a previous crashed write,
    // delete it so the next launch can start fresh rather than the app
    // repeatedly crashing in native sqlite3 code.
    if (await file.exists()) {
      try {
        // Attempt to open and read a trivial query to verify integrity.
        final probe = NativeDatabase(file);
        await probe.ensureOpen(_VerifyProbe());
        await probe.close();
      } catch (e) {
        // Either the header is bad or sqlite3 can't open it. Nuke it.
        // User data is lost, but the alternative is a permanently
        // unbootable app.
        try {
          await file.delete();
        } catch (_) {}
        // Also delete the journal/WAL files if they exist.
        final journal = File('${file.path}-journal');
        final wal = File('${file.path}-wal');
        final shm = File('${file.path}-shm');
        for (final f in [journal, wal, shm]) {
          try {
            if (await f.exists()) await f.delete();
          } catch (_) {}
        }
      }
    }

    return NativeDatabase.createInBackground(file);
  });
}

/// Minimal dummy user for the integrity probe — the `ensureOpen` call
/// just needs a [QueryExecutorUser] to interact with, we don't care
/// about the schema version.
class _VerifyProbe extends QueryExecutorUser {
  @override
  int get schemaVersion => 1;

  @override
  Future<void> beforeOpen(
    QueryExecutor executor,
    OpeningDetails details,
  ) async {
    // No-op — just verifying that the DB file can be opened at all.
  }
}
