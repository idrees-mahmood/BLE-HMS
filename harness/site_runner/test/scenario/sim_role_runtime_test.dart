// Tests for `SimRoleRuntime`.
//
// Design choice: SimRoleRuntime is constructed against a `VirtualPhone`
// + a tether-status provider, not a full `SimPhoneNode`. The convenience
// factory `SimRoleRuntime.forNode(node)` wires it to a real node in
// production; tests skip the BLE stack entirely by building a
// `VirtualPhone` with a no-op transport and a static "not tethered"
// status provider. This avoids real `flutter_reactive_ble` without subclassing
// `BLEManager` (whose `FlutterReactiveBle _ble = FlutterReactiveBle()`
// field initialiser would still fail in the test sandbox).

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/scenario/sim_role_runtime.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

/// Minimal no-op transport. `SimRoleRuntime` only ever drives the
/// underlying `SyncEngine` when the node is `Tethered`; in this test
/// the status provider always returns `Idle`, so the transport's
/// outbound methods are never called.
class _NullTransport implements SyncTransport {
  final _events = StreamController<TransportEvent>.broadcast();
  @override
  Stream<TransportEvent> get events => _events.stream;
  @override
  Future<void> sendMessage(String peerDeviceId, BleMessage message) async {}
  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerDeviceId) async =>
      const PeerDeviceInfo(
        deviceId: '',
        deviceName: '',
        deviceType: 'esp32_relay',
        lamportClock: 0,
      );
  @override
  dynamic startScan() => null;
  @override
  Future<void> connectToPeer(String peerId) async {}
  @override
  Future<void> disconnect(String peerId) async {}
  @override
  Future<void> dispose() async => _events.close();
}

Future<VirtualPhone> _buildPhone(String deviceId, String deviceName) async {
  final phone = VirtualPhone(
    deviceId: deviceId,
    deviceName: deviceName,
    transport: _NullTransport(),
  );
  await phone.setup();
  return phone;
}

void main() {
  group('SimRoleRuntime', () {
    test('createPatient writes a row visible via listPatients + getPatient',
        () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      await runtime.createPatient(
        patientId: 'P1',
        firstName: 'Alpha',
        lastName: 'Smith',
      );

      final rows = await runtime.listPatients();
      expect(rows, hasLength(1));
      expect(rows.first['patient_id'], 'P1');
      expect(rows.first['first_name'], 'Alpha');
      expect(rows.first['last_name'], 'Smith');

      final single = await runtime.getPatient('P1');
      expect(single, isNotNull);
      expect(single!['patient_id'], 'P1');
      expect(single['first_name'], 'Alpha');

      final missing = await runtime.getPatient('does-not-exist');
      expect(missing, isNull);
    });

    test('editPatient updates fields visible via listPatients', () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      await runtime.createPatient(
          patientId: 'P1', firstName: 'Alpha', lastName: 'Smith');
      await runtime.editPatient('P1', firstName: 'Beta');

      final rows = await runtime.listPatients();
      expect(rows.single['first_name'], 'Beta');
    });

    test('deletePatient soft-deletes the row (no longer in listPatients)',
        () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      await runtime.createPatient(
          patientId: 'P1', firstName: 'Alpha', lastName: 'Smith');
      await runtime.deletePatient('P1');

      final rows = await runtime.listPatients();
      expect(rows, isEmpty);
    });

    test('createVital + createRecord succeed against a real patient', () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      await runtime.createPatient(
          patientId: 'P1', firstName: 'A', lastName: 'Z');
      await runtime.createVital(
        patientId: 'P1',
        heartRate: 72,
        temperature: 36.5,
      );
      // Regression: previously TestRoleRuntime.createRecord
      // omitted the non-null recordedByRole column and every insert
      // threw. Fix stamps 'sim-clinician' as the role placeholder.
      await runtime.createRecord(
        patientId: 'P1',
        recordType: 'diagnosis',
        recordData: 'Test diagnosis',
        severity: 'mild',
        status: 'active',
      );
    });

    test('forceFlush + forceDigest no-op silently when not tethered', () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      // No throw, no timeout — pure no-op.
      await runtime.forceFlush();
      await runtime.forceDigest();
      await runtime.forceFlush(maxWait: const Duration(milliseconds: 50));
    });

    test('crossRoleWaitForConvergence returns after 2s of stream quiescence',
        () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      // No writes happening — should resolve once the 2s idle window
      // elapses. Give it a generous timeout so the test isn't flaky on
      // slow CI; the actual return is driven by the 2s idle gate, not
      // the timeout.
      await runtime
          .crossRoleWaitForConvergence(const Duration(seconds: 5))
          .timeout(const Duration(seconds: 10));
    });

    test('crossRoleWaitForConvergence throws TimeoutException when busy',
        () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      // Continuous writes keep the idle window from ever opening.
      Timer? ticker;
      var i = 0;
      ticker = Timer.periodic(const Duration(milliseconds: 100), (_) async {
        await runtime.createPatient(
          patientId: 'P${i++}',
          firstName: 'busy',
          lastName: 'b',
        );
      });

      try {
        await expectLater(
          runtime
              .crossRoleWaitForConvergence(const Duration(milliseconds: 800)),
          throwsA(isA<TimeoutException>()),
        );
      } finally {
        ticker.cancel();
      }
    });

    test('listBranches returns empty list when no conflicts recorded',
        () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      await runtime.createPatient(
          patientId: 'P1', firstName: 'A', lastName: 'Z');
      final byRow = await runtime.listBranches(
        tableName: 'patients',
        rowId: 'P1',
      );
      expect(byRow, isEmpty);

      final unfiltered = await runtime.listBranches();
      expect(unfiltered, isEmpty);
    });

    test('getDigest returns a map keyed by table name', () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      await runtime.createPatient(
          patientId: 'P1', firstName: 'A', lastName: 'Z');
      final digest = await runtime.getDigest();
      expect(digest, isNotEmpty);
      // computeLocalDigests publishes one entry per syncable table.
      expect(digest.keys, containsAll(<String>['patients']));
    });

    test('getEventLog returns rows since a lamport watermark', () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 1,
        deviceId: 'sim-A1',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );

      // No sync_logs entries get written by raw CRUD — but the call
      // itself must succeed and return an empty list rather than throw.
      await runtime.createPatient(
          patientId: 'P1', firstName: 'A', lastName: 'Z');
      final rows = await runtime.getEventLog();
      expect(rows, isA<List<Map<String, Object?>>>());

      final rowsSince = await runtime.getEventLog(sinceLamport: 9999);
      expect(rowsSince, isEmpty);
    });

    test('deviceId + roleId properties round-trip', () async {
      final phone = await _buildPhone('sim-A1', 'Sim A-1');
      addTearDown(phone.teardown);
      final runtime = SimRoleRuntime.forParts(
        roleId: 7,
        deviceId: 'sim-X',
        virtualPhone: phone,
        tetherStatusProvider: () => const Idle(),
      );
      expect(runtime.deviceId, 'sim-X');
      expect(runtime.roleId, 7);
    });
  });
}
