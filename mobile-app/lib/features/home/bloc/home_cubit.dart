import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/sync/bloc/sync_state.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';

class HomeStats extends Equatable {
  final int patientCount;
  final int peerCount;
  final DateTime? lastSyncTime;
  final bool bleActive;

  const HomeStats({
    this.patientCount = 0,
    this.peerCount = 0,
    this.lastSyncTime,
    this.bleActive = false,
  });

  @override
  List<Object?> get props => [patientCount, peerCount, lastSyncTime, bleActive];

  HomeStats copyWith({
    int? patientCount,
    int? peerCount,
    DateTime? lastSyncTime,
    bool? bleActive,
  }) {
    return HomeStats(
      patientCount: patientCount ?? this.patientCount,
      peerCount: peerCount ?? this.peerCount,
      lastSyncTime: lastSyncTime ?? this.lastSyncTime,
      bleActive: bleActive ?? this.bleActive,
    );
  }
}

class HomeCubit extends Cubit<HomeStats> {
  final PatientRepository _patientRepo;
  final SyncRepository _syncRepo;
  StreamSubscription<List<Patient>>? _patientSub;

  HomeCubit({
    required PatientRepository patientRepo,
    required SyncRepository syncRepo,
  })  : _patientRepo = patientRepo,
        _syncRepo = syncRepo,
        super(const HomeStats()) {
    _init();
  }

  void _init() {
    _patientSub = _patientRepo.watchAll().listen((patients) {
      emit(state.copyWith(patientCount: patients.length));
    });
  }

  void updateFromSyncState(SyncState syncState) {
    final isActive = syncState is! SyncIdle;
    final peerCount =
        syncState is SyncScanning ? syncState.discoveredPeers.length : 0;
    emit(state.copyWith(bleActive: isActive, peerCount: peerCount));
  }

  Future<void> refreshLastSync() async {
    final meta = await _syncRepo.getDeviceMetadata();
    if (meta?.lastSyncTime != null) {
      emit(state.copyWith(lastSyncTime: meta!.lastSyncTime));
    }
  }

  @override
  Future<void> close() async {
    await _patientSub?.cancel();
    return super.close();
  }
}