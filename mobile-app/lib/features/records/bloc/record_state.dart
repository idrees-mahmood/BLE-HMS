import 'package:equatable/equatable.dart';
import 'package:hms_offline/data/database/app_database.dart';

sealed class RecordState extends Equatable {
  const RecordState();

  @override
  List<Object?> get props => [];
}

class RecordInitial extends RecordState {
  const RecordInitial();
}

class RecordLoading extends RecordState {
  const RecordLoading();
}

class RecordLoaded extends RecordState {
  final List<MedicalRecord> records;

  const RecordLoaded(this.records);

  @override
  List<Object?> get props => [records];
}

class RecordOperationSuccess extends RecordState {
  const RecordOperationSuccess();
}

class RecordError extends RecordState {
  final String message;

  const RecordError(this.message);

  @override
  List<Object?> get props => [message];
}