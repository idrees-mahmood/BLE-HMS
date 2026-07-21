import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

import 'record_event.dart';
import 'record_state.dart';

class RecordBloc extends Bloc<RecordEvent, RecordState> {
  final MedicalRecordRepository _repo;
  final LamportClockService _clock;
  final String _deviceId;
  final String _staffName;
  final String _staffRole;
  StreamSubscription<List<MedicalRecord>>? _sub;

  RecordBloc({
    required MedicalRecordRepository repository,
    required LamportClockService clock,
    required String deviceId,
    required String staffName,
    required String staffRole,
  })  : _repo = repository,
        _clock = clock,
        _deviceId = deviceId,
        _staffName = staffName,
        _staffRole = staffRole,
        super(const RecordInitial()) {
    on<RecordLoadEvent>(_onLoad);
    on<RecordCreateEvent>(_onCreate);
    on<RecordUpdateEvent>(_onUpdate);
    on<RecordDeleteEvent>(_onDelete);
    on<_RecordStreamUpdatedEvent>(_onStreamUpdated);
    on<_RecordStreamErrorEvent>(_onStreamError);
  }

  Future<void> _onLoad(RecordLoadEvent event, Emitter<RecordState> emit) async {
    emit(const RecordLoading());
    await _sub?.cancel();
    _sub = _repo.watchByPatient(event.patientId).listen(
          (records) => add(_RecordStreamUpdatedEvent(records)),
          onError: (e, _) => add(_RecordStreamErrorEvent(e.toString())),
        );
  }

  void _onStreamUpdated(
    _RecordStreamUpdatedEvent event,
    Emitter<RecordState> emit,
  ) {
    emit(RecordLoaded(event.records));
  }

  void _onStreamError(
    _RecordStreamErrorEvent event,
    Emitter<RecordState> emit,
  ) {
    emit(RecordError(event.message));
  }

  Future<void> _onCreate(
    RecordCreateEvent event,
    Emitter<RecordState> emit,
  ) async {
    try {
      final lamport = _clock.tick();
      final recordId = UuidGenerator.generate();
      debugPrint('[RECORD] create id=$recordId lamport=$lamport '
          '(clock now ${_clock.current})');
      final companion = event.companion.copyWith(
        recordId: Value(recordId),
        recordedBy: Value(_staffName),
        recordedByRole: Value(_staffRole),
        recordDate: Value(DateTime.now()),
        lamportTimestamp: Value(lamport),
        originDeviceId: Value(_deviceId),
        lastModifiedDeviceId: Value(_deviceId),
        lastModifiedAt: Value(DateTime.now()),
        // `version` dropped from medical_records in schema v5 — see
        // medical-record parent matching.
      );

      await _clock.persist();
      await _repo.create(companion);
      emit(const RecordOperationSuccess());
    } catch (e) {
      emit(RecordError(e.toString()));
    }
  }

  Future<void> _onUpdate(
    RecordUpdateEvent event,
    Emitter<RecordState> emit,
  ) async {
    try {
      final lamport = _clock.tick();
      debugPrint('[RECORD] update id=${event.companion.recordId.value} '
          'lamport=$lamport (clock now ${_clock.current})');
      final companion = event.companion.copyWith(
        lamportTimestamp: Value(lamport),
        lastModifiedDeviceId: Value(_deviceId),
        lastModifiedAt: Value(DateTime.now()),
      );

      await _clock.persist();
      await _repo.update(companion);
      emit(const RecordOperationSuccess());
    } catch (e) {
      emit(RecordError(e.toString()));
    }
  }

  Future<void> _onDelete(
    RecordDeleteEvent event,
    Emitter<RecordState> emit,
  ) async {
    try {
      final ts = _clock.tick();
      debugPrint('[RECORD] delete id=${event.recordId} lamport=$ts '
          '(clock now ${_clock.current})');
      await _clock.persist();
      await _repo.softDelete(
        event.recordId,
        lastModifiedAt: DateTime.now(),
        lamportTimestamp: ts,
        lastModifiedDeviceId: _deviceId,
      );
      emit(const RecordOperationSuccess());
    } catch (e) {
      emit(RecordError(e.toString()));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}

class _RecordStreamUpdatedEvent extends RecordEvent {
  final List<MedicalRecord> records;

  const _RecordStreamUpdatedEvent(this.records);

  @override
  List<Object?> get props => [records];
}

class _RecordStreamErrorEvent extends RecordEvent {
  final String message;

  const _RecordStreamErrorEvent(this.message);

  @override
  List<Object?> get props => [message];
}
