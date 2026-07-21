// mobile-app/test/features/sync/proxy_ipc_messages_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/proxy_ipc_messages.dart';

void main() {
  group('ProxyIpcMessage round-trips', () {
    test('Hello', () {
      const m = HelloC2P(phoneUid: 'sim-test-1', version: 1);
      final json = m.toJson();
      expect(json['type'], 'hello');
      expect(json['phone_uid'], 'sim-test-1');
      expect(json['version'], 1);
      final back = ProxyIpcMessage.fromJson(json) as HelloC2P;
      expect(back.phoneUid, 'sim-test-1');
    });

    test('HelloAck', () {
      const m = HelloAckP2C(proxyVersion: 1);
      expect(ProxyIpcMessage.fromJson(m.toJson()), isA<HelloAckP2C>());
    });

    test('ListEsps', () {
      expect(ProxyIpcMessage.fromJson({'type': 'list_esps'}),
          isA<ListEspsC2P>());
    });

    test('EspsReply with devices', () {
      const m = EspsP2C(devices: [
        EspDevice(id: 'esp-uuid-1', name: 'ESP32-Mesh', rssi: -55),
      ]);
      final back = ProxyIpcMessage.fromJson(m.toJson()) as EspsP2C;
      expect(back.devices, hasLength(1));
      expect(back.devices.single.id, 'esp-uuid-1');
      expect(back.devices.single.rssi, -55);
    });

    test('ConnectEsp', () {
      const m = ConnectC2P(espId: 'esp-uuid-1');
      final back = ProxyIpcMessage.fromJson(m.toJson()) as ConnectC2P;
      expect(back.espId, 'esp-uuid-1');
    });

    test('DisconnectEsp', () {
      const m = DisconnectC2P(espId: 'esp-uuid-1');
      final back = ProxyIpcMessage.fromJson(m.toJson()) as DisconnectC2P;
      expect(back.espId, 'esp-uuid-1');
    });

    test('TetherStatus tethered', () {
      const m = TetherStatusP2C(
          espId: 'esp-uuid-1', status: 'tethered', rssi: -55);
      final back = ProxyIpcMessage.fromJson(m.toJson()) as TetherStatusP2C;
      expect(back.status, 'tethered');
      expect(back.rssi, -55);
    });

    test('Write carries msg_id + framed_b64', () {
      const m = WriteC2P(
          espId: 'esp-uuid-1', msgId: 'msg-abc', framedB64: 'AQID');
      final back = ProxyIpcMessage.fromJson(m.toJson()) as WriteC2P;
      expect(back.msgId, 'msg-abc');
      expect(back.framedB64, 'AQID');
    });

    test('Recv with target_phone routes to one client', () {
      const m = RecvP2C(
          espId: 'esp-uuid-1', framedB64: 'AQID', targetPhone: 'sim-test-2');
      final back = ProxyIpcMessage.fromJson(m.toJson()) as RecvP2C;
      expect(back.targetPhone, 'sim-test-2');
    });

    test('Recv with target_phone="*" is broadcast', () {
      const m = RecvP2C(
          espId: 'esp-uuid-1', framedB64: 'AQID', targetPhone: '*');
      final back = ProxyIpcMessage.fromJson(m.toJson()) as RecvP2C;
      expect(back.targetPhone, '*');
    });

    test('Error envelope', () {
      const m = ErrorP2C(
          code: 'no_esp_connected',
          message: 'must connect first',
          correlation: null);
      final back = ProxyIpcMessage.fromJson(m.toJson()) as ErrorP2C;
      expect(back.code, 'no_esp_connected');
    });

    test('Shutdown', () {
      expect(ProxyIpcMessage.fromJson({'type': 'shutdown'}),
          isA<ShutdownC2P>());
    });

    test('fromJson throws on unknown type', () {
      expect(() => ProxyIpcMessage.fromJson({'type': 'no_such'}),
          throwsArgumentError);
    });
  });
}
