import 'package:drift/drift.dart';

@DataClassName('SyncLog')
class SyncLogs extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get peerDeviceId => text()();
  DateTimeColumn get syncTimestamp => dateTime()();
  TextColumn get syncDirection => text()();
  IntColumn get recordsSent => integer()();
  IntColumn get recordsReceived => integer()();
  IntColumn get conflictsResolved => integer()();
  TextColumn get syncStatus => text()();
  TextColumn get errorDetails => text().nullable()();

  /// JSON-encoded list of [ConflictEvent]s captured during this sync.
  /// Drives the diff sheet on the sync-history view. Nullable for
  /// backward compatibility with rows written before schema v3.
  TextColumn get metadata => text().nullable()();
}