import '../event.dart';

/// Topology a scenario run is executing against. Stamped on `WsBegin`
/// (so every laptop sees it) and on `RunMetadata` (so post-hoc reports
/// distinguish sim-clock evidence from real-BLE-wall-clock evidence).
///
/// `sim`     — every role is a `VirtualPhone` in process. Latency is
///             FakeAsync-driven; convergence is deterministic.
/// `hardware`— every role is a real phone or ESP32. Latency is BLE
///             wall-clock; results are evidence-defensible.
/// `hybrid`  — a mix (e.g. two sim phones + one real phone). Latencies
///             are interpretable but caveated; use sparingly.
///
/// The evaluation cites convergence-latency
/// figures whose meaning depends on this — figures and tables MUST
/// declare topology alongside the numbers. See the methodology in
/// `docs/evaluation-runbook.md`.
enum RunTopology {
  sim,
  hardware,
  hybrid;

  static RunTopology fromWire(String s) => switch (s) {
        'sim' => RunTopology.sim,
        'hardware' => RunTopology.hardware,
        'hybrid' => RunTopology.hybrid,
        _ => throw ArgumentError.value(s, 'topology', 'unknown RunTopology'),
      };
}

/// Base type for messages flowing over the laptop ↔ home-PC WebSocket
/// in either direction. Wire form is `{"type": "<kind>", ...fields}`.
sealed class WsMessage {
  Map<String, Object?> toJson();

  static WsMessage fromJson(Map<String, Object?> json) {
    final type = json['type'] as String?;
    return switch (type) {
      'register' => WsRegister.fromJson(json),
      'register_ack' => WsRegisterAck.fromJson(json),
      'ready' => WsReady.fromJson(json),
      'begin' => WsBegin.fromJson(json),
      'step' => WsStep.fromJson(json),
      'end' => WsEnd.fromJson(json),
      'abort' => WsAbort.fromJson(json),
      'prepare' => WsPrepare.fromJson(json),
      'prepare_result' => WsPrepareResult.fromJson(json),
      'event_batch' => WsEventBatch.fromJson(json),
      'action_request' => WsActionRequest.fromJson(json),
      'action_response' => WsActionResponse.fromJson(json),
      'query_request' => WsQueryRequest.fromJson(json),
      'query_response' => WsQueryResponse.fromJson(json),
      'role_joined' => WsRoleJoined.fromJson(json),
      'role_left' => WsRoleLeft.fromJson(json),
      _ => throw ArgumentError.value(type, 'type', 'unknown WsMessage type'),
    };
  }
}

// ─────────────────────────────────────────────────────────────────────────────
//  Pre-flight protocol
//
//  Includes the `phone_unreachable` preflight result.
//
//  Flow:
//    Director → laptop: WsPrepare { test_id, assignments, topology }
//    Laptop runs PreflightChecker against assignments
//    Laptop → director: WsPrepareResult { test_id, ok, devices, errors }
//    If any laptop's ok=false, director aborts the launch (fail-fast).
//    If all ok=true, director emits WsBegin.
// ─────────────────────────────────────────────────────────────────────────────

/// Per-device reachability state observed during a laptop's preflight.
///
/// `present`     — the device was found, can host its assigned role.
/// `missing`     — the device was named in `WsPrepare.assignments` but
///                 no evidence of it (sim slot count exceeded; phone not
///                 in `SiteConfig.attachedPhones`; ESP32 not seen during
///                 the BLE scan window).
/// `unreachable` — the device exists physically but the laptop cannot
///                 talk to it (BLE adapter off; ADB tunnel down;
///                 `TestControlServer` HTTP listener crashed).
enum DeviceState {
  present,
  missing,
  unreachable,
  scheduled;

  static DeviceState fromWire(String s) => switch (s) {
        'present' => DeviceState.present,
        'missing' => DeviceState.missing,
        'unreachable' => DeviceState.unreachable,
        'scheduled' => DeviceState.scheduled,
        _ => throw ArgumentError.value(s, 'state', 'unknown DeviceState'),
      };
}

