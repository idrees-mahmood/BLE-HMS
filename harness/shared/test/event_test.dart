import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

void main() {
  group('Event', () {
    final sample = Event(
      testId: 'concurrent-edit-2026-05-10T14:30:00Z',
      scenarioStep: 'T+5s',
      site: 'A',
      role: 1,
      deviceId: 'sim-A-1',
      deviceKind: DeviceKind.sim,
      wallTimeMs: 1747929005012,
      monotonicUs: 8421337,
      lamport: 42,
      eventType: EventType.localWrite,
      payload: const {
        'table': 'patients',
        'row_id': 'P-shared',
        'action': 'edit',
      },
    );

    test('toJson / fromJson round-trip preserves all fields', () {
      final json = sample.toJson();
      final back = Event.fromJson(json);
      expect(back.testId, sample.testId);
      expect(back.scenarioStep, sample.scenarioStep);
      expect(back.site, sample.site);
      expect(back.role, sample.role);
      expect(back.deviceId, sample.deviceId);
      expect(back.deviceKind, sample.deviceKind);
      expect(back.wallTimeMs, sample.wallTimeMs);
      expect(back.monotonicUs, sample.monotonicUs);
      expect(back.lamport, sample.lamport);
      expect(back.eventType, sample.eventType);
      expect(back.payload, sample.payload);
    });

    test('scenarioStep is optional (null tolerated)', () {
      final e = Event(
        testId: 't',
        scenarioStep: null,
        site: 'A',
        role: 1,
        deviceId: 'd',
        deviceKind: DeviceKind.sim,
        wallTimeMs: 0,
        monotonicUs: 0,
        lamport: 0,
        eventType: EventType.testStarted,
        payload: const {},
      );
      final back = Event.fromJson(e.toJson());
      expect(back.scenarioStep, isNull);
    });

    test('role is optional (null tolerated, e.g. esp32 infrastructure events)', () {
      final e = Event(
        testId: 't',
        scenarioStep: null,
        site: 'A',
        role: null,
        deviceId: 'esp32-A',
        deviceKind: DeviceKind.esp32,
        wallTimeMs: 1,
        monotonicUs: 1,
        lamport: 1,
        eventType: EventType.meshForward,
        payload: const {'message_id': 'abc'},
      );
      final back = Event.fromJson(e.toJson());
      expect(back.role, isNull);
    });

    test('toJson omits ingest_wall_ms when null (set by server, not client)', () {
      final json = sample.toJson();
      expect(json.containsKey('ingest_wall_ms'), isFalse);
    });

    test('fromJson honours ingest_wall_ms when server populated it', () {
      final json = {...sample.toJson(), 'ingest_wall_ms': 1747929005020};
      final back = Event.fromJson(json);
      expect(back.ingestWallMs, 1747929005020);
    });
  });
}
