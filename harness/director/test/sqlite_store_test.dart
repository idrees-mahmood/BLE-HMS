import 'dart:io';

import 'package:harness_director/director.dart';
import 'package:harness_director/src/orchestration/run_metadata.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

Event _ev(String testId, {int wallMs = 0, EventType type = EventType.localWrite}) => Event(
      testId: testId,
      scenarioStep: null,
      site: 'A',
      role: 1,
      deviceId: 'd',
      deviceKind: DeviceKind.sim,
      wallTimeMs: wallMs,
      monotonicUs: 0,
      lamport: 0,
      eventType: type,
      payload: const {'k': 'v'},
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('sqlite_store_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('SqliteStore', () {
    test('opening creates the events table with all required columns',
        () async {
      final store = SqliteStore.openForTest('test-1', dbDir: tempDir.path);
      addTearDown(store.close);
      final cols = store.columnsOfEventsTable();
      expect(cols, contains('test_id'));
      expect(cols, contains('site'));
      expect(cols, contains('device_kind'));
      expect(cols, contains('wall_time_ms'));
      expect(cols, contains('monotonic_us'));
      expect(cols, contains('lamport'));
      expect(cols, contains('event_type'));
      expect(cols, contains('payload'));
      expect(cols, contains('ingest_wall_ms'));
    });

    test('insert + count returns 1', () async {
      final store = SqliteStore.openForTest('test-2', dbDir: tempDir.path);
      addTearDown(store.close);
      store.insert(_ev('test-2'), ingestWallMs: 12345);
      expect(store.count(), 1);
    });

    test('insert sets ingest_wall_ms to the value passed in', () async {
      final store = SqliteStore.openForTest('test-3', dbDir: tempDir.path);
      addTearDown(store.close);
      store.insert(_ev('test-3'), ingestWallMs: 999);
      final rows = store.allRowsForTest();
      expect(rows.single['ingest_wall_ms'], 999);
    });

    test('payload is persisted as JSON text and read back as a Map', () async {
      final store = SqliteStore.openForTest('test-4', dbDir: tempDir.path);
      addTearDown(store.close);
      store.insert(_ev('test-4'), ingestWallMs: 1);
      final rows = store.allRowsForTest();
      expect(rows.single['payload'], '{"k":"v"}');
    });

    test('two stores for different test_ids write to separate files', () async {
      final s1 = SqliteStore.openForTest('test-A', dbDir: tempDir.path);
      addTearDown(s1.close);
      final s2 = SqliteStore.openForTest('test-B', dbDir: tempDir.path);
      addTearDown(s2.close);
      s1.insert(_ev('test-A'), ingestWallMs: 1);
      s1.insert(_ev('test-A'), ingestWallMs: 2);
      s2.insert(_ev('test-B'), ingestWallMs: 3);
      expect(s1.count(), 2);
      expect(s2.count(), 1);
      // File sanity.
      expect(File('${tempDir.path}/events_test-A.db').existsSync(), isTrue);
      expect(File('${tempDir.path}/events_test-B.db').existsSync(), isTrue);
    });

    group('SqliteStore.run_metadata', () {
      test('readRunMetadata returns null for a fresh store', () {
        final s = SqliteStore.openForTest('t1', dbDir: tempDir.path);
        addTearDown(s.close);
        expect(s.readRunMetadata(), isNull);
      });

      test('writeRunMetadata + readRunMetadata round-trips', () {
        final s = SqliteStore.openForTest('t1', dbDir: tempDir.path);
        addTearDown(s.close);
        const m = RunMetadata(
          testId: 't1',
          scenarioId: '01-baseline',
          topology: RunTopology.hardware,
          startedAtMs: 1000,
        );
        s.writeRunMetadata(m);
        expect(s.readRunMetadata(), equals(m));
      });

      test('writeRunMetadata replaces an existing row', () {
        final s = SqliteStore.openForTest('t1', dbDir: tempDir.path);
        addTearDown(s.close);
        s.writeRunMetadata(const RunMetadata(
          testId: 't1', scenarioId: 'x', topology: RunTopology.sim, startedAtMs: 1,
        ));
        s.writeRunMetadata(const RunMetadata(
          testId: 't1', scenarioId: 'y', topology: RunTopology.sim, startedAtMs: 2,
        ));
        final back = s.readRunMetadata()!;
        expect(back.scenarioId, 'y');
        expect(back.startedAtMs, 2);
      });

      test('writeRunMetadata rejects mismatched test_id', () {
        final s = SqliteStore.openForTest('t1', dbDir: tempDir.path);
        addTearDown(s.close);
        expect(
          () => s.writeRunMetadata(const RunMetadata(
            testId: 't-different',
            scenarioId: 'x',
            topology: RunTopology.sim,
            startedAtMs: 1,
          )),
          throwsArgumentError,
        );
      });

      test('markRunEnded updates end fields without touching immutable ones', () {
        final s = SqliteStore.openForTest('t1', dbDir: tempDir.path);
        addTearDown(s.close);
        s.writeRunMetadata(const RunMetadata(
          testId: 't1',
          scenarioId: 'x',
          topology: RunTopology.sim,
          startedAtMs: 1000,
        ));
        s.markRunEnded(endedAtMs: 2000, aborted: true, abortReason: 'op cancelled');
        final back = s.readRunMetadata()!;
        expect(back.startedAtMs, 1000);
        expect(back.endedAtMs, 2000);
        expect(back.aborted, isTrue);
        expect(back.abortReason, 'op cancelled');
        expect(back.scenarioId, 'x',
            reason: 'immutable fields should not be touched');
      });

      test('markRunEnded is a no-op when no row exists', () {
        final s = SqliteStore.openForTest('t1', dbDir: tempDir.path);
        addTearDown(s.close);
        s.markRunEnded(endedAtMs: 100, aborted: false);
        expect(s.readRunMetadata(), isNull);
      });
    });
  });
}
