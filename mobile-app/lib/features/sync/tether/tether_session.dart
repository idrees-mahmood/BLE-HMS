import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:hms_offline/features/sync/ble_client.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';

import 'tether_status.dart';

/// Owns the BLE connection lifecycle for the always-on mesh tether.
///
/// Responsibilities:
/// - Listen to [BLEManager.events]; promote internal state through Idle →
///   Searching → Tethered → (Reconnecting / Disconnected on drop).
/// - Start a scan on [onAppForeground]; cancel on [onAppBackground].
/// - Surface the current state on [statusStream] for UI components.
///
/// Knows nothing about sync semantics (no [SyncEngine] reference). The
/// [AutoSyncScheduler] subscribes to status to know when to flush.
///
/// Exponential reconnect backoff uses 1, 2, 4, 8, 16 s, then falls
/// back to a full Searching scan. Tests inject a shortened schedule so
/// the suite doesn't sleep for real seconds.
///
/// RSSI-based roaming evaluates deviceDiscovered events from the
/// still-running BLE scan while tethered;
/// a different node observed with RSSI >= current + [_rssiHandoffDelta]
/// for at least [_handoffSightingsRequired] consecutive sightings
/// triggers a clean handoff (disconnect, then connect to the stronger
/// peer).
class TetherSession {
  final BleClient _ble;
  final _controller = StreamController<TetherStatus>.broadcast();
  TetherStatus _status = const Idle();

  /// Backoff schedule applied after a deviceDisconnected event. Each entry
  /// is the delay before the next reconnect attempt; once exhausted, the
  /// session falls back to a fresh scan.
  final List<Duration> _backoffSchedule;

  /// RSSI delta (in dBm) above the current peer's signal that a roaming
  /// candidate must clear before we'll consider switching. Hysteresis to
  /// prevent flapping when two ESP32s have similar signal strength.
  final int _rssiHandoffDelta;

  /// Number of consecutive sightings (deviceDiscovered events) at the
  /// roam-eligible threshold before we actually hand off. Two by default
  /// — debounces against transient RSSI spikes.
  final int _handoffSightingsRequired;

  /// Per-candidate tally of consecutive eligible sightings. Reset when a
  /// candidate falls below the threshold or we hand off.
  final Map<String, int> _candidateSightings = {};

  StreamSubscription<dynamic>? _scanSub;
  StreamSubscription<BleEvent>? _eventSub;
  Timer? _reconnectTimer;
  int _reconnectAttempt = 0;

  /// While Searching, the deviceId we've kicked off a connect to. Used to
  /// match the subsequent deviceConnected event back to the right node.
  String? _pendingDeviceId;
  String? _pendingDeviceName;
  int? _pendingRssi;

  /// The peer we were last successfully tethered to — target for reconnect
  /// attempts before we fall back to scanning for anything reachable.
  String? _lastTetheredId;
  String? _lastTetheredName;
  int? _lastTetheredRssi;

  /// Preflight gate run before each scan attempt. When the gate reports
  /// not-ready, the session emits the corresponding error/degraded state
  /// instead of attempting to scan. Optional so unit tests can pass null
  /// to skip preflight; production wiring always supplies one.
  final BlePreflight? _preflight;

  /// Adapter-level Bluetooth status stream from
  /// [FlutterReactiveBle.statusStream]. Subscribed for the lifetime of
  /// the session so toggling Bluetooth in OS settings transitions us
  /// promptly to AdapterOff and back. Optional for the same reason as
  /// [_preflight].
  final Stream<BleStatus>? _adapterStatusStream;
  StreamSubscription<BleStatus>? _adapterStatusSub;

  TetherSession({
    required BleClient bleManager,
    List<Duration>? backoffSchedule,
    int rssiHandoffDelta = 10,
    int handoffSightingsRequired = 2,
    BlePreflight? preflight,
    Stream<BleStatus>? adapterStatusStream,
  })  : _ble = bleManager,
        _backoffSchedule = backoffSchedule ??
            const [
              Duration(seconds: 1),
              Duration(seconds: 2),
              Duration(seconds: 4),
              Duration(seconds: 8),
              Duration(seconds: 16),
            ],
        _rssiHandoffDelta = rssiHandoffDelta,
        _handoffSightingsRequired = handoffSightingsRequired,
        _preflight = preflight,
        _adapterStatusStream = adapterStatusStream {
    _eventSub = _ble.events.listen(_onBleEvent);
    _adapterStatusSub = _adapterStatusStream?.listen(_onAdapterStatus);
  }

