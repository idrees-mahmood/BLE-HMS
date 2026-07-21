import 'package:drift/drift.dart';

import '../app_database.dart';
import '../tables/staff_profiles_table.dart';

part 'staff_profiles_dao.g.dart';

@DriftAccessor(tables: [StaffProfiles])
class StaffProfilesDao extends DatabaseAccessor<AppDatabase> with _$StaffProfilesDaoMixin {
  StaffProfilesDao(super.db);

  Future<StaffProfile?> getActiveProfile() =>
      (select(staffProfiles)..where((t) => t.isActive.equals(true))).getSingleOrNull();

  Future<void> upsert(StaffProfilesCompanion companion) =>
      into(staffProfiles).insertOnConflictUpdate(companion);

  Future<void> deactivateAll() =>
      update(staffProfiles).write(const StaffProfilesCompanion(isActive: Value(false)));
}