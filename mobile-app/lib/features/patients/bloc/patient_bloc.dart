import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

import 'patient_event.dart';
import 'patient_state.dart';

class PatientBloc extends Bloc<PatientEvent, PatientState> {
  final PatientRepository _repo;
  final LamportClockService _clock;
  final String _deviceId;
  final String _staffName;
  final String _staffRole;
  StreamSubscription<List<Patient>>? _patientSubscription;

  PatientBloc({
    required PatientRepository repository,
    required LamportClockService clock,
    required String deviceId,
    required String staffName,
    required String staffRole,
  })  : _repo = repository,
        _clock = clock,
        _deviceId = deviceId,
        _staffName = staffName,
        _staffRole = staffRole,
        super(const PatientInitial()) {
    on<PatientLoadEvent>(_onLoad);
    on<PatientSearchEvent>(_onSearch);
    on<PatientFilterByWardEvent>(_onFilterByWard);
    on<PatientCreateEvent>(_onCreate);
    on<PatientUpdateEvent>(_onUpdate);
    on<PatientDeleteEvent>(_onDelete);
    on<_PatientStreamUpdatedEvent>(_onStreamUpdated);
    on<_PatientStreamErrorEvent>(_onStreamError);
  }

  Future<void> _onLoad(
    PatientLoadEvent event,
    Emitter<PatientState> emit,
  ) async {
    emit(const PatientLoading());
    await _patientSubscription?.cancel();
    _patientSubscription = _repo.watchAll().listen(
          (patients) => add(_PatientStreamUpdatedEvent(patients)),
          onError: (e, _) => add(_PatientStreamErrorEvent(e.toString())),
        );
  }

  void _onStreamUpdated(
    _PatientStreamUpdatedEvent event,
    Emitter<PatientState> emit,
  ) {
    emit(PatientLoaded(patients: event.patients));
  }

  void _onStreamError(
    _PatientStreamErrorEvent event,
    Emitter<PatientState> emit,
  ) {
    emit(PatientError(event.message));
  }

  Future<void> _onSearch(
    PatientSearchEvent event,
    Emitter<PatientState> emit,
  ) async {
    if (event.query.isEmpty) {
      add(const PatientLoadEvent());
      return;
    }

    emit(const PatientLoading());
    final results = await _repo.search(event.query);
    emit(PatientLoaded(patients: results, searchQuery: event.query));
  }

  Future<void> _onFilterByWard(
    PatientFilterByWardEvent event,
    Emitter<PatientState> emit,
  ) async {
    if (event.ward == null) {
      add(const PatientLoadEvent());
      return;
    }

    emit(const PatientLoading());
    final patients = await _repo.watchByWard(event.ward!).first;
    emit(PatientLoaded(patients: patients, wardFilter: event.ward));
  }

  Future<void> _onCreate(
    PatientCreateEvent event,
    Emitter<PatientState> emit,
  ) async {
    try {
      final now = DateTime.now();
      final creatorLabel = 'Created by $_staffName ($_staffRole)';
      final lamport = _clock.tick();
      final patientId = UuidGenerator.generate();
      debugPrint('[PATIENT] create id=$patientId lamport=$lamport '
          '(clock now ${_clock.current})');
      final companion = event.companion.copyWith(
        patientId: Value(patientId),
        lamportTimestamp: Value(lamport),
        originDeviceId: Value(_deviceId),
        lastModifiedDeviceId: Value(_deviceId),
        lastModifiedAt: Value(now),
        registrationDate: Value(now),
        admissionNotes: event.companion.admissionNotes.present
            ? event.companion.admissionNotes
            : Value(creatorLabel),
      );

      await _clock.persist();
      await _repo.create(companion);
      emit(const PatientOperationSuccess('Patient created'));
      add(const PatientLoadEvent());
    } catch (e) {
      emit(PatientError(e.toString()));
    }
  }

  Future<void> _onUpdate(
    PatientUpdateEvent event,
    Emitter<PatientState> emit,
  ) async {
    try {
      final lamport = _clock.tick();
      debugPrint('[PATIENT] update id=${event.companion.patientId.value} '
          'lamport=$lamport (clock now ${_clock.current})');
      final companion = event.companion.copyWith(
        lamportTimestamp: Value(lamport),
        lastModifiedDeviceId: Value(_deviceId),
        lastModifiedAt: Value(DateTime.now()),
      );

      await _clock.persist();
      await _repo.update(companion);
      emit(const PatientOperationSuccess('Patient updated'));
      add(const PatientLoadEvent());
    } catch (e) {
      emit(PatientError(e.toString()));
    }
  }

  Future<void> _onDelete(
    PatientDeleteEvent event,
    Emitter<PatientState> emit,
  ) async {
    try {
      final ts = _clock.tick();
      debugPrint('[PATIENT] delete id=${event.patientId} lamport=$ts '
          '(clock now ${_clock.current})');
      await _clock.persist();
      await _repo.softDelete(
        event.patientId,
        lastModifiedAt: DateTime.now(),
        lamportTimestamp: ts,
        lastModifiedDeviceId: _deviceId,
      );
      emit(const PatientOperationSuccess('Patient removed'));
      add(const PatientLoadEvent());
    } catch (e) {
      emit(PatientError(e.toString()));
    }
  }

  @override
  Future<void> close() async {
    await _patientSubscription?.cancel();
    return super.close();
  }
}

class _PatientStreamUpdatedEvent extends PatientEvent {
  final List<Patient> patients;

  const _PatientStreamUpdatedEvent(this.patients);

  @override
  List<Object?> get props => [patients];
}

class _PatientStreamErrorEvent extends PatientEvent {
  final String message;

  const _PatientStreamErrorEvent(this.message);

  @override
  List<Object?> get props => [message];
}
