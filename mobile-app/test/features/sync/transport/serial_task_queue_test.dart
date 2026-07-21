// Tests for SerialTaskQueue — the per-key write serializer behind the
// BLE GATT-write flood fix (2026-06-02).
//
// Root cause it addresses: during a large reconciliation the app fires
// many concurrent `writeCharacteristicWithResponse` calls at one device;
// the Android GATT stack can't service overlapping writes and tears the
// link down with status=22 (GATT_CONN_TERMINATE_LOCAL_HOST). Serializing
// writes per device (≤1 in flight) keeps the stack happy — worst case is
// "slower", never "connection dropped".

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/transport/serial_task_queue.dart';

void main() {
  group('SerialTaskQueue', () {
    test('runs tasks for the same key serially — never overlapping', () async {
      final q = SerialTaskQueue();
      var active = 0;
      var maxActive = 0;
      final order = <int>[];

      Future<void> task(int id) => q.run('dev', () async {
            active++;
            if (active > maxActive) maxActive = active;
            await Future<void>.delayed(const Duration(milliseconds: 10));
            order.add(id);
            active--;
          });

      await Future.wait([task(1), task(2), task(3)]);

      expect(maxActive, 1, reason: 'at most one task in flight per key');
      expect(order, [1, 2, 3], reason: 'FIFO within a key');
    });

    test('runs tasks for different keys concurrently', () async {
      final q = SerialTaskQueue();
      var active = 0;
      var maxActive = 0;

      Future<void> task(String key) => q.run(key, () async {
            active++;
            if (active > maxActive) maxActive = active;
            await Future<void>.delayed(const Duration(milliseconds: 20));
            active--;
          });

      await Future.wait([task('a'), task('b'), task('c')]);

      expect(maxActive, greaterThan(1),
          reason: 'independent keys are not serialized against each other');
    });

    test('surfaces a task result to its caller', () async {
      final q = SerialTaskQueue();
      final result = await q.run('dev', () async => 42);
      expect(result, 42);
    });

    test('a failing task surfaces its error but does not break the chain',
        () async {
      final q = SerialTaskQueue();
      await expectLater(
        q.run('dev', () async => throw StateError('boom')),
        throwsStateError,
      );
      // The next task on the same key must still run.
      final result = await q.run('dev', () async => 'ok');
      expect(result, 'ok');
    });
  });
}
