// harness/site_runner/lib/src/scenario/scenario_event_emitter.dart
import 'package:harness_shared/shared.dart';

/// Bridges per-role tether transitions and VirtualPhone SyncEngine
/// activity into harness [Event] batches suitable for
/// `WsClient.emitEvents`.
///
/// Sibling to [`EventEmitter`](../event_emitter.dart): that class is the
/// generic single-device emitter used by the site runner for
/// site-infrastructure events. [ScenarioEventEmitter] is per-test-id,
/// per-role, with explicit `recordX` methods rather than a generic
/// `emit`, and applies a measured clock-offset correction so emitted
/// events land in the director's wall-clock frame.
///
/// Wall-clock convention:
///   `wallTimeMs = nowMs + clockOffsetMs`   // ADD, not subtract.
///
/// `nowMs` is the local laptop wall-clock; `clockOffsetMs` is the
/// director-measured offset (director − laptop) carried on the WS
/// session. Adding moves a laptop-local stamp forward by the amount
/// the director's clock leads.
class ScenarioEventEmitter {
  final String testId;
  final String site;
  final int clockOffsetMs;
  final void Function(List<Event> batch) sink;

  ScenarioEventEmitter({
    required this.testId,
    required this.site,
    required this.clockOffsetMs,
    required this.sink,
  });

  /// Director-frame wall-clock time. Adds the measured clock-offset
  /// to the local now().
  int _nowDirectorFrameMs() =>
      DateTime.now().millisecondsSinceEpoch + clockOffsetMs;

  /// Emit a `peer_connect` or `peer_disconnect` event from a
  /// SimPhoneNode tether transition. `peerId` and `rssi` are
  /// included in the payload when non-null.
  void recordTetherStatus({
    required String deviceId,
    required int roleId,
    required bool isTethered,
    required String? peerId,
    required int? rssi,
  }) {
    final type = isTethered ? EventType.peerConnect : EventType.peerDisconnect;
    final payload = <String, Object?>{
      if (peerId != null) 'peer': peerId,
      if (rssi != null) 'rssi': rssi,
    };
    sink([
      Event(
        testId: testId,
        scenarioStep: null,
        site: site,
        role: roleId,
        deviceId: deviceId,
        deviceKind: DeviceKind.sim,
        wallTimeMs: _nowDirectorFrameMs(),
        monotonicUs: monotonicUs(),
        lamport: 0,
        eventType: type,
        payload: payload,
      ),
    ]);
  }

  /// Emit a `local_write` event from a VirtualPhone SyncEngine
  /// `LocalWriteEvent`.
  void recordLocalWrite({
    required String deviceId,
    required int roleId,
    required String table,
    required String rowId,
    required int lamport,
  }) {
    sink([
      Event(
        testId: testId,
        scenarioStep: null,
        site: site,
        role: roleId,
        deviceId: deviceId,
        deviceKind: DeviceKind.sim,
        wallTimeMs: _nowDirectorFrameMs(),
        monotonicUs: monotonicUs(),
        lamport: lamport,
        eventType: EventType.localWrite,
        payload: {'table': table, 'row_id': rowId},
      ),
    ]);
  }

  /// Emit a `data_update_applied` event from a VirtualPhone SyncEngine
  /// `DataUpdateEvent`.
  void recordDataUpdateApplied({
    required String deviceId,
    required int roleId,
    required String table,
    required String rowId,
    required int lamport,
    required String fromDeviceId,
  }) {
    sink([
      Event(
        testId: testId,
        scenarioStep: null,
        site: site,
        role: roleId,
        deviceId: deviceId,
        deviceKind: DeviceKind.sim,
        wallTimeMs: _nowDirectorFrameMs(),
        monotonicUs: monotonicUs(),
        lamport: lamport,
        eventType: EventType.dataUpdateApplied,
        payload: {
          'table': table,
          'row_id': rowId,
          'from_device_id': fromDeviceId,
        },
      ),
    ]);
  }

  /// Reconstitute a full [Event] envelope from a reduced map emitted by
  /// [LocalRolePeer._eventCtrl] or [WorkerRolePeer._eventCtrl]. This is
  /// the ONLY translation point from reduced→full Event in the harness.
  /// Known keys:
  ///   event_type, device_id, role_id, site, table, row_id, lamport,
  ///   wall_time_ms, from_device_id (data_update_applied only).
  ///
  /// Unrecognised `event_type` values are silently dropped — future
  /// peer implementations may emit types that an older supervisor build
  /// does not understand. DeviceKind is always [DeviceKind.sim] since
  /// SiteRunner only spawns sim peers.
  void recordRaw(Map<String, Object?> reduced) {
    final wireType = reduced['event_type'];
    if (wireType is! String) return;
    final EventType eventType;
    try {
      eventType = EventType.fromWire(wireType);
    } on ArgumentError {
      return; // unknown event type — drop gracefully
    }
    final deviceId = reduced['device_id'] as String? ?? '';
    final roleId = reduced['role_id'] as int?;
    final lamport = reduced['lamport'] as int? ?? 0;

    final Map<String, Object?> payload;
    switch (eventType) {
      case EventType.localWrite:
        payload = {
          'table': reduced['table'],
          'row_id': reduced['row_id'],
        };
      case EventType.dataUpdateApplied:
        payload = {
          'table': reduced['table'],
          'row_id': reduced['row_id'],
          'from_device_id': reduced['from_device_id'],
        };
      case EventType.digestAnnounced:
        payload = {
          'table': reduced['table'],
          'hash': reduced['hash'],
        };
      default:
        payload = const {};
    }

    sink([
      Event(
        testId: testId,
        scenarioStep: null,
        site: site,
        role: roleId,
        deviceId: deviceId,
        deviceKind: DeviceKind.sim,
        wallTimeMs: _nowDirectorFrameMs(),
        monotonicUs: monotonicUs(),
        lamport: lamport,
        eventType: eventType,
        payload: payload,
      ),
    ]);
  }
}
