import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/device_metadata_table.dart';

part 'device_metadata_dao.g.dart';

@DriftAccessor(tables: [DeviceMetadataTable])
class DeviceMetadataDao extends DatabaseAccessor<AppDatabase>
    with _$DeviceMetadataDaoMixin {
  DeviceMetadataDao(super.db);

  Future<DeviceMetadataRow?> getDevice() => select(deviceMetadataTable).getSingleOrNull();

  Future<void> upsert(DeviceMetadataTableCompanion companion) =>
      into(deviceMetadataTable).insertOnConflictUpdate(companion);

  /// Monotonic (MAX) write of the device Lamport clock. Two BLoC/sync paths
  /// can interleave at await points so a later call carries a STALE lower
  /// value; a plain overwrite would regress the durable clock below a Lamport
  /// already emitted on the wire. The read-modify-write runs in a transaction
  /// so Drift serialises concurrent callers — a lower write becomes a no-op.
  Future<void> updateLamportClock(String deviceId, int clock) =>
      transaction(() async {
        final row = await (select(deviceMetadataTable)
              ..where((t) => t.deviceId.equals(deviceId)))
            .getSingleOrNull();
        final stored = row?.lamportClock ?? 0;
        if (clock <= stored) return; // monotonic: never regress
        await (update(deviceMetadataTable)
              ..where((t) => t.deviceId.equals(deviceId)))
            .write(DeviceMetadataTableCompanion(lamportClock: Value(clock)));
      });

  Future<void> updateLastSyncTime(String deviceId, DateTime time) =>
      (update(deviceMetadataTable)..where((t) => t.deviceId.equals(deviceId))).write(
        DeviceMetadataTableCompanion(lastSyncTime: Value(time)),
      );

  Future<void> updateLastAckedLamportPerPeer(String json) =>
      update(deviceMetadataTable).write(
        DeviceMetadataTableCompanion(lastAckedLamportPerPeer: Value(json)),
      );

  /// Reads the user's "show inbound conflict toasts" preference.
  /// Returns `true` (the column default) when the device_metadata row
  /// has not been written yet — defensive default so a fresh-install
  /// user sees toasts before they've had a chance to onboard.
  Future<bool> getShowConflictToasts() async {
    final row = await select(deviceMetadataTable).getSingleOrNull();
    return row?.showConflictToasts ?? true;
  }

  /// Persists the user's "show inbound conflict toasts" preference.
  /// Idempotent: writes the bool to the single device_metadata row
  /// (the table is single-row by construction; see [getDevice]).
  Future<void> setShowConflictToasts(bool value) async {
    await update(deviceMetadataTable).write(
      DeviceMetadataTableCompanion(showConflictToasts: Value(value)),
    );
  }
}