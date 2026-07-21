import 'dart:async';

import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';

/// Same rate-limit window + escape hatch as the laptop-side
/// PeerDiscoveryBridge — see harness/site_runner/lib/src/discovery_bridge.dart
/// for the rationale. Kept duplicated rather than extracted to a shared
/// package because mobile-app and harness_site_runner have asymmetric
/// dependency stories (the laptop transport imports mobile-app, not
/// vice versa).
///
/// **Keep the algorithm in sync.** If you change the window, the RSSI
/// crossing threshold, the inclusive `>=` semantics, or the boundary
/// behaviour here, mirror the change in the laptop bridge — and update
/// both test suites. The two implementations are deliberately a
/// pair; drift between them would silently desynchronise the harness's
/// view of discovery rates.
const _windowMs = 1000;
const _rssiCrossingDelta = 10;

class _PeerState {
  int lastEmittedMs;
  int lastEmittedRssi;
  _PeerState({required this.lastEmittedMs, required this.lastEmittedRssi});
}

/// Subscribes to BLEManager.events and emits rate-limited
/// peer_discovered events through the existing DebugEventEmitter.
/// Inert when TestModeService.isActive is false — gating is enforced
/// by DebugEventEmitter, so no test-mode check is needed here.
class PeerDiscoveryForwarder {
  final Stream<BleEvent> source;
  final DebugEventEmitter emitter;
  final int Function() nowMs;

  final _state = <String, _PeerState>{};
  StreamSubscription<BleEvent>? _sub;

  PeerDiscoveryForwarder({
    required this.source,
    required this.emitter,
    required this.nowMs,
  });

  void start() {
    if (_sub != null) return; // idempotent — second start is a no-op
    _sub = source.listen(_onBleEvent);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  void _onBleEvent(BleEvent ev) {
    if (ev.type != BleEventType.deviceDiscovered) return;
    final peer = ev.deviceId;
    final rssi = ev.rssi;
    if (peer == null || rssi == null) return;

    final now = nowMs();
    final prev = _state[peer];
    final shouldEmit = prev == null
        || (now - prev.lastEmittedMs) >= _windowMs
        || (rssi - prev.lastEmittedRssi).abs() >= _rssiCrossingDelta;
    if (!shouldEmit) return;

    _state[peer] = _PeerState(lastEmittedMs: now, lastEmittedRssi: rssi);
    emitter.emit(
      eventType: 'peer_discovered',
      // Lamport clock not accessible at this layer (the BLEManager scan
      // is observational, not part of the sync engine's causal path).
      // Director consumers ignore lamport for peerDiscovered events.
      lamport: 0,
      payload: {
        'peer_device_id': peer,
        'service_uuid': BleConstants.serviceUuid.toString(),
        'rssi': rssi,
      },
    );
  }
}
