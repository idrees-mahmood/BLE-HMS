import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/control/uart_event_listener.dart';

void main() {
  test('parses a normal EVENT line into an Event', () {
    final received = <Event>[];
    final listener = UartEventListener(sink: received.add);

    listener.onLine(
      'EVENT|test_id=t1|step=setup|type=mesh_forward|message_id=m1|fan_out=2|lamport=7',
    );

    expect(received, hasLength(1));
    final ev = received.single;
    expect(ev.testId, 't1');
    expect(ev.scenarioStep, 'setup');
    expect(ev.eventType, EventType.meshForward);
    expect(ev.deviceKind, DeviceKind.esp32);
    expect(ev.deviceId, 'esp32');
    expect(ev.role, isNull);
    expect(ev.lamport, 7);
    expect(ev.payload['message_id'], 'm1');
    expect(ev.payload['fan_out'], '2');
    expect(ev.payload['test_id'], 't1');
    expect(ev.payload['step'], 'setup');
    expect(() => ev.payload['x'] = 'y', throwsUnsupportedError);
  });

  test('ignores malformed lines without a type field', () {
    final received = <Event>[];
    final listener = UartEventListener(sink: received.add);

    listener.onLine('EVENT|test_id=t1|step=setup|message_id=m1');
    listener.onLine('not even an event line');
    listener.onLine('EVENT|');

    expect(received, isEmpty);
  });

  test('uses defaults when fields are missing', () {
    final received = <Event>[];
    final listener = UartEventListener(sink: received.add);

    listener.onLine('EVENT|type=peer_connect');

    expect(received, hasLength(1));
    final ev = received.single;
    expect(ev.testId, '');
    expect(ev.scenarioStep, isNull);
    expect(ev.site, '');
    expect(ev.deviceId, 'esp32');
    expect(ev.deviceKind, DeviceKind.esp32);
    expect(ev.lamport, 0);
    expect(ev.eventType, EventType.peerConnect);
    expect(ev.payload, isEmpty);
  });
}