  TetherStatus get status => _status;
  Stream<TetherStatus> get statusStream => _controller.stream;

  void _emit(TetherStatus s) {
    if (s == _status) return;
    _status = s;
    _controller.add(s);
    debugPrint('[TETHER] → $s');
  }

  /// Called when the app moves to foreground. Runs preflight first so
  /// missing permissions or a powered-off adapter surface as the
  /// corresponding error state instead of a silent scan failure. On
  /// success, transitions to Searching and kicks off the scan.
  Future<void> onAppForeground() async {
    if (_status is! Idle && _status is! AdapterOff &&
        _status is! PermissionMissing && _status is! Unsupported) {
      return;
    }
    if (_preflight != null) {
      final result = await _preflight!.check();
      if (!result.isReady) {
        _emit(_statusFromPreflight(result.status));
        return;
      }
    }
    _emit(Searching(since: DateTime.now()));
    _startScan();
  }

  TetherStatus _statusFromPreflight(BlePreflightStatus s) {
    switch (s) {
      case BlePreflightStatus.permissionDenied:
      case BlePreflightStatus.permissionPermanentlyDenied:
      case BlePreflightStatus.unauthorized:
        return const PermissionMissing(which: 'bluetooth');
      case BlePreflightStatus.locationOff:
        return const PermissionMissing(which: 'location');
      case BlePreflightStatus.bluetoothOff:
        return const AdapterOff();
      case BlePreflightStatus.unsupported:
        return const Unsupported();
      case BlePreflightStatus.ready:
        return const Idle();
    }
  }

  /// Adapter-level status from FlutterReactiveBle. We only care about
  /// the off/on transition: poweredOff drops us into AdapterOff
  /// regardless of current state; ready triggers an Idle → Searching
  /// retry if we'd been blocked.
  void _onAdapterStatus(BleStatus status) {
    debugPrint('[TETHER] adapter status → $status');
    if (status == BleStatus.poweredOff && _status is! AdapterOff) {
      _reconnectTimer?.cancel();
      _scanSub?.cancel();
      _emit(const AdapterOff());
    } else if (status == BleStatus.ready &&
        (_status is AdapterOff || _status is PermissionMissing)) {
      _emit(const Idle());
      onAppForeground();
    }
  }

  /// Called when the app moves to background. Disconnects any active
  /// connection (frees the ESP32's slot for other phones) and returns to
  /// Idle. Foreground transitions back to scanning.
  Future<void> onAppBackground() async {
    await _scanSub?.cancel();
    _scanSub = null;
    if (_status is Tethered) {
      await _ble.disconnect((_status as Tethered).deviceId);
    }
    _pendingDeviceId = null;
    _pendingDeviceName = null;
    _pendingRssi = null;
    _emit(const Idle());
  }

  void _startScan() {
    _scanSub?.cancel();
    // BLEManager.startScan returns a StreamSubscription<DiscoveredDevice>
    // that drives its events stream — we only need to keep the
    // subscription alive (so the underlying scan stays open) and react to
    // the deviceDiscovered events via _onBleEvent.
    _scanSub = _ble.startScan();
  }

