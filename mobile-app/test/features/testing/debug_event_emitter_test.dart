import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';
import 'package:hms_offline/features/testing/test_mode_service.dart';

void main() {
  group('DebugEventEmitter', () {
    test('emits envelope with test_id/step/payload when service is active',
        () {
      final svc = TestModeService()..begin(testId: 't1', step: 'setup');
      final captured = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: svc, sink: captured.add);

      emitter.emit(
        eventType: 'data_update_sent',
        lamport: 42,
        payload: {'peer': 'phone-b', 'count': 3},
      );

      expect(captured, hasLength(1));
      final ev = captured.single;
      expect(ev['test_id'], 't1');
      expect(ev['scenario_step'], 'setup');
      expect(ev['event_type'], 'data_update_sent');
      expect(ev['lamport'], 42);
      expect(ev['payload'], {'peer': 'phone-b', 'count': 3});
      expect(ev['wall_time_ms'], isA<int>());
    });

    test('is a no-op when test mode is inactive', () {
      final svc = TestModeService();
      final captured = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: svc, sink: captured.add);

      emitter.emit(
        eventType: 'data_update_sent',
        lamport: 1,
        payload: const {},
      );

      expect(captured, isEmpty);
    });

    test('reflects updated step after updateStep()', () {
      final svc = TestModeService()..begin(testId: 't1', step: 'setup');
      final captured = <Map<String, Object?>>[];
      final emitter = DebugEventEmitter(service: svc, sink: captured.add);

      emitter.emit(eventType: 'a', lamport: 1, payload: const {});
      svc.updateStep('T+5s');
      emitter.emit(eventType: 'b', lamport: 2, payload: const {});

      expect(captured.map((e) => e['scenario_step']).toList(),
          ['setup', 'T+5s']);
      expect(captured.map((e) => e['event_type']).toList(), ['a', 'b']);
    });
  });
}
