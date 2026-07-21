import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/settings/repository/staff_profile_repository.dart';

sealed class OnboardingState extends Equatable {
  const OnboardingState();

  @override
  List<Object?> get props => [];
}

class OnboardingLoading extends OnboardingState {
  const OnboardingLoading();
}

class OnboardingRequired extends OnboardingState {
  const OnboardingRequired();
}

class OnboardingComplete extends OnboardingState {
  final StaffProfile profile;

  const OnboardingComplete(this.profile);

  @override
  List<Object?> get props => [profile];
}

class OnboardingCubit extends Cubit<OnboardingState> {
  final StaffProfileRepository _repo;

  OnboardingCubit(this._repo) : super(const OnboardingLoading());

  Future<void> check() async {
    final profile = await _repo.getActiveProfile();
    if (profile == null) {
      emit(const OnboardingRequired());
    } else {
      emit(OnboardingComplete(profile));
    }
  }

  Future<void> complete({required String name, required String role}) async {
    await _repo.saveProfile(name: name, role: role);
    final profile = await _repo.getActiveProfile();
    emit(OnboardingComplete(profile!));
  }
}