/// One slot of a scenario the director is asking the laptop to fulfil.
///
/// `kind` is `'sim'`, `'phone'`, or `'esp32'`. For phone + esp32 the
/// `deviceId` field is required so the laptop can look it up in its
/// attached-devices inventory; for sim, `deviceId` is null (the laptop
/// mints a fresh `sim-<site>-<n>` id at scenario start).
class RoleAssignment {
  final int roleId;
  final String kind;
  final String? deviceId;

  /// Offset from WsBegin's anchor wall-clock time at which this role's
  /// runtime should be spawned. Null = immediate (spawn during prepare).
  final int? joinAtMs;

  const RoleAssignment({
    required this.roleId,
    required this.kind,
    this.deviceId,
    this.joinAtMs,
  });

  Map<String, Object?> toJson() => {
        'role_id': roleId,
        'kind': kind,
        if (deviceId != null) 'device_id': deviceId,
        if (joinAtMs != null) 'join_at_ms': joinAtMs,
      };

  factory RoleAssignment.fromJson(Map<String, Object?> j) => RoleAssignment(
        roleId: j['role_id']! as int,
        kind: j['kind']! as String,
        deviceId: j['device_id'] as String?,
        joinAtMs: j['join_at_ms'] as int?,
      );
}

/// Per-device observation from a preflight run. Surfaces to the
/// dashboard's failure modal so the operator knows exactly what's
/// missing (e.g. "ESP32 esp32-node-7e: missing, last scan saw -82dBm").
class DeviceStatus {
  final String kind; // 'sim' | 'phone' | 'esp32'
  final String? deviceId;
  final DeviceState state;

  /// BLE RSSI when [state] == present and [kind] == 'esp32'.
  /// Null otherwise. Range typically -30 (very close) to -90 (edge).
  final int? rssi;

  const DeviceStatus({
    required this.kind,
    required this.state,
    this.deviceId,
    this.rssi,
  });

  Map<String, Object?> toJson() => {
        'kind': kind,
        if (deviceId != null) 'device_id': deviceId,
        'state': state.name,
        if (rssi != null) 'rssi': rssi,
      };

  factory DeviceStatus.fromJson(Map<String, Object?> j) => DeviceStatus(
        kind: j['kind']! as String,
        deviceId: j['device_id'] as String?,
        state: DeviceState.fromWire(j['state']! as String),
        rssi: j['rssi'] as int?,
      );
}

/// Closed error vocabulary for preflight failures. The strings are pinned
/// on the wire so the dashboard's failure modal can pattern-match them
/// to UX affordances ("rescan", "reconnect ADB", etc.).
///
/// Recognised codes:
///   - `missing_esp32`        ESP32 not seen during the BLE scan.
///   - `missing_phone`        deviceId not in SiteConfig.attachedPhones.
///   - `sim_slots_exceeded`   scenario asked for more sims than configured.
///   - `ble_unavailable`      BLE adapter off or permission denied.
///   - `permission_denied`    OS-level perm rejected (BT, location).
///   - `preflight_timeout`    preflight didn't complete in PREFLIGHT_TIMEOUT_MS.
///   - `phone_unreachable`    phone present + ADB-listed but TestControlServer
///                            didn't respond (added per L8.6.1).
///
/// The director treats any other `code` as `ok=false` and surfaces
/// the `message` verbatim — defends against client-side bugs in the
/// laptop without crashing the launch flow.
class PrepareError {
  final String code;
  final String message;
  final int? roleId;

  const PrepareError({
    required this.code,
    required this.message,
    this.roleId,
  });

  Map<String, Object?> toJson() => {
        'code': code,
        'message': message,
        if (roleId != null) 'role_id': roleId,
      };

  factory PrepareError.fromJson(Map<String, Object?> j) => PrepareError(
        code: j['code']! as String,
        message: j['message']! as String,
        roleId: j['role_id'] as int?,
      );
}

/// Sent director → laptop. Asks the laptop to verify it can host its
/// share of the scenario by running preflight against
/// [assignments]. The laptop must respond with [WsPrepareResult]
/// before the director will issue [WsBegin].
class WsPrepare extends WsMessage {
  final String testId;
  final List<RoleAssignment> assignments;
  final RunTopology topology;

