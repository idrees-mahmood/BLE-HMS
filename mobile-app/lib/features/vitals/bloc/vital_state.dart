import 'package:equatable/equatable.dart';
import 'package:hms_offline/data/database/app_database.dart';

sealed class VitalState extends Equatable {
  const VitalState();

  @override
  List<Object?> get props => [];
}

class VitalInitial extends VitalState {
  const VitalInitial();
}

class VitalLoading extends VitalState {
  const VitalLoading();
}

class VitalLoaded extends VitalState {
  final List<VitalSign> vitals;

  const VitalLoaded(this.vitals);

  @override
  List<Object?> get props => [vitals];
}

class VitalOperationSuccess extends VitalState {
  const VitalOperationSuccess();
}

class VitalError extends VitalState {
  final String message;

  const VitalError(this.message);

  @override
  List<Object?> get props => [message];
}