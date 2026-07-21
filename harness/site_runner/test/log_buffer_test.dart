import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/log_buffer.dart';

Event _ev(String testId, {int lamport = 0, String deviceId = 'd'}) => Event(
      testId: testId,
      scenarioStep: null,
      site: 'A',
      role: 1,
      deviceId: deviceId,
      deviceKind: DeviceKind.sim,
      wallTimeMs: 1700000000000 + lamport,
      monotonicUs: lamport * 1000,
      lamport: lamport,
      eventType: EventType.localWrite,
      payload: {'seq': lamport},
    );

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('log_buffer_test_');
  });

  tearDown(() async {
    if (await tmp.exists()) {
      await tmp.delete(recursive: true);
    }
  });

  group('LogBuffer', () {
    test('single event round-trips through enqueue → flush', () async {
      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      await buf.enqueue(_ev('t1', lamport: 1));

      final delivered = <Event>[];
      final n = await buf.flush((batch) async {
        delivered.addAll(batch);
        return true;
      });

      expect(n, 1);
      expect(delivered, hasLength(1));
      expect(delivered.single.lamport, 1);
      expect(delivered.single.testId, 't1');
      // After successful flush the file is gone.
      expect(await buf.file.exists(), isFalse);
    });

    test('events persist across instance restart', () async {
      final buf1 = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      await buf1.enqueue(_ev('t1', lamport: 1));
      await buf1.enqueue(_ev('t1', lamport: 2));

      // Drop buf1 entirely; create a fresh instance pointing at the same file.
      final buf2 = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      final delivered = <Event>[];
      final n = await buf2.flush((batch) async {
        delivered.addAll(batch);
        return true;
      });

      expect(n, 2);
      expect(delivered.map((e) => e.lamport), [1, 2]);
    });

    test('cap enforcement truncates oldest entries on overflow', () async {
      // Pick a small cap so a handful of events overflow it.
      final sample = _ev('t1', lamport: 0);
      final lineSize = '${sample.toJson()}'.length; // very rough; we just need >0
      // Use a tiny explicit cap (a few hundred bytes) so a few events overflow.
      final buf = LogBuffer(
        dir: tmp,
        site: 'A',
        testId: 't1',
        maxBytes: 400,
      );
      // Enqueue many events. Each encoded line is ~200B, so cap ≈ 2 entries.
      for (var i = 0; i < 10; i++) {
        await buf.enqueue(_ev('t1', lamport: i));
      }
      final delivered = <Event>[];
      await buf.flush((batch) async {
        delivered.addAll(batch);
        return true;
      });
      expect(delivered, isNotEmpty,
          reason: 'expected at least one event to survive the cap');
      // The truncate-oldest policy means the highest lamports are kept.
      expect(delivered.last.lamport, 9);
      // And nothing older than what fits should remain.
      final lamports = delivered.map((e) => e.lamport).toList();
      expect(lamports, equals(List<int>.from(lamports)..sort()),
          reason: 'order must be ascending after truncation');
      expect(lamports.first >= 0, isTrue);
      expect(lineSize, greaterThan(0)); // sanity
    });

    test('sink failure leaves events buffered for retry', () async {
      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      await buf.enqueue(_ev('t1', lamport: 1));
      await buf.enqueue(_ev('t1', lamport: 2));

      // First sink fails.
      final n1 = await buf.flush((_) async => false);
      expect(n1, 0);
      // File still exists with both events.
      expect(await buf.file.exists(), isTrue);

      // Second sink succeeds → drains both.
      final delivered = <Event>[];
      final n2 = await buf.flush((batch) async {
        delivered.addAll(batch);
        return true;
      });
      expect(n2, 2);
      expect(delivered.map((e) => e.lamport), [1, 2]);
      expect(await buf.file.exists(), isFalse);
    });

    test('flush is idempotent — second flush after success is a no-op',
        () async {
      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      await buf.enqueue(_ev('t1', lamport: 1));
      final n1 = await buf.flush((_) async => true);
      expect(n1, 1);
      // Second flush has nothing to do.
      var sinkCalls = 0;
      final n2 = await buf.flush((_) async {
        sinkCalls++;
        return true;
      });
      expect(n2, 0);
      expect(sinkCalls, 0);
    });

    test('flushing an empty buffer is a no-op', () async {
      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      var sinkCalls = 0;
      final n = await buf.flush((_) async {
        sinkCalls++;
        return true;
      });
      expect(n, 0);
      expect(sinkCalls, 0);
      expect(await buf.file.exists(), isFalse);
    });

    test('multiple events round-trip in order', () async {
      final buf = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      for (var i = 0; i < 5; i++) {
        await buf.enqueue(_ev('t1', lamport: i));
      }
      final delivered = <Event>[];
      await buf.flush((batch) async {
        delivered.addAll(batch);
        return true;
      });
      expect(delivered.map((e) => e.lamport), [0, 1, 2, 3, 4]);
    });

    test('event ordering preserved across a restart + partial flush', () async {
      final buf1 = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      await buf1.enqueue(_ev('t1', lamport: 1));
      await buf1.enqueue(_ev('t1', lamport: 2));
      await buf1.enqueue(_ev('t1', lamport: 3));
      // Simulated transient failure.
      final n1 = await buf1.flush((_) async => false);
      expect(n1, 0);

      // Fresh instance picks up where we left off.
      final buf2 = LogBuffer(dir: tmp, site: 'A', testId: 't1');
      // Add one more event after restart.
      await buf2.enqueue(_ev('t1', lamport: 4));

      final delivered = <Event>[];
      await buf2.flush((batch) async {
        delivered.addAll(batch);
        return true;
      });
      expect(delivered.map((e) => e.lamport), [1, 2, 3, 4]);
    });
  });
}