  WsPrepare({
    required this.testId,
    required this.assignments,
    required this.topology,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'prepare',
        'test_id': testId,
        'assignments': assignments.map((a) => a.toJson()).toList(),
        'topology': topology.name,
      };

  factory WsPrepare.fromJson(Map<String, Object?> j) => WsPrepare(
        testId: j['test_id']! as String,
        assignments: (j['assignments']! as List)
            .map((a) =>
                RoleAssignment.fromJson((a as Map).cast<String, Object?>()))
            .toList(),
        topology: RunTopology.fromWire(j['topology']! as String),
      );
}

/// Sent laptop → director. Result of running `PreflightChecker`
/// against [WsPrepare.assignments]. `ok == true` iff every assignment's
/// required device is `present` and the laptop has capacity. `devices`
/// lists every device the laptop saw (whether or not it was named in
/// the assignments) — operators want to know "what *is* connected"
/// even when the run is aborting. `errors` is empty iff `ok` is true.
class WsPrepareResult extends WsMessage {
  final String testId;
  final bool ok;
  final List<DeviceStatus> devices;
  final List<PrepareError> errors;

  WsPrepareResult({
    required this.testId,
    required this.ok,
    required this.devices,
    required this.errors,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'prepare_result',
        'test_id': testId,
        'ok': ok,
        'devices': devices.map((d) => d.toJson()).toList(),
        'errors': errors.map((e) => e.toJson()).toList(),
      };

  factory WsPrepareResult.fromJson(Map<String, Object?> j) => WsPrepareResult(
        testId: j['test_id']! as String,
        ok: j['ok']! as bool,
        devices: (j['devices'] as List? ?? const [])
            .map((d) =>
                DeviceStatus.fromJson((d as Map).cast<String, Object?>()))
            .toList(),
        errors: (j['errors'] as List? ?? const [])
            .map((e) =>
                PrepareError.fromJson((e as Map).cast<String, Object?>()))
            .toList(),
      );
}

/// Sent laptop → director on connection. Announces capacity.
///
/// `localTimeMs` is the laptop's wall-clock at send. The director
/// records its own wall-clock at receive and echoes both back in
/// `WsRegisterAck`; the laptop subtracts to derive a clock-skew
/// estimate (RTT/2 bias-corrected) which it then bakes into every
/// `Event.wallTimeMs` it emits. Without this, two laptops with even
/// 50 ms of NTP drift would produce convergence-latency numbers
/// 50 ms apart for the same wire event — invalidating any latency
/// claim the project makes.
class WsRegister extends WsMessage {
  final String site;
  final int simSlots;
  final List<String> attachedPhones;
  final String token;
  final int localTimeMs;

  /// ESP32 device IDs the laptop's passive BLE scan saw at connect
  /// time. Empty = none / scan didn't run. Director uses this for
  /// capacity-aware scenario filtering.
  final List<String> availableEsps;

  WsRegister({
    required this.site,
    required this.simSlots,
    required this.attachedPhones,
    required this.token,
    this.localTimeMs = 0,
    this.availableEsps = const [],
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'register',
        'site': site,
        'sim_slots': simSlots,
        'attached_phones': attachedPhones,
        'token': token,
        'local_time_ms': localTimeMs,
        if (availableEsps.isNotEmpty) 'available_esps': availableEsps,
      };

  factory WsRegister.fromJson(Map<String, Object?> j) => WsRegister(
        site: j['site']! as String,
        simSlots: j['sim_slots']! as int,
        attachedPhones: (j['attached_phones']! as List).cast<String>(),
        token: j['token']! as String,
        // Pre-skew laptops won't send local_time_ms; default to 0 so a
        // mixed-version fleet doesn't crash the director. Skew remains
        // undefined for those laptops but their events still flow.
        localTimeMs: (j['local_time_ms'] as int?) ?? 0,
        availableEsps:
            (j['available_esps'] as List?)?.cast<String>() ?? const [],
      );
}

/// Sent director → laptop in response to `WsRegister`. Carries the
/// echoed client send time and the director's wall-clock at receive
/// so the laptop can compute clock skew via:
///
///   `rtt = laptopRecvTime - clientSendTime`
///   `skew = serverRecvTime - (clientSendTime + rtt/2)`
///
/// The midpoint assumption is the standard NTP first-order estimate.
/// Good enough for ±10–20 ms accuracy on a LAN; enough to caveat
/// latency claims in the evaluation; the approximation and accuracy bounds
/// are recorded here so consumers can apply the same caveat.
class WsRegisterAck extends WsMessage {
  /// Client's send time as echoed from `WsRegister.localTimeMs`.
  final int clientSendTimeMs;

