import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/settings/repository/staff_profile_repository.dart';

void main() {
  late AppDatabase db;
  late StaffProfileRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = StaffProfileRepositoryImpl(db.staffProfilesDao);
  });

  tearDown(() async => db.close());

  group('StaffProfileRepository', () {
    test('returns null when no profile exists', () async {
      final profile = await repo.getActiveProfile();
      expect(profile, isNull);
    });

    test('saves and retrieves a profile', () async {
      await repo.saveProfile(name: 'Dr. Amara Diallo', role: 'Doctor');
      final profile = await repo.getActiveProfile();
      expect(profile, isNotNull);
      expect(profile!.name, 'Dr. Amara Diallo');
      expect(profile.role, 'Doctor');
    });

    test('hasProfile returns false before setup', () async {
      expect(await repo.hasProfile(), isFalse);
    });

    test('hasProfile returns true after setup', () async {
      await repo.saveProfile(name: 'Nurse B', role: 'Nurse');
      expect(await repo.hasProfile(), isTrue);
    });

    test('saveProfile replaces an existing profile', () async {
      await repo.saveProfile(name: 'Old Name', role: 'Doctor');
      await repo.saveProfile(name: 'New Name', role: 'Nurse');
      final profile = await repo.getActiveProfile();
      expect(profile!.name, 'New Name');
    });
  });
}