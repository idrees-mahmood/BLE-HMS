import 'package:equatable/equatable.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';

sealed class SyncState extends Equatable {
  const SyncState();

  @override
  List<Object?> get props => [];
}

class SyncIdle extends SyncState {
  const SyncIdle();
}

class SyncScanning extends SyncState {
  final List<DiscoveredPeer> discoveredPeers;

  const SyncScanning({this.discoveredPeers = const []});

  @override
  List<Object?> get props => [discoveredPeers];

  SyncScanning withPeer(DiscoveredPeer peer) {
    final updated = [...discoveredPeers];
    final existing = updated.indexWhere((p) => p.deviceId == peer.deviceId);
    if (existing >= 0) {
      updated[existing] = peer;
    } else {
      updated.add(peer);
    }

    return SyncScanning(discoveredPeers: updated);
  }
}

class SyncConnecting extends SyncState {
  final String deviceId;

  const SyncConnecting(this.deviceId);

  @override
  List<Object?> get props => [deviceId];
}

class SyncInProgress extends SyncState {
  final String deviceId;
  final int recordsSent;
  final int recordsReceived;

  const SyncInProgress({
    required this.deviceId,
    this.recordsSent = 0,
    this.recordsReceived = 0,
  });

  @override
  List<Object?> get props => [deviceId, recordsSent, recordsReceived];
}

class SyncComplete extends SyncState {
  final SyncSummary summary;

  const SyncComplete(this.summary);

  @override
  List<Object?> get props => [summary];
}

class SyncError extends SyncState {
  final String deviceId;
  final String message;

  const SyncError({required this.deviceId, required this.message});

  @override
  List<Object?> get props => [deviceId, message];
}

class DiscoveredPeer extends Equatable {
  final String deviceId;
  final String deviceName;
  final DateTime lastSeen;

  const DiscoveredPeer({
    required this.deviceId,
    required this.deviceName,
    required this.lastSeen,
  });

  @override
  List<Object?> get props => [deviceId, deviceName, lastSeen];
}