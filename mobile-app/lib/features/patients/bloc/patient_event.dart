import 'package:equatable/equatable.dart';
import 'package:hms_offline/data/database/app_database.dart';

abstract class PatientEvent extends Equatable {
  const PatientEvent();

  @override
  List<Object?> get props => [];
}

class PatientLoadEvent extends PatientEvent {
  const PatientLoadEvent();
}

class PatientSearchEvent extends PatientEvent {
  final String query;

  const PatientSearchEvent(this.query);

  @override
  List<Object?> get props => [query];
}

class PatientFilterByWardEvent extends PatientEvent {
  final String? ward;

  const PatientFilterByWardEvent(this.ward);

  @override
  List<Object?> get props => [ward];
}

class PatientCreateEvent extends PatientEvent {
  final PatientsCompanion companion;

  const PatientCreateEvent(this.companion);

  @override
  List<Object?> get props => [companion];
}

class PatientUpdateEvent extends PatientEvent {
  final PatientsCompanion companion;

  const PatientUpdateEvent(this.companion);

  @override
  List<Object?> get props => [companion];
}

class PatientDeleteEvent extends PatientEvent {
  final String patientId;

  const PatientDeleteEvent(this.patientId);

  @override
  List<Object?> get props => [patientId];
}