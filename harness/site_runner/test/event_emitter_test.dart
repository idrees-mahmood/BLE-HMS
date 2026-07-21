// harness/site_runner/test/event_emitter_test.dart
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/event_emitter.dart';

void main() {
  group('EventEmitter', () {
    test('produces events with correct envelope from current run state',
        () {
      final emitted = <Event>[];
      final em = EventEmitter(
        site: 'A',
        deviceId: 'sim-A-1',
        deviceKind: DeviceKind.sim,
        sink: emitted.add,
      )..updateRun(testId: 't1', step: 'T+5s', role: 1);

      em.emit(
        eventType: EventType.localWrite,
        lamport: 42,
        payload: const {'row_id': 'P-shared'},
      );

      expect(emitted, hasLength(1));
      final e = emitted.single;
      expect(e.testId, 't1');
      expect(e.scenarioStep, 'T+5s');
      expect(e.site, 'A');
      expect(e.role, 1);
      expect(e.deviceId, 'sim-A-1');
      expect(e.deviceKind, DeviceKind.sim);
      expect(e.eventType, EventType.localWrite);
      expect(e.payload['row_id'], 'P-shared');
      expect(e.lamport, 42);
    });

    test('emit before updateRun is a no-op (or yields a sentinel test_id)',
        () {
      final emitted = <Event>[];
      final em = EventEmitter(
        site: 'A',
        deviceId: 'sim-A-1',
        deviceKind: DeviceKind.sim,
        sink: emitted.add,
      );
      em.emit(
        eventType: EventType.localWrite,
        lamport: 1,
        payload: const {},
      );
      // Either drop silently or use a default placeholder; whichever
      // the impl chose, the crucial thing is it doesn't crash and
      // doesn't mis-attribute to a real test.
      if (emitted.isNotEmpty) {
        expect(emitted.single.testId, isNot(equals('')));
      }
    });
  });
}
