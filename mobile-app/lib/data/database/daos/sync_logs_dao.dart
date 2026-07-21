import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/sync_logs_table.dart';

part 'sync_logs_dao.g.dart';

@DriftAccessor(tables: [SyncLogs])
class SyncLogsDao extends DatabaseAccessor<AppDatabase> with _$SyncLogsDaoMixin {
  SyncLogsDao(super.db);

  Stream<List<SyncLog>> watchRecent({int limit = 50}) =>
      (select(syncLogs)..orderBy([(t) => OrderingTerm.desc(t.syncTimestamp)])..limit(limit)).watch();

  Future<DateTime?> getLastSuccessfulSyncTime(String peerDeviceId) async {
    final row = await (select(syncLogs)
          ..where((t) => t.peerDeviceId.equals(peerDeviceId) & t.syncStatus.equals('success'))
          ..orderBy([(t) => OrderingTerm.desc(t.syncTimestamp)])
          ..limit(1))
        .getSingleOrNull();
    return row?.syncTimestamp;
  }

  Future<void> insert(SyncLogsCompanion companion) => into(syncLogs).insert(companion);

  Future<void> clearOlderThan(DateTime cutoff) =>
      (delete(syncLogs)..where((t) => t.syncTimestamp.isSmallerThanValue(cutoff))).go();
}