// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'medical_records_dao.dart';

// ignore_for_file: type=lint
mixin _$MedicalRecordsDaoMixin on DatabaseAccessor<AppDatabase> {
  $PatientsTable get patients => attachedDatabase.patients;
  $MedicalRecordsTable get medicalRecords => attachedDatabase.medicalRecords;
  MedicalRecordsDaoManager get managers => MedicalRecordsDaoManager(this);
}

class MedicalRecordsDaoManager {
  final _$MedicalRecordsDaoMixin _db;
  MedicalRecordsDaoManager(this._db);
  $$PatientsTableTableManager get patients =>
      $$PatientsTableTableManager(_db.attachedDatabase, _db.patients);
  $$MedicalRecordsTableTableManager get medicalRecords =>
      $$MedicalRecordsTableTableManager(
          _db.attachedDatabase, _db.medicalRecords);
}
