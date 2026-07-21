import 'package:equatable/equatable.dart';
import 'package:hms_offline/data/database/app_database.dart';

abstract class RecordEvent extends Equatable {
  const RecordEvent();

  @override
  List<Object?> get props => [];
}

class RecordLoadEvent extends RecordEvent {
  final String patientId;

  const RecordLoadEvent(this.patientId);

  @override
  List<Object?> get props => [patientId];
}

class RecordCreateEvent extends RecordEvent {
  final MedicalRecordsCompanion companion;

  const RecordCreateEvent(this.companion);

  @override
  List<Object?> get props => [companion];
}

class RecordUpdateEvent extends RecordEvent {
  final MedicalRecordsCompanion companion;

  const RecordUpdateEvent(this.companion);

  @override
  List<Object?> get props => [companion];
}

class RecordDeleteEvent extends RecordEvent {
  final String recordId;

  const RecordDeleteEvent(this.recordId);

  @override
  List<Object?> get props => [recordId];
}