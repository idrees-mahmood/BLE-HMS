// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'staff_profiles_dao.dart';

// ignore_for_file: type=lint
mixin _$StaffProfilesDaoMixin on DatabaseAccessor<AppDatabase> {
  $StaffProfilesTable get staffProfiles => attachedDatabase.staffProfiles;
  StaffProfilesDaoManager get managers => StaffProfilesDaoManager(this);
}

class StaffProfilesDaoManager {
  final _$StaffProfilesDaoMixin _db;
  StaffProfilesDaoManager(this._db);
  $$StaffProfilesTableTableManager get staffProfiles =>
      $$StaffProfilesTableTableManager(_db.attachedDatabase, _db.staffProfiles);
}
