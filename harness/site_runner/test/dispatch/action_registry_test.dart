import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/dispatch/action_registry.dart';
import 'package:harness_site_runner/src/dispatch/v1_action_handlers.dart';

import '_fakes.dart';

void main() {
  group('ActionRegistry — dispatch', () {
    test('CreatePatient delegates and echoes patient_id as row_id', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreatePatient',
          params: const {
            'role_id': 1,
            'patient_id': 'P1',
            'first_name': 'Alpha',
            'last_name': 'Beta',
            'gender': 'F',
            'ward': 'A',
          },
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(res.correlationId, 'c1');
      expect(res.result, isNotNull);
      expect(res.result!['row_id'], 'P1');
      expect(fake.createPatientCalls, hasLength(1));
      final call = fake.createPatientCalls.single;
      expect(call.patientId, 'P1');
      expect(call.firstName, 'Alpha');
      expect(call.lastName, 'Beta');
      expect(call.gender, 'F');
      expect(call.ward, 'A');
    });

    test('CreatePatient with auto-id returns empty result map', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreatePatient',
          params: const {'role_id': 1, 'first_name': 'X'},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(res.result, isNotNull);
      expect(res.result, isEmpty);
    });

    test('Unknown kind returns ok=false with unknown_action code', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'NoSuchAction',
          params: const {},
        ),
        fake,
      );

      expect(res.ok, isFalse);
      expect(res.error, isNotNull);
      expect(res.error!.code, 'unknown_action');
      expect(res.error!.message, contains('NoSuchAction'));
    });

    test('Handler exception returns ok=false with handler_error code',
        () async {
      final fake = FakeRuntimeFacade(throwOnCreate: true);
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreatePatient',
          params: const {'role_id': 1, 'first_name': 'X'},
        ),
        fake,
      );

      expect(res.ok, isFalse);
      expect(res.error, isNotNull);
      expect(res.error!.code, 'handler_error');
      expect(res.error!.message, contains('boom'));
    });

    test('EditPatient passes patient_id positionally + named fields', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'EditPatient',
          params: const {
            'role_id': 1,
            'patient_id': 'P1',
            'first_name': 'NewName',
          },
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.editPatientCalls, hasLength(1));
      expect(fake.editPatientCalls.single.patientId, 'P1');
      expect(fake.editPatientCalls.single.firstName, 'NewName');
    });

    test('DeletePatient passes patient_id', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'DeletePatient',
          params: const {'role_id': 1, 'patient_id': 'P1'},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.deletePatientCalls.single, 'P1');
    });

    test('CreateRecord echoes record_id when present', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreateRecord',
          params: const {
            'role_id': 1,
            'patient_id': 'P1',
            'record_type': 'note',
            'record_id': 'R1',
            'record_data': 'hello',
            'severity': 'low',
            'status': 'open',
          },
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(res.result!['row_id'], 'R1');
      expect(fake.createRecordCalls.single.patientId, 'P1');
      expect(fake.createRecordCalls.single.recordType, 'note');
      expect(fake.createRecordCalls.single.recordData, 'hello');
      expect(fake.createRecordCalls.single.severity, 'low');
      expect(fake.createRecordCalls.single.status, 'open');
    });

    test('EditRecord passes record_id + optional fields', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'EditRecord',
          params: const {
            'role_id': 1,
            'record_id': 'R1',
            'status': 'closed',
          },
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.editRecordCalls.single.recordId, 'R1');
      expect(fake.editRecordCalls.single.status, 'closed');
      expect(fake.editRecordCalls.single.severity, isNull);
    });

    test('CreateVital echoes vital_id + passes numeric fields', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreateVital',
          params: const {
            'role_id': 1,
            'patient_id': 'P1',
            'vital_id': 'V1',
            'temperature': 37.2,
            'heart_rate': 80,
            'systolic_bp': 120,
            'diastolic_bp': 80,
          },
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(res.result!['row_id'], 'V1');
      final call = fake.createVitalCalls.single;
      expect(call.patientId, 'P1');
      expect(call.vitalId, 'V1');
      expect(call.temperature, 37.2);
      expect(call.heartRate, 80);
      expect(call.systolicBp, 120);
      expect(call.diastolicBp, 80);
    });

    test('CreateVital with auto-id returns empty result map', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'CreateVital',
          params: const {
            'role_id': 1,
            'patient_id': 'P1',
            'heart_rate': 70,
          },
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(res.result, isEmpty);
    });

    test('ResolveConflict passes the four params through', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'ResolveConflict',
          params: const {
            'role_id': 1,
            'table_name': 'patient',
            'row_id': 'P1',
            'winning_branch_id': 'b-1',
          },
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.resolveCalls.single.tableName, 'patient');
      expect(fake.resolveCalls.single.rowId, 'P1');
      expect(fake.resolveCalls.single.winningBranchId, 'b-1');
    });

    test('ForceFlush dispatches and threads max_wait_ms when present',
        () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'ForceFlush',
          params: const {'role_id': 1, 'max_wait_ms': 500},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.forceFlushCalls, 1);
      expect(fake.lastForceFlushMaxWait, const Duration(milliseconds: 500));
    });

    test('ForceDigest dispatches without max_wait_ms', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'ForceDigest',
          params: const {'role_id': 1},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.forceDigestCalls, 1);
      expect(fake.lastForceDigestMaxWait, isNull);
    });

    test('WaitForConvergence threads required timeout_ms', () async {
      final fake = FakeRuntimeFacade();
      final reg = ActionRegistry();
      registerV1ActionHandlers(reg);

      final res = await reg.dispatch(
        WsActionRequest(
          correlationId: 'c1',
          targetDeviceId: 'sim-A1',
          kind: 'WaitForConvergence',
          params: const {'role_id': 1, 'timeout_ms': 1500},
        ),
        fake,
      );

      expect(res.ok, isTrue);
      expect(fake.waitConvergenceCalls, 1);
      expect(
        fake.lastWaitConvergenceTimeout,
        const Duration(milliseconds: 1500),
      );
    });

    test('knows() reflects registered handlers', () {
      final reg = ActionRegistry();
      expect(reg.knows('CreatePatient'), isFalse);
      registerV1ActionHandlers(reg);
      expect(reg.knows('CreatePatient'), isTrue);
      expect(reg.knows('NoSuchAction'), isFalse);
    });
  });
}
