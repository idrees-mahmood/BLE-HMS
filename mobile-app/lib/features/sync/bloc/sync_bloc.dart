import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';

import 'sync_event.dart';
import 'sync_state.dart';

/// UI-state bloc for sync screens. **Does not own message-receive
/// routing or watermark advancement** — that's [SyncCoordinator]'s job,
/// which is constructed eagerly in `main.dart` and lives whether or not
/// any UI is mounted. This bloc handles only:
///
/// - manual scan/connect/disconnect from sync screens
/// - manual `performSync` triggers (e.g. a "sync now" button)
/// - mapping a subset of BLE events to UI states (Scanning peer list,
///   sync-progress, errors)
///
/// Inbound `data_update`s and `ack`s are handled by [SyncCoordinator]
/// regardless of whether this bloc has been instantiated.
class SyncBloc extends Bloc<SyncEvent, SyncState> {
  final BLEManager _bleManager;
  final SyncEngine _syncEngine;
  StreamSubscription<DiscoveredDevice>? _bleScanSubscription;
  StreamSubscription<BleEvent>? _bleEventSubscription;

  SyncBloc({
    required BLEManager bleManager,
    required SyncEngine syncEngine,
  })  : _bleManager = bleManager,
        _syncEngine = syncEngine,
        super(const SyncIdle()) {
    on<SyncStartScanEvent>(_onStartScan);
    on<SyncStopScanEvent>(_onStopScan);
    on<SyncConnectToDeviceEvent>(_onConnect);
    on<SyncDisconnectFromDeviceEvent>(_onDisconnect);
    on<SyncPerformSyncEvent>(_onPerformSync);
    on<SyncBleEventReceived>(_onBleEvent);

    _bleEventSubscription = _bleManager.events.listen(
      (event) => add(SyncBleEventReceived(event)),
    );
  }

  Future<void> _onStartScan(
    SyncStartScanEvent event,
    Emitter<SyncState> emit,
  ) async {
    emit(const SyncScanning());
    await _bleScanSubscription?.cancel();
    _bleScanSubscription = _bleManager.startScan();
  }

  Future<void> _onStopScan(
    SyncStopScanEvent event,
    Emitter<SyncState> emit,
  ) async {
    await _bleScanSubscription?.cancel();
    _bleScanSubscription = null;
    emit(const SyncIdle());
  }

  Future<void> _onConnect(
    SyncConnectToDeviceEvent event,
    Emitter<SyncState> emit,
  ) async {
    emit(SyncConnecting(event.deviceId));
    await _bleManager.connect(event.deviceId);
  }

  Future<void> _onDisconnect(
    SyncDisconnectFromDeviceEvent event,
    Emitter<SyncState> emit,
  ) async {
    await _bleManager.disconnect(event.deviceId);
    emit(const SyncIdle());
  }

  Future<void> _onPerformSync(
    SyncPerformSyncEvent event,
    Emitter<SyncState> emit,
  ) async {
    debugPrint('[SYNC_BLOC] _onPerformSync(${event.deviceId})');
    emit(SyncInProgress(deviceId: event.deviceId));
    try {
      final summary = await _syncEngine.performSync(event.deviceId);
      debugPrint('[SYNC_BLOC] sync OK: sent=${summary.recordsSent} '
          'recv=${summary.recordsReceived}');
      emit(SyncComplete(summary));
    } catch (e, st) {
      debugPrint('[SYNC_BLOC] sync FAILED: $e');
      debugPrint('[SYNC_BLOC] stack: $st');
      emit(SyncError(deviceId: event.deviceId, message: e.toString()));
    }
  }

  Future<void> _onBleEvent(
    SyncBleEventReceived event,
    Emitter<SyncState> emit,
  ) async {
    final ble = event.bleEvent as BleEvent;
    switch (ble.type) {
      case BleEventType.deviceDiscovered:
        if (state is SyncScanning && ble.deviceId != null) {
          final peer = DiscoveredPeer(
            deviceId: ble.deviceId!,
            deviceName: ble.deviceName ?? ble.deviceId!,
            lastSeen: DateTime.now(),
          );
          emit((state as SyncScanning).withPeer(peer));
        }
        break;

      case BleEventType.deviceConnected:
      case BleEventType.messageReceived:
        // Connection-lifecycle (active peer + auto-sync) is owned by the
        // tether listener in main.dart. Inbound message routing is owned
        // by SyncCoordinator. Neither belongs in a UI bloc.
        break;

      case BleEventType.deviceDisconnected:
        if (state is SyncInProgress &&
            (state as SyncInProgress).deviceId == ble.deviceId) {
          emit(
            SyncError(
              deviceId: ble.deviceId ?? 'unknown',
              message: 'Device disconnected during sync',
            ),
          );
        }
        break;

      case BleEventType.error:
        emit(
          SyncError(
            deviceId: ble.deviceId ?? 'unknown',
            message: ble.errorMessage ?? 'Unknown BLE error',
          ),
        );
        break;
    }
  }

  @override
  Future<void> close() async {
    await _bleScanSubscription?.cancel();
    await _bleEventSubscription?.cancel();
    await _bleManager.dispose();
    return super.close();
  }
}