  /// Director's wall-clock at the moment it processed the register.
  final int serverRecvTimeMs;

  WsRegisterAck({
    required this.clientSendTimeMs,
    required this.serverRecvTimeMs,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'register_ack',
        'client_send_time_ms': clientSendTimeMs,
        'server_recv_time_ms': serverRecvTimeMs,
      };

  factory WsRegisterAck.fromJson(Map<String, Object?> j) => WsRegisterAck(
        clientSendTimeMs: j['client_send_time_ms']! as int,
        serverRecvTimeMs: j['server_recv_time_ms']! as int,
      );
}

/// Sent laptop → director after PREPARE — laptop confirms it can host
/// its share of the scenario.
class WsReady extends WsMessage {
  final String testId;
  final String site;

  WsReady({required this.testId, required this.site});

  @override
  Map<String, Object?> toJson() =>
      {'type': 'ready', 'test_id': testId, 'site': site};

  factory WsReady.fromJson(Map<String, Object?> j) => WsReady(
        testId: j['test_id']! as String,
        site: j['site']! as String,
      );
}

/// Sent director → laptop. Begin executing the scenario at
/// [anchorWallTimeMs] (NTP-synced).
///
/// `topology` declares what kinds of roles are participating in this
/// run; surfaces in the dashboard banner and the post-hoc report so
/// readers can interpret convergence numbers correctly. Defaults to
/// `sim` for backward compatibility with pre-topology directors.
class WsBegin extends WsMessage {
  final String testId;
  final int anchorWallTimeMs;
  final RunTopology topology;

  WsBegin({
    required this.testId,
    required this.anchorWallTimeMs,
    this.topology = RunTopology.sim,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'begin',
        'test_id': testId,
        'anchor_wall_time_ms': anchorWallTimeMs,
        'topology': topology.name,
      };

  factory WsBegin.fromJson(Map<String, Object?> j) => WsBegin(
        testId: j['test_id']! as String,
        anchorWallTimeMs: j['anchor_wall_time_ms']! as int,
        topology: j['topology'] == null
            ? RunTopology.sim
            : RunTopology.fromWire(j['topology']! as String),
      );
}

/// Sent director → laptop OR laptop → director. Announces a scenario
/// step transition; events emitted from this point on carry this step
/// label.
class WsStep extends WsMessage {
  final String testId;
  final String step;

  WsStep({required this.testId, required this.step});

  @override
  Map<String, Object?> toJson() =>
      {'type': 'step', 'test_id': testId, 'step': step};

  factory WsStep.fromJson(Map<String, Object?> j) => WsStep(
        testId: j['test_id']! as String,
        step: j['step']! as String,
      );
}

/// Sent director → laptop OR laptop → director. Test ends.
///
/// `aborted` discriminates a graceful end (`false`) from an operator-
/// triggered abort (`true`, paired with `WsAbort` from the director).
/// Surfaced on the post-hoc report so a hung scenario doesn't look
/// like a passing one with missing assertions.
class WsEnd extends WsMessage {
  final String testId;
  final bool aborted;
  final String? abortReason;

  WsEnd({
    required this.testId,
    this.aborted = false,
    this.abortReason,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'end',
        'test_id': testId,
        if (aborted) 'aborted': true,
        if (abortReason != null) 'abort_reason': abortReason,
      };

  factory WsEnd.fromJson(Map<String, Object?> j) => WsEnd(
        testId: j['test_id']! as String,
        aborted: (j['aborted'] as bool?) ?? false,
        abortReason: j['abort_reason'] as String?,
      );
}

/// Sent director → laptop. Tells a site_runner to interrupt the
/// in-flight scenario timeline immediately. The laptop responds with
/// `WsEnd { aborted: true, abortReason: <reason> }` after tearing down
/// its scenario timeline. The director's admin route
/// `POST /admin/runs/<id>/abort` is what fans this out across all
/// laptops in the run.
///
/// `reason` is an operator-supplied free-form string (e.g.
/// `'hung waiting for tether'`, `'wrong scenario'`); it is round-
/// tripped into the resulting `events_<test_id>.db` so post-hoc
/// readers can tell why a run is short.
class WsAbort extends WsMessage {
  final String testId;
  final String reason;

