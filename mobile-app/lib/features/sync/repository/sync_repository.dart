import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/device_metadata_dao.dart';
import 'package:hms_offline/data/database/daos/sync_logs_dao.dart';

abstract interface class SyncRepository {
  Future<DateTime?> getLastSyncTime(String peerDeviceId);

  Future<void> logSync({
    required String peerDeviceId,
    required String direction,
    required int recordsSent,
    required int recordsReceived,
    required int conflictsResolved,
    required String status,
    String? errorDetails,
    String? metadata,
  });

  Stream<List<SyncLog>> watchRecentLogs({int limit});

  Future<void> clearLogsOlderThan(DateTime cutoff);

  Future<DeviceMetadataRow?> getDeviceMetadata();

  Future<void> initDevice({required String deviceName});

  Future<void> updateLamportClock(int clock);

  Future<void> updateLastSyncTime(DateTime time);

  /// Returns the highest Lamport this device has acknowledged from [peerDeviceId],
  /// or 0 if no prior ack is recorded. Used as the lower bound when computing
  /// outbound deltas — replaces the wall-clock-based `lastSyncTime` semantics.
  Future<int> getLastAckedLamport(String peerDeviceId);

  /// Monotonically advance the recorded ack for [peerDeviceId]. Older values
  /// are silently discarded so out-of-order ACKs can't regress the watermark.
  Future<void> updateLastAckedLamport(String peerDeviceId, int lamport);
}

class SyncRepositoryImpl implements SyncRepository {
  final SyncLogsDao _logsDao;
  final DeviceMetadataDao _metaDao;

  const SyncRepositoryImpl(this._logsDao, this._metaDao);

  @override
  Future<DateTime?> getLastSyncTime(String peerDeviceId) =>
      _logsDao.getLastSuccessfulSyncTime(peerDeviceId);

  @override
  Future<void> logSync({
    required String peerDeviceId,
    required String direction,
    required int recordsSent,
    required int recordsReceived,
    required int conflictsResolved,
    required String status,
    String? errorDetails,
    String? metadata,
  }) =>
      _logsDao.insert(
        SyncLogsCompanion.insert(
          peerDeviceId: peerDeviceId,
          syncTimestamp: DateTime.now(),
          syncDirection: direction,
          recordsSent: recordsSent,
          recordsReceived: recordsReceived,
          conflictsResolved: conflictsResolved,
          syncStatus: status,
          errorDetails: Value(errorDetails),
          metadata: Value(metadata),
        ),
      );

  @override
  Stream<List<SyncLog>> watchRecentLogs({int limit = 50}) =>
      _logsDao.watchRecent(limit: limit);

  @override
  Future<void> clearLogsOlderThan(DateTime cutoff) =>
      _logsDao.clearOlderThan(cutoff);

  @override
  Future<DeviceMetadataRow?> getDeviceMetadata() => _metaDao.getDevice();

  @override
  Future<void> initDevice({required String deviceName}) async {
    final existing = await _metaDao.getDevice();
    if (existing != null) {
      return;
    }

    await _metaDao.upsert(
      DeviceMetadataTableCompanion.insert(
        deviceId: UuidGenerator.generate(),
        deviceName: deviceName,
        deviceType: BleConstants.deviceTypeMobile,
        firstSeenAt: DateTime.now(),
      ),
    );
  }

  @override
  Future<void> updateLamportClock(int clock) async {
    final meta = await _metaDao.getDevice();
    if (meta == null) {
      return;
    }

    await _metaDao.updateLamportClock(meta.deviceId, clock);
  }

  @override
  Future<void> updateLastSyncTime(DateTime time) async {
    final meta = await _metaDao.getDevice();
    if (meta == null) {
      return;
    }

    await _metaDao.updateLastSyncTime(meta.deviceId, time);
  }

  @override
  Future<int> getLastAckedLamport(String peerDeviceId) async {
    final row = await _metaDao.getDevice();
    if (row == null) return 0;
    final map = jsonDecode(row.lastAckedLamportPerPeer) as Map<String, dynamic>;
    return (map[peerDeviceId] as int?) ?? 0;
  }

  @override
  Future<void> updateLastAckedLamport(String peerDeviceId, int lamport) async {
    final row = await _metaDao.getDevice();
    if (row == null) return;
    final map = Map<String, dynamic>.from(
      jsonDecode(row.lastAckedLamportPerPeer) as Map<String, dynamic>,
    );
    final current = (map[peerDeviceId] as int?) ?? 0;
    if (lamport <= current) return;
    map[peerDeviceId] = lamport;
    await _metaDao.updateLastAckedLamportPerPeer(jsonEncode(map));
  }
}