// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'vital_signs_dao.dart';

// ignore_for_file: type=lint
mixin _$VitalSignsDaoMixin on DatabaseAccessor<AppDatabase> {
  $PatientsTable get patients => attachedDatabase.patients;
  $VitalSignsTable get vitalSigns => attachedDatabase.vitalSigns;
  VitalSignsDaoManager get managers => VitalSignsDaoManager(this);
}

class VitalSignsDaoManager {
  final _$VitalSignsDaoMixin _db;
  VitalSignsDaoManager(this._db);
  $$PatientsTableTableManager get patients =>
      $$PatientsTableTableManager(_db.attachedDatabase, _db.patients);
  $$VitalSignsTableTableManager get vitalSigns =>
      $$VitalSignsTableTableManager(_db.attachedDatabase, _db.vitalSigns);
}
