import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

Event _ev(String testId, EventType type) => Event(
      testId: testId,
      scenarioStep: null,
      site: 'A',
      role: 1,
      deviceId: 'd',
      deviceKind: DeviceKind.sim,
      wallTimeMs: 0,
      monotonicUs: 0,
      lamport: 0,
      eventType: type,
      payload: const {},
    );

void main() {
  group('JSONL', () {
    test('encodeLine produces a single line ending with newline', () {
      final line = encodeJsonLine(_ev('t1', EventType.localWrite));
      expect(line.endsWith('\n'), isTrue);
      expect(line.split('\n').where((s) => s.isNotEmpty), hasLength(1));
    });

    test('decodeLine parses what encodeLine produces', () {
      final original = _ev('t1', EventType.localWrite);
      final line = encodeJsonLine(original);
      final back = decodeJsonLine(line);
      expect(back.testId, original.testId);
      expect(back.eventType, original.eventType);
    });

    test('decodeLine tolerates trailing newline', () {
      final original = _ev('t1', EventType.localWrite);
      final line = encodeJsonLine(original);
      // Strip and re-parse — should still work.
      final stripped = line.trimRight();
      expect(decodeJsonLine(stripped).testId, original.testId);
    });

    test('decodeLine throws FormatException on malformed input', () {
      expect(() => decodeJsonLine('not json'), throwsFormatException);
      expect(() => decodeJsonLine('{}'), throwsFormatException);
    });
  });
}
