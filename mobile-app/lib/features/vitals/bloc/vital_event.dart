import 'package:equatable/equatable.dart';
import 'package:hms_offline/data/database/app_database.dart';

abstract class VitalEvent extends Equatable {
  const VitalEvent();

  @override
  List<Object?> get props => [];
}

class VitalLoadEvent extends VitalEvent {
  final String patientId;

  const VitalLoadEvent(this.patientId);

  @override
  List<Object?> get props => [patientId];
}

class VitalCreateEvent extends VitalEvent {
  final VitalSignsCompanion companion;

  const VitalCreateEvent(this.companion);

  @override
  List<Object?> get props => [companion];
}

class VitalDeleteEvent extends VitalEvent {
  final String vitalId;

  const VitalDeleteEvent(this.vitalId);

  @override
  List<Object?> get props => [vitalId];
}