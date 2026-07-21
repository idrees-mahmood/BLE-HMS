import 'package:equatable/equatable.dart';

sealed class SyncEvent extends Equatable {
  const SyncEvent();

  @override
  List<Object?> get props => [];
}

class SyncStartScanEvent extends SyncEvent {
  const SyncStartScanEvent();
}

class SyncStopScanEvent extends SyncEvent {
  const SyncStopScanEvent();
}

class SyncConnectToDeviceEvent extends SyncEvent {
  final String deviceId;

  const SyncConnectToDeviceEvent(this.deviceId);

  @override
  List<Object?> get props => [deviceId];
}

class SyncDisconnectFromDeviceEvent extends SyncEvent {
  final String deviceId;

  const SyncDisconnectFromDeviceEvent(this.deviceId);

  @override
  List<Object?> get props => [deviceId];
}

class SyncPerformSyncEvent extends SyncEvent {
  final String deviceId;

  const SyncPerformSyncEvent(this.deviceId);

  @override
  List<Object?> get props => [deviceId];
}

class SyncBleEventReceived extends SyncEvent {
  final dynamic bleEvent;

  const SyncBleEventReceived(this.bleEvent);
}