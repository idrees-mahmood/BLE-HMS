import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('WsMessage', () {
    test('Register round-trips (with local_time_ms for clock skew)', () {
      final m = WsRegister(
        site: 'A',
        simSlots: 2,
        attachedPhones: const ['device-uuid-1'],
        token: 'shared-secret',
        localTimeMs: 1747929005000,
      );
      final back = WsMessage.fromJson(m.toJson());
      expect(back, isA<WsRegister>());
      expect((back as WsRegister).site, 'A');
      expect(back.simSlots, 2);
      expect(back.attachedPhones, ['device-uuid-1']);
      expect(back.token, 'shared-secret');
      expect(back.localTimeMs, 1747929005000);
    });

    test('Register tolerates missing local_time_ms (pre-skew laptops)', () {
      // Mixed-version fleet: a laptop on an older build sends WsRegister
      // without local_time_ms. Director must accept (treating skew as
      // 0) rather than crash.
      final json = {
        'type': 'register',
        'site': 'A',
        'sim_slots': 2,
        'attached_phones': const ['device-uuid-1'],
        'token': 'shared-secret',
        // no local_time_ms
      };
      final back = WsMessage.fromJson(json) as WsRegister;
      expect(back.localTimeMs, 0);
    });

    test('RegisterAck round-trips with both timestamps', () {
      final m = WsRegisterAck(
        clientSendTimeMs: 1747929005000,
        serverRecvTimeMs: 1747929005047,
      );
      final back = WsMessage.fromJson(m.toJson()) as WsRegisterAck;
      expect(back.clientSendTimeMs, 1747929005000);
      expect(back.serverRecvTimeMs, 1747929005047);
    });

    test('Ready round-trips', () {
      final m = WsReady(testId: 't1', site: 'A');
      final back = WsMessage.fromJson(m.toJson()) as WsReady;
      expect(back.testId, 't1');
      expect(back.site, 'A');
    });

    test('Begin round-trips with default topology=sim', () {
      // Backwards-compat: existing scenarios that build WsBegin without
      // specifying topology default to sim — preserves evaluation
      // figures from before the topology field landed.
      final m = WsBegin(testId: 't1', anchorWallTimeMs: 1747929005000);
      final back = WsMessage.fromJson(m.toJson()) as WsBegin;
      expect(back.testId, 't1');
      expect(back.anchorWallTimeMs, 1747929005000);
      expect(back.topology, RunTopology.sim);
    });

    test('Begin round-trips topology=hardware', () {
      final m = WsBegin(
        testId: 't1',
        anchorWallTimeMs: 1747929005000,
        topology: RunTopology.hardware,
      );
      final back = WsMessage.fromJson(m.toJson()) as WsBegin;
      expect(back.topology, RunTopology.hardware);
    });

    test('Begin round-trips topology=hybrid', () {
      final m = WsBegin(
        testId: 't1',
        anchorWallTimeMs: 1747929005000,
        topology: RunTopology.hybrid,
      );
      final back = WsMessage.fromJson(m.toJson()) as WsBegin;
      expect(back.topology, RunTopology.hybrid);
    });

    test('Begin tolerates missing topology (pre-topology directors)', () {
      // A pre-topology director sends WsBegin without the field; the
      // laptop must default to sim rather than crash.
      final json = {
        'type': 'begin',
        'test_id': 't1',
        'anchor_wall_time_ms': 1747929005000,
        // no topology
      };
      final back = WsMessage.fromJson(json) as WsBegin;
      expect(back.topology, RunTopology.sim);
    });

    test('RunTopology.fromWire rejects unknown values', () {
      expect(() => RunTopology.fromWire('quantum'), throwsArgumentError);
      expect(() => RunTopology.fromWire(''), throwsArgumentError);
    });

    test('Step round-trips', () {
      final m = WsStep(testId: 't1', step: 'T+5s');
      final back = WsMessage.fromJson(m.toJson()) as WsStep;
      expect(back.testId, 't1');
      expect(back.step, 'T+5s');
    });

    test('End round-trips (graceful, default)', () {
      final m = WsEnd(testId: 't1');
      final back = WsMessage.fromJson(m.toJson()) as WsEnd;
      expect(back.testId, 't1');
      expect(back.aborted, isFalse);
      expect(back.abortReason, isNull);
    });

    test('End round-trips (aborted with reason)', () {
      final m = WsEnd(
        testId: 't1',
        aborted: true,
        abortReason: 'hung waiting for tether',
      );
      final back = WsMessage.fromJson(m.toJson()) as WsEnd;
      expect(back.aborted, isTrue);
      expect(back.abortReason, 'hung waiting for tether');
    });

    test('End wire format: aborted=false omits the field entirely', () {
      // Graceful ends are the overwhelmingly common case. Inflating
      // every event_batch wire roundtrip with `"aborted":false` would
      // be ~16 bytes per WsEnd; we omit instead.
      final j = WsEnd(testId: 't1').toJson();
      expect(j.containsKey('aborted'), isFalse);
      expect(j.containsKey('abort_reason'), isFalse);
    });

    test('Abort round-trips', () {
      final m = WsAbort(testId: 't1', reason: 'operator cancelled');
      final back = WsMessage.fromJson(m.toJson()) as WsAbort;
      expect(back.testId, 't1');
      expect(back.reason, 'operator cancelled');
    });

    test('EventBatch round-trips with multiple events', () {
      final ev = Event(
        testId: 't1',
        scenarioStep: null,
        site: 'A',
        role: 1,
        deviceId: 'd',
        deviceKind: DeviceKind.sim,
        wallTimeMs: 0,
        monotonicUs: 0,
        lamport: 0,
        eventType: EventType.localWrite,
        payload: const {},
      );
      final m = WsEventBatch(events: [ev, ev]);
      final back = WsMessage.fromJson(m.toJson()) as WsEventBatch;
      expect(back.events, hasLength(2));
      expect(back.events.first.testId, 't1');
    });

    test('fromJson throws on unknown type', () {
      expect(
        () => WsMessage.fromJson({'type': 'not-a-real-type'}),
        throwsArgumentError,
      );
    });

    // ── Operator action/query channel ─────────────────────────────────

    test('ActionRequest round-trips with params', () {
      final m = WsActionRequest(
        correlationId: '11111111-2222-3333-4444-555555555555',
        targetDeviceId: 'sim-A-1',
        kind: 'CreatePatient',
        params: const {
          'first_name': 'Ada',
          'last_name': 'Lovelace',
          'date_of_birth': '1815-12-10',
        },
      );
      final back = WsMessage.fromJson(m.toJson()) as WsActionRequest;
      expect(back.correlationId, '11111111-2222-3333-4444-555555555555');
      expect(back.targetDeviceId, 'sim-A-1');
      expect(back.kind, 'CreatePatient');
      expect(back.params['first_name'], 'Ada');
      expect(back.params['date_of_birth'], '1815-12-10');
    });

    test('ActionRequest accepts empty params', () {
      // Many actions (ForceDigest, ForceFlush) have no params — must not
      // require a non-empty object on the wire.
      final m = WsActionRequest(
        correlationId: 'cid-1',
        targetDeviceId: 'sim-B-2',
        kind: 'ForceDigest',
        params: const {},
      );
      final back = WsMessage.fromJson(m.toJson()) as WsActionRequest;
      expect(back.params, isEmpty);
    });

    test('ActionResponse round-trips success without result', () {
      // Most action responses are bare ok-true — execute() returns void.
      final m = WsActionResponse(
        correlationId: 'cid-1',
        ok: true,
      );
      final back = WsMessage.fromJson(m.toJson()) as WsActionResponse;
      expect(back.correlationId, 'cid-1');
      expect(back.ok, isTrue);
      expect(back.result, isNull);
      expect(back.error, isNull);
    });

    test('ActionResponse round-trips success with result payload', () {
      final m = WsActionResponse(
        correlationId: 'cid-1',
        ok: true,
        result: const {'patient_id': 'p-abc'},
      );
      final back = WsMessage.fromJson(m.toJson()) as WsActionResponse;
      expect(back.ok, isTrue);
      expect(back.result, isNotNull);
      expect(back.result!['patient_id'], 'p-abc');
    });

    test('ActionResponse round-trips error shape', () {
      final m = WsActionResponse(
        correlationId: 'cid-err',
        ok: false,
        error: const WsErrorBody(
          code: 'runtime_error',
          message: 'parent_row_hash mismatch',
        ),
      );
      final back = WsMessage.fromJson(m.toJson()) as WsActionResponse;
      expect(back.ok, isFalse);
      expect(back.error, isNotNull);
      expect(back.error!.code, 'runtime_error');
      expect(back.error!.message, 'parent_row_hash mismatch');
    });

    test('QueryRequest round-trips', () {
      final m = WsQueryRequest(
        correlationId: 'cid-q',
        targetDeviceId: 'phone-iphone-7e',
        kind: 'patientById',
        params: const {'patient_id': 'p-abc'},
      );
      final back = WsMessage.fromJson(m.toJson()) as WsQueryRequest;
      expect(back.correlationId, 'cid-q');
      expect(back.targetDeviceId, 'phone-iphone-7e');
      expect(back.kind, 'patientById');
      expect(back.params['patient_id'], 'p-abc');
    });

    test('QueryResponse round-trips with list result', () {
      final m = WsQueryResponse(
        correlationId: 'cid-q',
        ok: true,
        result: const {
          'rows': [
            {'patient_id': 'p1', 'first_name': 'Ada'},
            {'patient_id': 'p2', 'first_name': 'Grace'},
          ],
        },
      );
      final back = WsMessage.fromJson(m.toJson()) as WsQueryResponse;
      expect(back.ok, isTrue);
      expect(back.result!['rows'], hasLength(2));
    });

    test('QueryResponse round-trips error', () {
      final m = WsQueryResponse(
        correlationId: 'cid-q-err',
        ok: false,
        error: const WsErrorBody(code: 'bad_kind', message: 'no such query'),
      );
      final back = WsMessage.fromJson(m.toJson()) as WsQueryResponse;
      expect(back.ok, isFalse);
      expect(back.error!.code, 'bad_kind');
    });

    test('correlation_id is the only protocol-new field across the 4 types',
        () {
      // Regression guard: every new subtype carries a correlation_id —
      // it's the load-bearing mechanism the dispatcher's
      // Map<String, Completer> keys on. If a future change removes the
      // field from any subtype, dispatch breaks silently.
      final ar = WsActionRequest(
        correlationId: 'x',
        targetDeviceId: 'd',
        kind: 'k',
        params: const {},
      ).toJson();
      final aresp = WsActionResponse(correlationId: 'x', ok: true).toJson();
      final qr = WsQueryRequest(
        correlationId: 'x',
        targetDeviceId: 'd',
        kind: 'k',
        params: const {},
      ).toJson();
      final qresp = WsQueryResponse(correlationId: 'x', ok: true).toJson();
      for (final m in [ar, aresp, qr, qresp]) {
        expect(m['correlation_id'], 'x',
            reason: 'subtype $m missing correlation_id');
      }
    });

    test('error body round-trips on its own', () {
      const e = WsErrorBody(code: 'timeout', message: 'no response in 60s');
      final back = WsErrorBody.fromJson(e.toJson());
      expect(back.code, 'timeout');
      expect(back.message, 'no response in 60s');
    });

    // ── Pre-flight protocol ──────────────────────────────────────────

    test('DeviceState round-trips through .name and .fromWire()', () {
      for (final s in DeviceState.values) {
        expect(DeviceState.fromWire(s.name), s);
      }
    });

    test('DeviceState.fromWire rejects unknown strings', () {
      expect(() => DeviceState.fromWire('flailing'), throwsArgumentError);
      expect(() => DeviceState.fromWire(''), throwsArgumentError);
      expect(() => DeviceState.fromWire('PRESENT'), throwsArgumentError);
    });

    test('RoleAssignment round-trips with and without deviceId', () {
      const a = RoleAssignment(roleId: 1, kind: 'sim');
      final back = RoleAssignment.fromJson(a.toJson());
      expect(back.roleId, 1);
      expect(back.kind, 'sim');
      expect(back.deviceId, isNull);

      const b = RoleAssignment(
        roleId: 2,
        kind: 'esp32',
        deviceId: 'esp32-node-7e',
      );
      final bBack = RoleAssignment.fromJson(b.toJson());
      expect(bBack.deviceId, 'esp32-node-7e');
    });

    test('DeviceStatus round-trips every kind × state combination', () {
      // Matrix of (kind, state) — RSSI only carried when present+esp32.
      const kinds = ['sim', 'phone', 'esp32'];
      for (final k in kinds) {
        for (final s in DeviceState.values) {
          final ds = DeviceStatus(kind: k, state: s, deviceId: 'd');
          final back = DeviceStatus.fromJson(ds.toJson());
          expect(back.kind, k);
          expect(back.state, s);
          expect(back.deviceId, 'd');
          expect(back.rssi, isNull);
        }
      }
    });

    test('DeviceStatus round-trips RSSI when present', () {
      const ds = DeviceStatus(
        kind: 'esp32',
        deviceId: 'esp32-node-7e',
        state: DeviceState.present,
        rssi: -58,
      );
      final back = DeviceStatus.fromJson(ds.toJson());
      expect(back.rssi, -58);
    });

    test('DeviceStatus tolerates missing deviceId (sim slots)', () {
      // Sim slots are role-identified by index, not deviceId — they
      // surface in `devices` without one.
      const ds = DeviceStatus(kind: 'sim', state: DeviceState.present);
      final back = DeviceStatus.fromJson(ds.toJson());
      expect(back.deviceId, isNull);
    });

    test('PrepareError round-trips with and without role_id', () {
      const e = PrepareError(
        code: 'missing_esp32',
        message: 'ESP32 esp32-node-7e not seen during 5s scan',
        roleId: 2,
      );
      final back = PrepareError.fromJson(e.toJson());
      expect(back.code, 'missing_esp32');
      expect(back.roleId, 2);

      // Site-scoped errors (e.g. ble_unavailable) have no role.
      const f = PrepareError(
        code: 'ble_unavailable',
        message: 'BLE adapter off',
      );
      final fBack = PrepareError.fromJson(f.toJson());
      expect(fBack.roleId, isNull);
    });

    test('PrepareError vocabulary includes phone_unreachable (L8.6.1)', () {
      // The wire format accepts any code string; this regression test
      // pins the documented vocabulary.
      const knownCodes = {
        'missing_esp32',
        'missing_phone',
        'sim_slots_exceeded',
        'ble_unavailable',
        'permission_denied',
        'preflight_timeout',
        'phone_unreachable',
      };
      for (final c in knownCodes) {
        final e = PrepareError(code: c, message: 'x');
        expect(PrepareError.fromJson(e.toJson()).code, c);
      }
      expect(knownCodes, contains('phone_unreachable'));
    });

    test('WsPrepare round-trips with empty assignments', () {
      final m = WsPrepare(
        testId: 't9',
        assignments: const [],
        topology: RunTopology.sim,
      );
      final back = WsMessage.fromJson(m.toJson()) as WsPrepare;
      expect(back.testId, 't9');
      expect(back.assignments, isEmpty);
      expect(back.topology, RunTopology.sim);
    });

    test('WsPrepare round-trips with multi-role assignments', () {
      final m = WsPrepare(
        testId: 'baseline-conv-…',
        topology: RunTopology.hardware,
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'phone', deviceId: 'phone-A'),
          RoleAssignment(roleId: 2, kind: 'esp32', deviceId: 'esp32-7e'),
          RoleAssignment(roleId: 3, kind: 'sim'),
        ],
      );
      final back = WsMessage.fromJson(m.toJson()) as WsPrepare;
      expect(back.assignments, hasLength(3));
      expect(back.assignments[0].kind, 'phone');
      expect(back.assignments[0].deviceId, 'phone-A');
      expect(back.assignments[2].kind, 'sim');
      expect(back.assignments[2].deviceId, isNull);
    });

    test('WsPrepareResult round-trips ok=true shape', () {
      final m = WsPrepareResult(
        testId: 't9',
        ok: true,
        devices: const [
          DeviceStatus(
            kind: 'phone',
            deviceId: 'phone-A',
            state: DeviceState.present,
          ),
          DeviceStatus(
            kind: 'esp32',
            deviceId: 'esp32-7e',
            state: DeviceState.present,
            rssi: -55,
          ),
        ],
        errors: const [],
      );
      final back = WsMessage.fromJson(m.toJson()) as WsPrepareResult;
      expect(back.ok, isTrue);
      expect(back.devices, hasLength(2));
      expect(back.devices[1].rssi, -55);
      expect(back.errors, isEmpty);
    });

    test('WsPrepareResult round-trips ok=false with errors', () {
      final m = WsPrepareResult(
        testId: 't9',
        ok: false,
        devices: const [
          DeviceStatus(
            kind: 'esp32',
            deviceId: 'esp32-7e',
            state: DeviceState.missing,
          ),
        ],
        errors: const [
          PrepareError(
            code: 'missing_esp32',
            message: 'ESP32 esp32-7e not seen during 5s scan',
            roleId: 2,
          ),
        ],
      );
      final back = WsMessage.fromJson(m.toJson()) as WsPrepareResult;
      expect(back.ok, isFalse);
      expect(back.devices.first.state, DeviceState.missing);
      expect(back.errors.first.code, 'missing_esp32');
      expect(back.errors.first.roleId, 2);
    });

    test('WsPrepareResult tolerates missing devices/errors arrays', () {
      // Defensive: a buggy laptop might omit one of the arrays.
      // Parser should default to empty rather than crash so the
      // director can still surface "the laptop replied" vs.
      // "the laptop is silent".
      final json = {
        'type': 'prepare_result',
        'test_id': 't9',
        'ok': true,
        // no devices, no errors
      };
      final back = WsMessage.fromJson(json) as WsPrepareResult;
      expect(back.devices, isEmpty);
      expect(back.errors, isEmpty);
    });

    // ── RunStateSnapshot round-trips (moved to shared per L8.6.2) ────

    test('RunStateSnapshot.fromJson reverses toJson for full state', () {
      final s = RunStateSnapshot(
        testId: 't9',
        topology: RunTopology.hardware,
        scenarioStep: 'T+5s',
        startedAt: DateTime.fromMillisecondsSinceEpoch(1747929005000),
        endedAt: DateTime.fromMillisecondsSinceEpoch(1747929035000),
        aborted: true,
        abortReason: 'tether dropped',
        clockOffsetMs: 47,
      );
      final back = RunStateSnapshot.fromJson(s.toJson());
      expect(back.testId, 't9');
      expect(back.topology, RunTopology.hardware);
      expect(back.scenarioStep, 'T+5s');
      expect(back.startedAt!.millisecondsSinceEpoch, 1747929005000);
      expect(back.endedAt!.millisecondsSinceEpoch, 1747929035000);
      expect(back.aborted, isTrue);
      expect(back.abortReason, 'tether dropped');
      expect(back.clockOffsetMs, 47);
    });

    test('RunStateSnapshot.fromJson({}) round-trips to idle', () {
      // The dashboard's "no run active" rendering pattern. Pin so a
      // future change to toJson's omit-when-null behaviour doesn't
      // silently break the dashboard's idle case.
      final back = RunStateSnapshot.fromJson(const {});
      expect(back.isActive, isFalse);
      expect(back.testId, isNull);
      expect(back.topology, isNull);
      expect(back.aborted, isFalse);
    });
  });

  group('DeviceState.scheduled', () {
    test('round-trips through fromWire', () {
      expect(DeviceState.fromWire('scheduled'), DeviceState.scheduled);
    });
  });

  group('RoleAssignment.joinAtMs', () {
    test('defaults to null and omits join_at_ms when absent', () {
      final a = RoleAssignment(roleId: 1, kind: 'sim', deviceId: 'sim-A1');
      expect(a.joinAtMs, isNull);
      expect(a.toJson().containsKey('join_at_ms'), isFalse);
    });
    test('round-trips a non-null joinAtMs', () {
      final a = RoleAssignment(
          roleId: 2, kind: 'sim', deviceId: 'sim-A2', joinAtMs: 30000);
      expect(a.toJson()['join_at_ms'], 30000);
      final back = RoleAssignment.fromJson(a.toJson());
      expect(back.joinAtMs, 30000);
    });
  });

  group('WsRegister.availableEsps', () {
    test('defaults to empty and round-trips', () {
      final r = WsRegister(
        site: 'A',
        simSlots: 2,
        attachedPhones: const [],
        token: 't',
        localTimeMs: 0,
      );
      expect(r.availableEsps, isEmpty);
      final back = WsMessage.fromJson(r.toJson()) as WsRegister;
      expect(back.availableEsps, isEmpty);
    });
    test('serialises non-empty list', () {
      final r = WsRegister(
        site: 'A',
        simSlots: 2,
        attachedPhones: const [],
        token: 't',
        localTimeMs: 0,
        availableEsps: const ['esp-XX', 'esp-YY'],
      );
      expect(r.toJson()['available_esps'], ['esp-XX', 'esp-YY']);
      final back = WsMessage.fromJson(r.toJson()) as WsRegister;
      expect(back.availableEsps, ['esp-XX', 'esp-YY']);
    });
  });

  group('WsRoleJoined', () {
    test('round-trips', () {
      final m = WsRoleJoined(
          testId: 't1', roleId: 2, deviceId: 'sim-A2', joinedAtMs: 12345);
      final back = WsMessage.fromJson(m.toJson()) as WsRoleJoined;
      expect(back.testId, 't1');
      expect(back.roleId, 2);
      expect(back.deviceId, 'sim-A2');
      expect(back.joinedAtMs, 12345);
    });
  });

  group('WsRoleLeft', () {
    test('round-trips', () {
      final m = WsRoleLeft(testId: 't1', roleId: 2, reason: 'ble_failure');
      final back = WsMessage.fromJson(m.toJson()) as WsRoleLeft;
      expect(back.testId, 't1');
      expect(back.roleId, 2);
      expect(back.reason, 'ble_failure');
    });
  });
}
