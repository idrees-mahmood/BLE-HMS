import 'dart:async';

import 'package:harness_shared/shared.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show BleEventType;
import 'package:hms_offline/features/sync/transport/sync_transport.dart';

/// Default rate-limit window. The Active Run dashboard panel only needs
/// peer freshness within a few seconds; 1 s gives the UI smooth updates
/// while keeping the WS chatter bounded.
const _windowMs = 1000;

/// dBm change that forces an immediate emission even inside the window.
/// Matches the TetherSession roam-eligibility burst threshold so a roam
/// candidate is never swallowed by rate-limiting.
const _rssiCrossingDelta = 10;

class _PeerState {
  int lastEmittedMs;
  int lastEmittedRssi;
  _PeerState({required this.lastEmittedMs, required this.lastEmittedRssi});
}

/// Subscribes to a TransportEvent stream and emits rate-limited
/// peerDiscovered Events for the harness director.
///
/// One bridge per observer (sim phone). Multiple sim phones on the
/// same laptop each construct their own bridge against their own
/// transport.
class PeerDiscoveryBridge {
  final String observerDeviceId;
  final Stream<TransportEvent> source;
  final void Function(Event) sink;
  final int Function() nowMs;

  final _state = <String, _PeerState>{}; // keyed by peer_device_id
  StreamSubscription<TransportEvent>? _sub;

  PeerDiscoveryBridge({
    required this.observerDeviceId,
    required this.source,
    required this.sink,
    required this.nowMs,
  });

  void start() {
    if (_sub != null) return; // idempotent — second start is a no-op
    _sub = source.listen(_onTransportEvent);
  }

  Future<void> stop() async {
    await _sub?.cancel();
    _sub = null;
  }

  void _onTransportEvent(TransportEvent ev) {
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
    sink(Event(
      testId: '',
      scenarioStep: null,
      site: '',
      role: null,
      deviceId: observerDeviceId,
      deviceKind: DeviceKind.sim,
      wallTimeMs: now,
      monotonicUs: now * 1000,
      // Lamport clock is not exposed at the transport layer — Phase 4
      // wiring will inject the active SyncEngine's clock via the
      // DashboardEventLoop. Director consumers ignore lamport for
      // peerDiscovered events (they're observational, not causally
      // ordered).
      lamport: 0,
      eventType: EventType.peerDiscovered,
      payload: {
        'peer_device_id': peer,
        'service_uuid': BleConstants.serviceUuid.toString(),
        'rssi': rssi,
      },
    ));
  }
}