  WsAbort({required this.testId, required this.reason});

  @override
  Map<String, Object?> toJson() => {
        'type': 'abort',
        'test_id': testId,
        'reason': reason,
      };

  factory WsAbort.fromJson(Map<String, Object?> j) => WsAbort(
        testId: j['test_id']! as String,
        reason: j['reason']! as String,
      );
}

// ─────────────────────────────────────────────────────────────────────────────
// Operator action/query channel
// ─────────────────────────────────────────────────────────────────────────────

/// Body of the `error` field on action/query responses. Two-field shape
/// matches every error envelope used by the operator channel. The closed
/// `code` vocabulary is `bad_kind`, `bad_params`,
/// `runtime_error`, `timeout`, `no_such_device`, `site_offline`,
/// `phone_unreachable`, `director_restart`, and `laptop_disconnected`.
///
/// Plain value type — not a `WsMessage` subtype because it never rides
/// the wire on its own; it's always nested inside a response.
class WsErrorBody {
  final String code;
  final String message;

  const WsErrorBody({required this.code, required this.message});

  Map<String, Object?> toJson() => {'code': code, 'message': message};

  factory WsErrorBody.fromJson(Map<String, Object?> j) => WsErrorBody(
        code: j['code']! as String,
        message: j['message']! as String,
      );
}

/// Sent director → laptop. Invokes a `RoleAction` against the named
/// target device. The `params` map matches the action's `fromJson`
/// schema; `correlation_id` is generated by the director's
/// `ActionQueryDispatcher` (UUID v4) and echoed unchanged in the
/// matching `WsActionResponse`.
///
/// `correlation_id` is the protocol routing key and the dispatcher's
/// `Map<String, Completer>` keys on it. Routing errors include an unknown
/// device, an offline site, and a timeout.
class WsActionRequest extends WsMessage {
  final String correlationId;
  final String targetDeviceId;
  final String kind;
  final Map<String, Object?> params;

  WsActionRequest({
    required this.correlationId,
    required this.targetDeviceId,
    required this.kind,
    required this.params,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'action_request',
        'correlation_id': correlationId,
        'target_device_id': targetDeviceId,
        'kind': kind,
        'params': params,
      };

  factory WsActionRequest.fromJson(Map<String, Object?> j) => WsActionRequest(
        correlationId: j['correlation_id']! as String,
        targetDeviceId: j['target_device_id']! as String,
        kind: j['kind']! as String,
        params: (j['params'] as Map?)?.cast<String, Object?>() ?? const {},
      );
}

/// Sent laptop → director. Reports the outcome of a previously
/// dispatched `WsActionRequest`. Exactly one of `result` / `error` is
/// non-null for a given `ok` value — `ok: true` allows an optional
/// `result` payload (most actions return void; some return ids), and
/// `ok: false` carries the `error` body. Both null on `ok: true` is
/// valid and represents a void-returning action that succeeded.
class WsActionResponse extends WsMessage {
  final String correlationId;
  final bool ok;
  final Map<String, Object?>? result;
  final WsErrorBody? error;

  WsActionResponse({
    required this.correlationId,
    required this.ok,
    this.result,
    this.error,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'action_response',
        'correlation_id': correlationId,
        'ok': ok,
        if (result != null) 'result': result,
        if (error != null) 'error': error!.toJson(),
      };

  factory WsActionResponse.fromJson(Map<String, Object?> j) => WsActionResponse(
        correlationId: j['correlation_id']! as String,
        ok: j['ok']! as bool,
        result: (j['result'] as Map?)?.cast<String, Object?>(),
        error: j['error'] == null
            ? null
            : WsErrorBody.fromJson(
                (j['error'] as Map).cast<String, Object?>(),
              ),
      );
}

/// Sent director → laptop. Reads state from the named target device
/// via the closed `QueryRegistry`. Symmetric to
/// `WsActionRequest`; semantic difference is that queries are
/// side-effect-free DAO/state reads and the response always carries a
/// result on success.
class WsQueryRequest extends WsMessage {
  final String correlationId;
  final String targetDeviceId;
  final String kind;
  final Map<String, Object?> params;

