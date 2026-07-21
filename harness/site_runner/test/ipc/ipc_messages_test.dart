// harness/site_runner/test/ipc/ipc_messages_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/src/ipc/ipc_messages.dart';

void main() {
  group('IpcMessage round-trips', () {
    test('HelloCmd', () {
      const m = HelloCmd(
        deviceId: 'sim-A-1',
        deviceName: 'Sim A-1',
        site: 'A',
        pinnedEspDeviceId: 'esp-XX',
      );
      final json = m.toJson();
      expect(json['type'], 'hello');
      expect(json['device_id'], 'sim-A-1');
      expect(json['pinned_esp_device_id'], 'esp-XX');
      final back = IpcMessage.fromJson(json) as HelloCmd;
      expect(back.deviceId, 'sim-A-1');
      expect(back.pinnedEspDeviceId, 'esp-XX');
    });

    test('HelloCmd omits pinnedEspDeviceId when null', () {
      const m = HelloCmd(
        deviceId: 'sim-A-1', deviceName: 'A1', site: 'A');
      expect(m.toJson().containsKey('pinned_esp_device_id'), isFalse);
    });

    test('HelloCmd with token round-trips', () {
      const m = HelloCmd(
        deviceId: 'sim-A-1',
        deviceName: 'A1',
        site: 'A',
        token: 'abc123tokenBase64==',
      );
      final json = m.toJson();
      expect(json['token'], 'abc123tokenBase64==');
      final back = IpcMessage.fromJson(json) as HelloCmd;
      expect(back.token, 'abc123tokenBase64==');
      // Omits token when null (no regression on existing callers)
      const noToken = HelloCmd(deviceId: 'sim-A-1', deviceName: 'A1', site: 'A');
      expect(noToken.toJson().containsKey('token'), isFalse);
    });

    test('ActionCmd carries correlationId, kind, params', () {
      const m = ActionCmd(
        correlationId: 'c-1',
        kind: 'CreatePatient',
        params: <String, Object?>{'patient_id': 'P1', 'first_name': 'A'},
      );
      final json = m.toJson();
      expect(json['type'], 'action');
      expect(json['correlation_id'], 'c-1');
      final back = IpcMessage.fromJson(json) as ActionCmd;
      expect(back.kind, 'CreatePatient');
      expect(back.params['patient_id'], 'P1');
    });

    test('QueryCmd parallels ActionCmd', () {
      const m = QueryCmd(
        correlationId: 'q-1', kind: 'ListPatients', params: {});
      final back = IpcMessage.fromJson(m.toJson()) as QueryCmd;
      expect(back.kind, 'ListPatients');
    });

    test('BeginTetherCmd has no fields beyond type', () {
      const m = BeginTetherCmd();
      expect(m.toJson(), {'type': 'begin_tether'});
      expect(IpcMessage.fromJson({'type': 'begin_tether'}), isA<BeginTetherCmd>());
    });

    test('ShutdownCmd', () {
      expect(IpcMessage.fromJson({'type': 'shutdown'}), isA<ShutdownCmd>());
    });

    test('ReadyResp', () {
      expect(IpcMessage.fromJson({'type': 'ready'}), isA<ReadyResp>());
    });

    test('TetherStatusEvent — tethered with peer + rssi', () {
      const m = TetherStatusEvent(
        status: 'tethered', peerId: 'esp-XX', rssi: -55);
      final back = IpcMessage.fromJson(m.toJson()) as TetherStatusEvent;
      expect(back.status, 'tethered');
      expect(back.peerId, 'esp-XX');
      expect(back.rssi, -55);
    });

    test('TetherStatusEvent — idle', () {
      const m = TetherStatusEvent(status: 'idle');
      final back = IpcMessage.fromJson(m.toJson()) as TetherStatusEvent;
      expect(back.peerId, isNull);
      expect(back.rssi, isNull);
    });

    test('ActionResp success', () {
      const m = ActionResp(
        correlationId: 'c-1', ok: true,
        result: <String, Object?>{'row_id': 'P1'});
      final back = IpcMessage.fromJson(m.toJson()) as ActionResp;
      expect(back.ok, isTrue);
      expect(back.result!['row_id'], 'P1');
      expect(back.errorCode, isNull);
    });

    test('ActionResp failure', () {
      const m = ActionResp(
        correlationId: 'c-1', ok: false,
        errorCode: 'unknown_action',
        errorMessage: 'no handler for kind=Frob');
      final back = IpcMessage.fromJson(m.toJson()) as ActionResp;
      expect(back.ok, isFalse);
      expect(back.errorCode, 'unknown_action');
      expect(back.errorMessage, contains('Frob'));
    });

    test('QueryResp success carries result map', () {
      const m = QueryResp(correlationId: 'q-1', ok: true,
        result: {'rows': [{'patient_id': 'P1'}]});
      final back = IpcMessage.fromJson(m.toJson()) as QueryResp;
      expect(((back.result!['rows']! as List).first as Map)['patient_id'], 'P1');
    });

    test('EventBatchMsg carries pre-serialised event payloads', () {
      const m = EventBatchMsg(events: [
        {'event_type': 'local_write', 'device_id': 'sim-A-1', 'lamport': 1},
      ]);
      final back = IpcMessage.fromJson(m.toJson()) as EventBatchMsg;
      expect(back.events.single['event_type'], 'local_write');
    });

    test('LogLine carries level + message', () {
      const m = LogLine(level: 'info', message: 'tether ready');
      final back = IpcMessage.fromJson(m.toJson()) as LogLine;
      expect(back.level, 'info');
      expect(back.message, 'tether ready');
    });

    test('IpcMessage.fromJson throws on unknown type', () {
      expect(() => IpcMessage.fromJson({'type': 'no_such_kind'}),
          throwsArgumentError);
    });
  });
}
