import 'package:bloc_test/bloc_test.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/settings/cubit/onboarding_cubit.dart';
import 'package:hms_offline/features/settings/repository/staff_profile_repository.dart';

void main() {
  late AppDatabase db;
  late StaffProfileRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = StaffProfileRepositoryImpl(db.staffProfilesDao);
  });

  tearDown(() async => db.close());

  group('OnboardingCubit', () {
    blocTest<OnboardingCubit, OnboardingState>(
      'check emits OnboardingRequired when no profile exists',
      build: () => OnboardingCubit(repo),
      act: (cubit) => cubit.check(),
      expect: () => [isA<OnboardingRequired>()],
    );

    blocTest<OnboardingCubit, OnboardingState>(
      'check emits OnboardingComplete when profile exists',
      build: () => OnboardingCubit(repo),
      act: (cubit) async {
        await repo.saveProfile(name: 'Dr. A', role: 'Doctor');
        await cubit.check();
      },
      expect: () => [isA<OnboardingComplete>()],
    );

    blocTest<OnboardingCubit, OnboardingState>(
      'complete saves profile and emits OnboardingComplete',
      build: () => OnboardingCubit(repo),
      act: (cubit) => cubit.complete(name: 'Nurse B', role: 'Nurse'),
      expect: () => [isA<OnboardingComplete>()],
      verify: (cubit) {
        final state = cubit.state as OnboardingComplete;
        expect(state.profile.name, 'Nurse B');
        expect(state.profile.role, 'Nurse');
      },
    );
  });
}