  void _onBleEvent(BleEvent ev) async {
    switch (ev.type) {
      case BleEventType.deviceDiscovered:
        if (_status is Searching &&
            _pendingDeviceId == null &&
            ev.deviceId != null) {
          _pendingDeviceId = ev.deviceId;
          _pendingDeviceName = ev.deviceName ?? ev.deviceId;
          _pendingRssi = ev.rssi;
          debugPrint('[TETHER] connecting to ${ev.deviceId} '
              '(${ev.deviceName}, rssi=${ev.rssi})');
          await _ble.connect(ev.deviceId!);
        } else if (_status is Tethered &&
            ev.deviceId != null &&
            ev.rssi != null) {
          await _evaluateRoamingCandidate(
            ev.deviceId!,
            ev.deviceName ?? ev.deviceId!,
            ev.rssi!,
          );
        }
      case BleEventType.deviceConnected:
        if (ev.deviceId == _pendingDeviceId ||
            ev.deviceId == _lastTetheredId) {
          // Successful connect — reset the backoff counter and snapshot
          // the peer for use on a future disconnect.
          _reconnectAttempt = 0;
          _reconnectTimer?.cancel();
          _reconnectTimer = null;
          _lastTetheredId = ev.deviceId;
          _lastTetheredName = _pendingDeviceName ?? ev.deviceId;
          _lastTetheredRssi = _pendingRssi ?? _lastTetheredRssi;
          _emit(Tethered(
            deviceId: ev.deviceId!,
            deviceName: _lastTetheredName ?? ev.deviceId!,
            rssi: _lastTetheredRssi ?? -60,
            lastSyncAt: null,
          ));
        }
      case BleEventType.deviceDisconnected:
        if (_status is Tethered &&
            (_status as Tethered).deviceId == ev.deviceId) {
          _pendingDeviceId = null;
          _pendingDeviceName = null;
          _pendingRssi = null;
          _scheduleReconnect();
        } else if (_status is Reconnecting) {
          // A reconnect attempt failed. Move to the next backoff slot.
          _scheduleReconnect();
        }
      case BleEventType.error:
        debugPrint('[TETHER] BLE error: ${ev.errorMessage}');
      case BleEventType.messageReceived:
        // Not the session's concern — SyncBloc handles message dispatch.
        break;
    }
  }

  /// Decide whether a freshly-discovered peer is a stronger roaming
  /// candidate than the one we're currently tethered to. Hands off if
  /// the same id has cleared the RSSI threshold for the required number
  /// of consecutive sightings.
  Future<void> _evaluateRoamingCandidate(
    String candidateId,
    String candidateName,
    int candidateRssi,
  ) async {
    if (_status is! Tethered) return;
    final current = _status as Tethered;
    if (candidateId == current.deviceId) return;
    if (candidateRssi < current.rssi + _rssiHandoffDelta) {
      _candidateSightings.remove(candidateId);
      return;
    }
    final sightings = (_candidateSightings[candidateId] ?? 0) + 1;
    _candidateSightings[candidateId] = sightings;
    if (sightings < _handoffSightingsRequired) return;
    debugPrint('[TETHER] roam: $candidateId rssi=$candidateRssi (current '
        '${current.deviceId}=${current.rssi}) — handoff');
    _candidateSightings.clear();
    await _handoff(
      newDeviceId: candidateId,
      newDeviceName: candidateName,
      newRssi: candidateRssi,
    );
  }

  /// Cleanly tear down the current connection and connect to the new
  /// peer. State briefly returns to Searching during the handoff so any
  /// pending outbound writes queue safely until the new tether lands.
  Future<void> _handoff({
    required String newDeviceId,
    required String newDeviceName,
    required int newRssi,
  }) async {
    if (_status is Tethered) {
      await _ble.disconnect((_status as Tethered).deviceId);
    }
    _pendingDeviceId = newDeviceId;
    _pendingDeviceName = newDeviceName;
    _pendingRssi = newRssi;
    _emit(Searching(since: DateTime.now()));
    await _ble.connect(newDeviceId);
  }

  /// Schedule the next reconnect attempt. Once the backoff schedule is
  /// exhausted, give up on the specific peer and fall back to a fresh
  /// scan from Searching state.
  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    if (_reconnectAttempt >= _backoffSchedule.length ||
        _lastTetheredId == null) {
      _reconnectAttempt = 0;
      _emit(Searching(since: DateTime.now()));
      _startScan();
      return;
    }
    final delay = _backoffSchedule[_reconnectAttempt];
    _reconnectAttempt++;
    _emit(Reconnecting(attempt: _reconnectAttempt));
    _reconnectTimer = Timer(delay, () async {
      final id = _lastTetheredId;
      if (id == null) return;
      try {
        await _ble.connect(id);
      } catch (_) {
        _scheduleReconnect();
      }
    });
  }

  Future<void> dispose() async {
    _reconnectTimer?.cancel();
    await _scanSub?.cancel();
    await _eventSub?.cancel();
    await _adapterStatusSub?.cancel();
    await _controller.close();
  }
}
