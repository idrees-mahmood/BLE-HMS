import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/vital_signs_dao.dart';
import 'package:hms_offline/data/models/sync_meta.dart';

abstract interface class VitalSignRepository {
  Stream<List<VitalSign>> watchByPatient(String patientId);

  Future<VitalSign?> findById(String vitalId);

  Future<List<VitalSign>> getLastN(String patientId, int n);

  Future<void> create(VitalSignsCompanion companion);

  Future<void> update(VitalSignsCompanion companion);

  /// G-Set insert primitive — see [VitalSignsDao.insertIfAbsent].
  /// Used by `SyncEngine.processDataUpdate` (parent-match conflict handling): a vital
  /// arriving over the wire targets an absent local vital_id ⇒
  /// inserted; targets an existing one ⇒ rejected silently.
  Future<VitalSignWriteResult> insertIfAbsent(VitalSignsCompanion companion);

  Future<void> softDelete(
    String vitalId, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  });

  Future<List<VitalSign>> getModifiedAfter(DateTime since);

  Future<List<VitalSign>> getModifiedAfterLamport(int lamport);

  /// SHA-256 digest of the convergence-relevant state of every row.
  Future<String> digest();
}

extension VitalSignSyncMeta on VitalSign {
  SyncMeta toSyncMeta() => SyncMeta(
        id: vitalId,
        lamportTimestamp: lamportTimestamp,
        lastModifiedDeviceId: lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt,
        isDeleted: isDeleted,
      );
}

class VitalSignRepositoryImpl implements VitalSignRepository {
  final VitalSignsDao _dao;

  const VitalSignRepositoryImpl(this._dao);

  @override
  Stream<List<VitalSign>> watchByPatient(String patientId) =>
      _dao.watchByPatient(patientId);

  @override
  Future<VitalSign?> findById(String vitalId) => _dao.findById(vitalId);

  @override
  Future<List<VitalSign>> getLastN(String patientId, int n) =>
      _dao.getLastN(patientId, n);

  @override
  Future<void> create(VitalSignsCompanion companion) => _dao.upsert(companion);

  @override
  Future<void> update(VitalSignsCompanion companion) => _dao.upsert(companion);

  @override
  Future<VitalSignWriteResult> insertIfAbsent(VitalSignsCompanion companion) =>
      _dao.insertIfAbsent(companion);

  @override
  Future<void> softDelete(
    String vitalId, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  }) =>
      _dao.softDelete(
        vitalId,
        lastModifiedAt: lastModifiedAt,
        lamportTimestamp: lamportTimestamp,
        lastModifiedDeviceId: lastModifiedDeviceId,
      );

  @override
  Future<List<VitalSign>> getModifiedAfter(DateTime since) =>
      _dao.getModifiedAfter(since);

  @override
  Future<List<VitalSign>> getModifiedAfterLamport(int lamport) =>
      _dao.getModifiedAfterLamport(lamport);

  @override
  Future<String> digest() => _dao.digest();
}
