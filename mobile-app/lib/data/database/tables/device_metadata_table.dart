import 'package:drift/drift.dart';

@DataClassName('DeviceMetadataRow')
class DeviceMetadataTable extends Table {
  TextColumn get deviceId => text()();
  TextColumn get deviceName => text()();
  IntColumn get lamportClock => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastSyncTime => dateTime().nullable()();
  TextColumn get deviceType => text()();
  DateTimeColumn get firstSeenAt => dateTime()();
  TextColumn get lastAckedLamportPerPeer =>
      text().withDefault(const Constant('{}'))();

  /// conflict-notification setting — when `false`, [ConflictToastHost] skips the
  /// 4 s "Concurrent edit" SnackBar for inbound [ConflictKind.raised]
  /// events. The inbox dot and the per-row badge are unaffected.
  /// Defaults to `true` so existing installs gain the feature without
  /// having to opt in.
  BoolColumn get showConflictToasts =>
      boolean().withDefault(const Constant(true))();

  @override
  Set<Column> get primaryKey => {deviceId};
}