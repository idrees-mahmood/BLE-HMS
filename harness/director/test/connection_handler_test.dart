import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_director/director.dart';
import 'package:harness_director/src/orchestration/run_registry.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

/// Minimal in-memory transport: the connection handler reads from
/// [incoming] and writes to [outgoing]. Mirrors a WebSocket without
/// requiring an actual one to test the state machine in isolation.
class FakeChannel {
  final incoming = StreamController<String>();
  final outgoing = <String>[];

  void write(WsMessage m) {
    incoming.add(m.toJson().toString());
  }

  void writeRaw(String raw) {
    incoming.add(raw);
  }

  Future<void> close() async {
    await incoming.close();
  }
}

Event _ev(String testId, {int wallMs = 0}) => Event(
      testId: testId,
      scenarioStep: null,
      site: 'A',
      role: 1,
      deviceId: 'd',
      deviceKind: DeviceKind.sim,
      wallTimeMs: wallMs,
      monotonicUs: 0,
      lamport: 0,
      eventType: EventType.localWrite,
      payload: const {},
    );

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('handler_test_');
  });

  tearDown(() async {
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  group('ConnectionHandler', () {
    test('accepts a valid register and persists subsequent event_batch',
        () async {
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        // Pin ingestWallMs to a deterministic value so the test can
        // assert on it without timing flakiness.
        ingestWallMs: () => 1000,
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      // 1. Register.
      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 2,
        attachedPhones: const [],
        token: 'good',
      )));

      // 2. Send a batch of one event.
      incoming.add(jsonEncodeMessage(WsEventBatch(events: [_ev('t1')])));

      // 3. Close — handler should drain.
      await incoming.close();
      await done;

      final store = SqliteStore.openForTest('t1', dbDir: tempDir.path);
      addTearDown(store.close);
      expect(store.count(), 1);
      expect(store.allRowsForTest().single['ingest_wall_ms'], 1000);
    });

    test('rejects connection on bad token and never inserts', () async {
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 2,
        attachedPhones: const [],
        token: 'wrong',
      )));
      // Even though we follow up with events, they must be ignored.
      incoming.add(jsonEncodeMessage(WsEventBatch(events: [_ev('t1')])));

      await incoming.close();
      await done;

      // No DB file should exist for t1.
      expect(File('${tempDir.path}/events_t1.db').existsSync(), isFalse);
    });

    test('routes events to the store keyed by test_id', () async {
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'good',
      )));
      incoming.add(jsonEncodeMessage(WsEventBatch(events: [_ev('t1'), _ev('t1')])));
      incoming.add(jsonEncodeMessage(WsEventBatch(events: [_ev('t2')])));
      await incoming.close();
      await done;

      final s1 = SqliteStore.openForTest('t1', dbDir: tempDir.path);
      addTearDown(s1.close);
      final s2 = SqliteStore.openForTest('t2', dbDir: tempDir.path);
      addTearDown(s2.close);
      expect(s1.count(), 2);
      expect(s2.count(), 1);
    });

    test('a non-register first message rejects the connection', () async {
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      // Send EventBatch first (invalid — must Register first).
      incoming.add(jsonEncodeMessage(WsEventBatch(events: [_ev('t1')])));
      await incoming.close();
      await done;

      expect(File('${tempDir.path}/events_t1.db').existsSync(), isFalse);
    });

    test('a Ready frame after Register marks the laptop ready in the registry',
        () async {
      final registry = RunRegistry();
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
        registry: registry,
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'good',
      )));
      incoming.add(jsonEncodeMessage(WsReady(testId: 't1', site: 'A')));
      // Drive a microtask so the registry mutation observably commits
      // before we close the stream.
      await Future<void>.delayed(Duration.zero);

      expect(registry.runFor('t1'), isNotNull);
      expect(registry.runFor('t1')!.isReady('A'), isTrue);

      await incoming.close();
      await done;
    });

    test('Register adds the laptop to the registry and fires onRegistered',
        () async {
      final registry = RunRegistry();
      final registeredSites = <String>[];
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
        registry: registry,
        onRegistered: (site, _) => registeredSites.add(site),
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'good',
      )));
      await Future<void>.delayed(Duration.zero);

      expect(registry.laptopFor('A'), isNotNull);
      expect(registeredSites, ['A']);
      expect(handler.site, 'A');

      await incoming.close();
      await done;
    });

    test('on stream close, handler unregisters and fires onUnregistered',
        () async {
      final registry = RunRegistry();
      final unregisteredSites = <String>[];
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
        registry: registry,
        onUnregistered: (site, _) => unregisteredSites.add(site),
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'good',
      )));
      await incoming.close();
      await done;

      expect(registry.laptopFor('A'), isNull);
      expect(unregisteredSites, ['A']);
    });

    test('handler.send pushes a serialised WsMessage onto the outbound sink',
        () async {
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'good',
      )));
      // Yield once so the handler processes Register before send().
      await Future<void>.delayed(Duration.zero);

      // The coordinator would push Begin/Step/End through this hook.
      await handler.send(WsBegin(testId: 't1', anchorWallTimeMs: 99));
      await handler.send(WsStep(testId: 't1', step: 'phase-2'));
      await handler.send(WsEnd(testId: 't1'));

      expect(outgoing, hasLength(4));
      final ack = jsonDecode(outgoing[0]) as Map<String, Object?>;
      expect(ack['type'], 'register_ack');
      final begin = jsonDecode(outgoing[1]) as Map<String, Object?>;
      expect(begin['type'], 'begin');
      expect(begin['test_id'], 't1');
      expect(begin['anchor_wall_time_ms'], 99);
      final step = jsonDecode(outgoing[2]) as Map<String, Object?>;
      expect(step['type'], 'step');
      expect(step['step'], 'phase-2');
      final end = jsonDecode(outgoing[3]) as Map<String, Object?>;
      expect(end['type'], 'end');

      await incoming.close();
      await done;
    });

    test('existing register + event_batch flow is unchanged when registry '
        'is supplied', () async {
      final registry = RunRegistry();
      final outgoing = <String>[];
      final incoming = StreamController<String>();
      final handler = ConnectionHandler(
        token: TokenChecker(expected: 'good'),
        dbDir: tempDir.path,
        ingestWallMs: () => 1000,
        registry: registry,
      );
      final done = handler.run(
        incoming: incoming.stream,
        send: outgoing.add,
      );

      incoming.add(jsonEncodeMessage(WsRegister(
        site: 'A',
        simSlots: 1,
        attachedPhones: const [],
        token: 'good',
      )));
      incoming.add(jsonEncodeMessage(WsEventBatch(events: [_ev('t1')])));
      await incoming.close();
      await done;

      final store = SqliteStore.openForTest('t1', dbDir: tempDir.path);
      addTearDown(store.close);
      expect(store.count(), 1);
    });

    test('drops events with empty testId rather than writing them to events_.db',
        () async {
      final tmpDir = Directory.systemTemp.createTempSync('director-empty-testid-');
      addTearDown(() => tmpDir.deleteSync(recursive: true));

      final handler = ConnectionHandler(
        token: TokenChecker(expected: 't'),
        dbDir: tmpDir.path,
      );
      final outbound = <String>[];
      final incoming = StreamController<String>();
      unawaited(handler.run(
        incoming: incoming.stream,
        send: outbound.add,
      ));

      // Register.
      incoming.add(jsonEncodeMessage(WsRegister(
        token: 't', site: 'A', simSlots: 1, attachedPhones: const [],
      )));
      await Future<void>.delayed(Duration.zero);

      // Emit one event with empty testId — should be dropped.
      incoming.add(jsonEncodeMessage(WsEventBatch(events: [
        Event(
          testId: '',
          scenarioStep: null,
          site: '',
          role: null,
          deviceId: 'sim-A-1',
          deviceKind: DeviceKind.sim,
          wallTimeMs: 1000,
          monotonicUs: 1000000,
          lamport: 0,
          eventType: EventType.peerDiscovered,
          payload: const {'peer_device_id': 'esp32-N1', 'rssi': -67},
        ),
      ])));
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await incoming.close();

      // The orphan database must not exist.
      final orphan = File('${tmpDir.path}/events_.db');
      expect(orphan.existsSync(), isFalse,
          reason: 'empty testId must not create events_.db');
    });

    group('routes WsPrepareResult to onPrepareResult', () {
      test('forwards ok=true result to callback with the connection site',
          () async {
        final tmpDir = Directory.systemTemp.createTempSync('connhandler-prep-');
        addTearDown(() => tmpDir.deleteSync(recursive: true));

        // Capture prepare result calls.
        final captured = <(WsPrepareResult, String)>[];
        final handler = ConnectionHandler(
          token: TokenChecker(expected: 't'),
          dbDir: tmpDir.path,
          onPrepareResult: (r, s) => captured.add((r, s)),
        );

        final outbound = <String>[];
        final incoming = StreamController<String>();
        unawaited(handler.run(
          incoming: incoming.stream,
          send: outbound.add,
        ));

        // Register first (handler requires this before forwarding anything).
        incoming.add(jsonEncodeMessage(WsRegister(
          token: 't', site: 'A', simSlots: 0, attachedPhones: const [],
        )));
        await Future<void>.delayed(Duration.zero);

        // Send a WsPrepareResult inbound.
        final prepareResult = WsPrepareResult(
          testId: 'demo-2026-05-22T10:00:00-abcd',
          ok: true,
          devices: const [
            DeviceStatus(
                kind: 'sim', deviceId: 'sim-A-1', state: DeviceState.present),
          ],
          errors: const [],
        );
        incoming.add(jsonEncodeMessage(prepareResult));
        await Future<void>.delayed(Duration.zero);
        await incoming.close();

        expect(captured, hasLength(1));
        expect(captured.single.$1.testId, prepareResult.testId);
        expect(captured.single.$1.ok, isTrue);
        expect(captured.single.$2, 'A');
      });

      test('forwards ok=false result identically', () async {
        final tmpDir = Directory.systemTemp.createTempSync('connhandler-prep-');
        addTearDown(() => tmpDir.deleteSync(recursive: true));

        final captured = <WsPrepareResult>[];
        final handler = ConnectionHandler(
          token: TokenChecker(expected: 't'),
          dbDir: tmpDir.path,
          onPrepareResult: (r, _) => captured.add(r),
        );

        final outbound = <String>[];
        final incoming = StreamController<String>();
        unawaited(handler.run(incoming: incoming.stream, send: outbound.add));

        incoming.add(jsonEncodeMessage(WsRegister(
          token: 't', site: 'A', simSlots: 0, attachedPhones: const [],
        )));
        await Future<void>.delayed(Duration.zero);

        final failure = WsPrepareResult(
          testId: 't-fail',
          ok: false,
          devices: const [
            DeviceStatus(
                kind: 'esp32', deviceId: 'esp32-X', state: DeviceState.missing),
          ],
          errors: const [
            PrepareError(
                code: 'missing_esp32',
                message: 'not seen during 5s scan',
                roleId: 1),
          ],
        );
        incoming.add(jsonEncodeMessage(failure));
        await Future<void>.delayed(Duration.zero);
        await incoming.close();

        expect(captured, hasLength(1));
        expect(captured.single.ok, isFalse);
        expect(captured.single.errors, hasLength(1));
        expect(captured.single.errors.first.code, 'missing_esp32');
      });

      test('without a callback wired, WsPrepareResult is silently dropped',
          () async {
        final tmpDir = Directory.systemTemp.createTempSync('connhandler-prep-');
        addTearDown(() => tmpDir.deleteSync(recursive: true));

        // No onPrepareResult callback passed.
        final handler = ConnectionHandler(
          token: TokenChecker(expected: 't'),
          dbDir: tmpDir.path,
        );

        final outbound = <String>[];
        final incoming = StreamController<String>();
        unawaited(handler.run(incoming: incoming.stream, send: outbound.add));

        incoming.add(jsonEncodeMessage(WsRegister(
          token: 't', site: 'A', simSlots: 0, attachedPhones: const [],
        )));
        await Future<void>.delayed(Duration.zero);

        incoming.add(jsonEncodeMessage(WsPrepareResult(
          testId: 't', ok: true, devices: const [], errors: const [],
        )));
        await Future<void>.delayed(Duration.zero);
        await incoming.close();
        // No assertion needed — the test passes if no exception was thrown.
      });
    });
  });
}

String jsonEncodeMessage(WsMessage m) => jsonEncode(m.toJson());