  WsQueryRequest({
    required this.correlationId,
    required this.targetDeviceId,
    required this.kind,
    required this.params,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'query_request',
        'correlation_id': correlationId,
        'target_device_id': targetDeviceId,
        'kind': kind,
        'params': params,
      };

  factory WsQueryRequest.fromJson(Map<String, Object?> j) => WsQueryRequest(
        correlationId: j['correlation_id']! as String,
        targetDeviceId: j['target_device_id']! as String,
        kind: j['kind']! as String,
        params: (j['params'] as Map?)?.cast<String, Object?>() ?? const {},
      );
}

/// Sent laptop → director. Carries the query result (on `ok: true`)
/// or an error body (on `ok: false`). Result envelopes are
/// query-specific — `patientsList` returns `{rows: [...]}`,
/// `lamportClock` returns `{value: int}`, etc. Each registered query kind
/// defines its result shape.
class WsQueryResponse extends WsMessage {
  final String correlationId;
  final bool ok;
  final Map<String, Object?>? result;
  final WsErrorBody? error;

  WsQueryResponse({
    required this.correlationId,
    required this.ok,
    this.result,
    this.error,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'query_response',
        'correlation_id': correlationId,
        'ok': ok,
        if (result != null) 'result': result,
        if (error != null) 'error': error!.toJson(),
      };

  factory WsQueryResponse.fromJson(Map<String, Object?> j) => WsQueryResponse(
        correlationId: j['correlation_id']! as String,
        ok: j['ok']! as bool,
        result: (j['result'] as Map?)?.cast<String, Object?>(),
        error: j['error'] == null
            ? null
            : WsErrorBody.fromJson(
                (j['error'] as Map).cast<String, Object?>(),
              ),
      );
}

/// Sent laptop → director. Carries one or more events for ingestion.
/// Batching is for throughput; a batch of one is fine.
class WsEventBatch extends WsMessage {
  final List<Event> events;

  WsEventBatch({required this.events});

  @override
  Map<String, Object?> toJson() => {
        'type': 'event_batch',
        'events': events.map((e) => e.toJson()).toList(),
      };

  factory WsEventBatch.fromJson(Map<String, Object?> j) {
    final raw = j['events']! as List;
    return WsEventBatch(
      events: raw
          .map((e) => Event.fromJson((e as Map).cast<String, Object?>()))
          .toList(),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Role lifecycle envelopes
// ─────────────────────────────────────────────────────────────────────────────

/// Sent laptop → director when a role's SimPhoneNode reaches the
/// Tethered state during a run. Director consumes for run-state
/// snapshot updates ("2 of 3 roles online") and for ActionScheduler
/// late-join deferral.
class WsRoleJoined extends WsMessage {
  final String testId;
  final int roleId;
  final String deviceId;

  /// Director-frame wall-clock time the join completed. Laptop sets
  /// this as `nowMs + clockOffsetMs` so cross-site joinAts are
  /// comparable.
  final int joinedAtMs;

  WsRoleJoined({
    required this.testId,
    required this.roleId,
    required this.deviceId,
    required this.joinedAtMs,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'role_joined',
        'test_id': testId,
        'role_id': roleId,
        'device_id': deviceId,
        'joined_at_ms': joinedAtMs,
      };

  factory WsRoleJoined.fromJson(Map<String, Object?> j) => WsRoleJoined(
        testId: j['test_id']! as String,
        roleId: j['role_id']! as int,
        deviceId: j['device_id']! as String,
        joinedAtMs: j['joined_at_ms']! as int,
      );
}

/// Sent laptop → director when a role's SimPhoneNode leaves (abort
/// or BLE failure). V1 only emits on abort/failure; healthy run-end
/// teardown does not emit this.
class WsRoleLeft extends WsMessage {
  final String testId;
  final int roleId;
  final String reason;

  WsRoleLeft({
    required this.testId,
    required this.roleId,
    required this.reason,
  });

  @override
  Map<String, Object?> toJson() => {
        'type': 'role_left',
        'test_id': testId,
        'role_id': roleId,
        'reason': reason,
      };

  factory WsRoleLeft.fromJson(Map<String, Object?> j) => WsRoleLeft(
        testId: j['test_id']! as String,
        roleId: j['role_id']! as int,
        reason: j['reason']! as String,
      );
}
