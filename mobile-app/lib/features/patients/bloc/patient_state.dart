import 'package:equatable/equatable.dart';
import 'package:hms_offline/data/database/app_database.dart';

sealed class PatientState extends Equatable {
  const PatientState();

  @override
  List<Object?> get props => [];
}

class PatientInitial extends PatientState {
  const PatientInitial();
}

class PatientLoading extends PatientState {
  const PatientLoading();
}

class PatientLoaded extends PatientState {
  final List<Patient> patients;
  final String searchQuery;
  final String? wardFilter;

  const PatientLoaded({
    required this.patients,
    this.searchQuery = '',
    this.wardFilter,
  });

  @override
  List<Object?> get props => [patients, searchQuery, wardFilter];

  PatientLoaded copyWith({
    List<Patient>? patients,
    String? searchQuery,
    String? wardFilter,
    bool clearWardFilter = false,
  }) {
    return PatientLoaded(
      patients: patients ?? this.patients,
      searchQuery: searchQuery ?? this.searchQuery,
      wardFilter: clearWardFilter ? null : (wardFilter ?? this.wardFilter),
    );
  }
}

class PatientError extends PatientState {
  final String message;

  const PatientError(this.message);

  @override
  List<Object?> get props => [message];
}

class PatientOperationSuccess extends PatientState {
  final String message;

  const PatientOperationSuccess(this.message);

  @override
  List<Object?> get props => [message];
}