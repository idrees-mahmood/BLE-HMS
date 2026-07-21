import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/staff_profiles_dao.dart';

abstract interface class StaffProfileRepository {
  Future<StaffProfile?> getActiveProfile();

  Future<bool> hasProfile();

  Future<void> saveProfile({required String name, required String role});
}

class StaffProfileRepositoryImpl implements StaffProfileRepository {
  final StaffProfilesDao _dao;

  const StaffProfileRepositoryImpl(this._dao);

  @override
  Future<StaffProfile?> getActiveProfile() => _dao.getActiveProfile();

  @override
  Future<bool> hasProfile() async => (await _dao.getActiveProfile()) != null;

  @override
  Future<void> saveProfile({required String name, required String role}) async {
    await _dao.deactivateAll();
    await _dao.upsert(
      StaffProfilesCompanion.insert(
        staffId: UuidGenerator.generate(),
        name: name,
        role: role,
        createdAt: DateTime.now(),
      ),
    );
  }
}