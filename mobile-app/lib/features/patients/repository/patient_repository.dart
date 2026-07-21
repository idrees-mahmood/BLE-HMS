import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/patients_dao.dart';
import 'package:hms_offline/data/models/sync_meta.dart';

abstract interface class PatientRepository {
  Stream<List<Patient>> watchAll();

  Stream<List<Patient>> watchByWard(String ward);

  Future<Patient?> findById(String patientId);

  Future<List<Patient>> search(String query);

  Future<void> create(PatientsCompanion companion);

  Future<void> update(PatientsCompanion companion);

  Future<void> softDelete(
    String patientId, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  });

  Future<List<Patient>> getModifiedAfter(DateTime since);

  Future<List<Patient>> getModifiedAfterLamport(int lamport);

  /// SHA-256 digest of the convergence-relevant state of every row
  /// in the patients table — see `lib/features/sync/row_digest.dart`.
  Future<String> digest();
}

extension PatientSyncMeta on Patient {
  SyncMeta toSyncMeta() => SyncMeta(
        id: patientId,
        lamportTimestamp: lamportTimestamp,
        lastModifiedDeviceId: lastModifiedDeviceId,
        lastModifiedAt: lastModifiedAt,
        isDeleted: isDeleted,
      );
}

class PatientRepositoryImpl implements PatientRepository {
  final PatientsDao _dao;

  const PatientRepositoryImpl(this._dao);

  @override
  Stream<List<Patient>> watchAll() => _dao.watchAll();

  @override
  Stream<List<Patient>> watchByWard(String ward) => _dao.watchByWard(ward);

  @override
  Future<Patient?> findById(String patientId) => _dao.findById(patientId);

  @override
  Future<List<Patient>> search(String query) => _dao.search(query);

  @override
  Future<void> create(PatientsCompanion companion) => _dao.upsert(companion);

  @override
  Future<void> update(PatientsCompanion companion) => _dao.updateFields(companion);

  @override
  Future<void> softDelete(
    String patientId, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  }) =>
      _dao.softDelete(
        patientId,
        lastModifiedAt: lastModifiedAt,
        lamportTimestamp: lamportTimestamp,
        lastModifiedDeviceId: lastModifiedDeviceId,
      );

  @override
  Future<List<Patient>> getModifiedAfter(DateTime since) =>
      _dao.getModifiedAfter(since);

  @override
  Future<List<Patient>> getModifiedAfterLamport(int lamport) =>
      _dao.getModifiedAfterLamport(lamport);

  @override
  Future<String> digest() => _dao.digest();
}
