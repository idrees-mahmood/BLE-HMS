// harness/site_runner/test/scenario/scenario_event_emitter_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/scenario/scenario_event_emitter.dart';

void main() {
  group('ScenarioEventEmitter', () {
    test('emits peer_connect on Tethered transition', () {
      final batches = <List<Event>>[];
      final emitter = ScenarioEventEmitter(
        testId: 't1',
        site: 'A',
        clockOffsetMs: 5,
        sink: batches.add,
      );
      emitter.recordTetherStatus(
        deviceId: 'sim-A1',
        roleId: 1,
        isTethered: true,
        peerId: 'esp-XX',
        rssi: -55,
      );
      expect(batches, hasLength(1));
      final e = batches.first.single;
      expect(e.eventType, EventType.peerConnect);
      expect(e.deviceId, 'sim-A1');
      expect(e.deviceKind, DeviceKind.sim);
      expect(e.site, 'A');
      expect(e.testId, 't1');
      expect(e.role, 1);
      expect(e.payload['peer'], 'esp-XX');
      expect(e.payload['rssi'], -55);
      // wallTimeMs = nowMs + clockOffsetMs (additive).
      expect(e.wallTimeMs > 0, isTrue);
    });

    test('emits peer_disconnect when isTethered flips false', () {
      final batches = <List<Event>>[];
      final emitter = ScenarioEventEmitter(
        testId: 't1',
        site: 'A',
        clockOffsetMs: 0,
        sink: batches.add,
      );
      emitter.recordTetherStatus(
        deviceId: 'sim-A1',
        roleId: 1,
        isTethered: true,
        peerId: 'esp-XX',
        rssi: -55,
      );
      emitter.recordTetherStatus(
        deviceId: 'sim-A1',
        roleId: 1,
        isTethered: false,
        peerId: null,
        rssi: null,
      );
      expect(batches, hasLength(2));
      expect(batches[1].single.eventType, EventType.peerDisconnect);
    });

    test('emits local_write from a LocalWriteEvent', () {
      final batches = <List<Event>>[];
      final emitter = ScenarioEventEmitter(
        testId: 't1',
        site: 'A',
        clockOffsetMs: 0,
        sink: batches.add,
      );
      emitter.recordLocalWrite(
        deviceId: 'sim-A1',
        roleId: 1,
        table: 'patient',
        rowId: 'P1',
        lamport: 3,
      );
      final e = batches.single.single;
      expect(e.eventType, EventType.localWrite);
      expect(e.payload['table'], 'patient');
      expect(e.payload['row_id'], 'P1');
      expect(e.lamport, 3);
    });

    test('emits data_update_applied from a DataUpdateEvent', () {
      final batches = <List<Event>>[];
      final emitter = ScenarioEventEmitter(
        testId: 't1',
        site: 'A',
        clockOffsetMs: 0,
        sink: batches.add,
      );
      emitter.recordDataUpdateApplied(
        deviceId: 'sim-A2',
        roleId: 2,
        table: 'patient',
        rowId: 'P1',
        lamport: 5,
        fromDeviceId: 'sim-A1',
      );
      final e = batches.single.single;
      expect(e.eventType, EventType.dataUpdateApplied);
      expect(e.payload['from_device_id'], 'sim-A1');
      expect(e.payload['table'], 'patient');
      expect(e.payload['row_id'], 'P1');
      expect(e.lamport, 5);
    });

    test('wallTimeMs adds clockOffsetMs (does not subtract)', () {
      final batches = <List<Event>>[];
      final emitter = ScenarioEventEmitter(
        testId: 't1',
        site: 'A',
        clockOffsetMs: 1000,
        sink: batches.add,
      );
      final before = DateTime.now().millisecondsSinceEpoch;
      emitter.recordLocalWrite(
        deviceId: 'sim-A1',
        roleId: 1,
        table: 'patient',
        rowId: 'P1',
        lamport: 1,
      );
      final after = DateTime.now().millisecondsSinceEpoch;
      final e = batches.single.single;
      // wallTimeMs should be >= before + 1000 and <= after + 1000.
      expect(e.wallTimeMs, greaterThanOrEqualTo(before + 1000));
      expect(e.wallTimeMs, lessThanOrEqualTo(after + 1000));
    });

    // Test D — recordRaw builds full Event envelope from a reduced map.
    group('recordRaw', () {
      test('builds local_write Event from reduced map', () {
        final batches = <List<Event>>[];
        final emitter = ScenarioEventEmitter(
          testId: 'tx',
          site: 'B',
          clockOffsetMs: 100,
          sink: batches.add,
        );
        emitter.recordRaw({
          'event_type': 'local_write',
          'device_id': 'sim-B-1',
          'role_id': 3,
          'table': 'appointment',
          'row_id': 'A7',
          'lamport': 8,
        });
        expect(batches, hasLength(1));
        final e = batches.first.single;
        expect(e.eventType, EventType.localWrite);
        expect(e.testId, 'tx');
        expect(e.site, 'B');
        expect(e.deviceId, 'sim-B-1');
        expect(e.role, 3);
        expect(e.deviceKind, DeviceKind.sim);
        expect(e.lamport, 8);
        expect(e.payload['table'], 'appointment');
        expect(e.payload['row_id'], 'A7');
        expect(e.wallTimeMs > 0, isTrue);
      });

      test('builds data_update_applied Event from reduced map', () {
        final batches = <List<Event>>[];
        final emitter = ScenarioEventEmitter(
          testId: 'ty',
          site: 'C',
          clockOffsetMs: 0,
          sink: batches.add,
        );
        emitter.recordRaw({
          'event_type': 'data_update_applied',
          'device_id': 'sim-C-2',
          'role_id': 2,
          'table': 'patient',
          'row_id': 'P9',
          'lamport': 12,
          'from_device_id': 'sim-C-1',
        });
        expect(batches, hasLength(1));
        final e = batches.first.single;
        expect(e.eventType, EventType.dataUpdateApplied);
        expect(e.payload['from_device_id'], 'sim-C-1');
        expect(e.payload['table'], 'patient');
        expect(e.payload['row_id'], 'P9');
        expect(e.lamport, 12);
      });

      test('silently drops map with unknown event_type', () {
        final batches = <List<Event>>[];
        final emitter = ScenarioEventEmitter(
          testId: 't3',
          site: 'D',
          clockOffsetMs: 0,
          sink: batches.add,
        );
        emitter.recordRaw({
          'event_type': 'no_such_event',
          'device_id': 'sim-D-1',
          'role_id': 1,
        });
        expect(batches, isEmpty);
      });

      test('silently drops map with missing event_type', () {
        final batches = <List<Event>>[];
        final emitter = ScenarioEventEmitter(
          testId: 't4',
          site: 'D',
          clockOffsetMs: 0,
          sink: batches.add,
        );
        emitter.recordRaw({'device_id': 'sim-D-1', 'role_id': 1});
        expect(batches, isEmpty);
      });
    });
  });
}
