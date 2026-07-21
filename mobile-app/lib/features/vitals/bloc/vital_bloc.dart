import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

import 'vital_event.dart';
import 'vital_state.dart';

class VitalBloc extends Bloc<VitalEvent, VitalState> {
  final VitalSignRepository _repo;
  final LamportClockService _clock;
  final String _deviceId;
  final String _staffName;
  StreamSubscription<List<VitalSign>>? _sub;

  VitalBloc({
    required VitalSignRepository repository,
    required LamportClockService clock,
    required String deviceId,
    required String staffName,
  })  : _repo = repository,
        _clock = clock,
        _deviceId = deviceId,
        _staffName = staffName,
        super(const VitalInitial()) {
    on<VitalLoadEvent>(_onLoad);
    on<VitalCreateEvent>(_onCreate);
    on<VitalDeleteEvent>(_onDelete);
    on<_VitalStreamUpdatedEvent>(_onStreamUpdated);
    on<_VitalStreamErrorEvent>(_onStreamError);
  }

  Future<void> _onLoad(VitalLoadEvent event, Emitter<VitalState> emit) async {
    emit(const VitalLoading());
    await _sub?.cancel();
    _sub = _repo.watchByPatient(event.patientId).listen(
          (vitals) => add(_VitalStreamUpdatedEvent(vitals)),
          onError: (e, _) => add(_VitalStreamErrorEvent(e.toString())),
        );
  }

  void _onStreamUpdated(
    _VitalStreamUpdatedEvent event,
    Emitter<VitalState> emit,
  ) {
    emit(VitalLoaded(event.vitals));
  }

  void _onStreamError(
    _VitalStreamErrorEvent event,
    Emitter<VitalState> emit,
  ) {
    emit(VitalError(event.message));
  }

  Future<void> _onCreate(
    VitalCreateEvent event,
    Emitter<VitalState> emit,
  ) async {
    try {
      final lamport = _clock.tick();
      final vitalId = UuidGenerator.generate();
      debugPrint('[VITAL] create id=$vitalId lamport=$lamport '
          '(clock now ${_clock.current})');
      final companion = event.companion.copyWith(
        vitalId: Value(vitalId),
        lamportTimestamp: Value(lamport),
        originDeviceId: Value(_deviceId),
        lastModifiedDeviceId: Value(_deviceId),
        lastModifiedAt: Value(DateTime.now()),
        // `version` was dropped from vital_signs in schema v6
        // Vital signs are immutable G-Set entries.
        measuredBy: Value(_staffName),
      );

      await _clock.persist();
      await _repo.create(companion);
      emit(const VitalOperationSuccess());
    } catch (e) {
      emit(VitalError(e.toString()));
    }
  }

  Future<void> _onDelete(
    VitalDeleteEvent event,
    Emitter<VitalState> emit,
  ) async {
    try {
      final ts = _clock.tick();
      debugPrint('[VITAL] delete id=${event.vitalId} lamport=$ts '
          '(clock now ${_clock.current})');
      await _clock.persist();
      await _repo.softDelete(
        event.vitalId,
        lastModifiedAt: DateTime.now(),
        lamportTimestamp: ts,
        lastModifiedDeviceId: _deviceId,
      );
      emit(const VitalOperationSuccess());
    } catch (e) {
      emit(VitalError(e.toString()));
    }
  }

  @override
  Future<void> close() async {
    await _sub?.cancel();
    return super.close();
  }
}

class _VitalStreamUpdatedEvent extends VitalEvent {
  final List<VitalSign> vitals;

  const _VitalStreamUpdatedEvent(this.vitals);

  @override
  List<Object?> get props => [vitals];
}

class _VitalStreamErrorEvent extends VitalEvent {
  final String message;

  const _VitalStreamErrorEvent(this.message);

  @override
  List<Object?> get props => [message];
}
