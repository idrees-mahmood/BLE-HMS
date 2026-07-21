import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/medical_records_dao.dart';
import 'package:hms_offline/data/models/sync_meta.dart';

abstract interface class MedicalRecordRepository {
  Stream<List<MedicalRecord>> watchByPatient(String patientId);

  Stream<List<MedicalRecord>> watchActiveByType(String patientId, String type);

  Future<MedicalRecord?> findById(String recordId);

  Future<void> create(MedicalRecordsCompanion companion);

  Future<void> update(MedicalRecordsCompanion companion);

  Future<void> softDelete(
    String recordId, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  });

  Future<List<MedicalRecord>> getModifiedAfter(DateTime since);

  Future<List<MedicalRecord>> getModifiedAfterLamport(int lamport);

  /// SHA-256 digest of the convergence-relevant state of every row.
  Future<String> digest();
}

extension MedicalRecordSyncMeta on MedicalRecord {
  SyncMeta toSyncMeta() => SyncMeta(
        id: recordId,
        lamportTimestamp: lamportTimestamp,
        lastModifiedDeviceId: lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt,
        isDeleted: isDeleted,
      );
}

class MedicalRecordRepositoryImpl implements MedicalRecordRepository {
  final MedicalRecordsDao _dao;

  const MedicalRecordRepositoryImpl(this._dao);

  @override
  Stream<List<MedicalRecord>> watchByPatient(String patientId) =>
      _dao.watchByPatient(patientId);

  @override
  Stream<List<MedicalRecord>> watchActiveByType(String patientId, String type) =>
      _dao.watchActiveByType(patientId, type);

  @override
  Future<MedicalRecord?> findById(String recordId) => _dao.findById(recordId);

  @override
  Future<void> create(MedicalRecordsCompanion companion) =>
      _dao.upsert(companion);

  @override
  Future<void> update(MedicalRecordsCompanion companion) =>
      _dao.upsert(companion);

  @override
  Future<void> softDelete(
    String recordId, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  }) =>
      _dao.softDelete(
        recordId,
        lastModifiedAt: lastModifiedAt,
        lamportTimestamp: lamportTimestamp,
        lastModifiedDeviceId: lastModifiedDeviceId,
      );

  @override
  Future<List<MedicalRecord>> getModifiedAfter(DateTime since) =>
      _dao.getModifiedAfter(since);

  @override
  Future<List<MedicalRecord>> getModifiedAfterLamport(int lamport) =>
      _dao.getModifiedAfterLamport(lamport);

  @override
  Future<String> digest() => _dao.digest();
}
