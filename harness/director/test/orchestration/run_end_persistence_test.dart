import 'dart:async';
import 'dart:io';

import 'package:harness_director/src/orchestration/launch_result.dart';
import 'package:harness_director/src/orchestration/run_coordinator.dart';
import 'package:harness_director/src/orchestration/run_registry.dart';
import 'package:harness_director/src/orchestration/scenario_loader.dart';
import 'package:harness_director/src/orchestration/scenario_watcher.dart';
import 'package:harness_director/src/sqlite_store.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

WsRegister _reg(String site) => WsRegister(
      site: site,
      simSlots: 1,
      attachedPhones: const [],
      token: 'tok',
      availableEsps: const ['esp-default'],
    );

/// Build a [ScenarioReady] wrapping [meta].
ScenarioEntry _readyEntry(ScenarioMetadata meta) => ScenarioReady(
      filePath: '/fake/path.dart',
      observedMtime: DateTime(2026, 5, 22),
      metadata: meta,
    );

/// Capture channel — records every [WsMessage] pushed over it.
class FakeChannel {
  final List<WsMessage> sent = [];
  void send(WsMessage m) => sent.add(m);

  List<T> ofType<T extends WsMessage>() => sent.whereType<T>().toList();
}

void main() {
  late Directory tempDir;
  late RunRegistry registry;
  late RunCoordinator coordinator;
  late Map<String, FakeChannel> channels;

  const testScenarioJson = '''
{
  "name": "end-test",
  "description": "end-test",
  "duration_seconds": 10,
  "roles": [{"id": 1, "site": "A", "kind": "sim"}],
  "fault_plan": [], "seed_plan": [], "expected_assertions": [],
  "budgets": {}
}
''';

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('run_end_');
    registry = RunRegistry();
    channels = {
      'A': FakeChannel(),
    };
    final metadata = ScenarioLoader.fromJsonString(testScenarioJson);
    coordinator = RunCoordinator(
      registry: registry,
      channels: {
        'A': channels['A']!.send,
      },
      scenarioLookup: (name) {
        if (name == 'end-test') {
          return _readyEntry(metadata);
        }
        return null;
      },
      dbDir: tempDir.path,
      nowMs: () => 1000,
      prepareTimeoutMs: 100,
    );
  });

  tearDown(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  group('run end persistence', () {
    test('end() writes ended_at_ms to SQLite and clears activeTestId',
        () async {
      registry.register(_reg('A'));

      final launchFuture = coordinator.launch('end-test', RunTopology.sim);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // Extract testId from the WsPrepare that was sent to site A
      final wsPrepare = channels['A']!.ofType<WsPrepare>().first;
      final testId = wsPrepare.testId;

      // Prepare the coordinator for this test (needed to populate _sitesByTest)
      final metadata = ScenarioLoader.fromJsonString(testScenarioJson);
      coordinator.prepare(testId, metadata);

      coordinator.handlePrepareResult(
        WsPrepareResult(
            testId: testId, ok: true, devices: const [], errors: const []),
        'A',
      );

      final result = await launchFuture;
      expect(result, isA<LaunchLaunched>());
      expect(registry.activeTestId, testId);

      coordinator.end(testId);

      expect(registry.activeTestId, isNull,
          reason: 'end() must clear activeTestId');

      final store = SqliteStore.openForTest(testId, dbDir: tempDir.path);
      final meta = store.readRunMetadata();
      store.close();
      expect(meta, isNotNull);
      expect(meta!.endedAtMs, isNotNull,
          reason: 'end() must write ended_at_ms to SQLite');
      expect(meta.aborted, isFalse);
    });

    test('end() sends WsEnd to all addressed sites', () async {
      registry.register(_reg('A'));

      final launchFuture = coordinator.launch('end-test', RunTopology.sim);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final wsPrepare = channels['A']!.ofType<WsPrepare>().first;
      final testId = wsPrepare.testId;

      // Prepare the coordinator for this test
      final metadata = ScenarioLoader.fromJsonString(testScenarioJson);
      coordinator.prepare(testId, metadata);

      coordinator.handlePrepareResult(
        WsPrepareResult(
            testId: testId, ok: true, devices: const [], errors: const []),
        'A',
      );

      final result = await launchFuture;
      expect(result, isA<LaunchLaunched>());

      // Record initial end message count
      final endMessagesBeforeEnd = channels['A']!.ofType<WsEnd>().length;

      coordinator.end(testId);

      final endMessages = channels['A']!.ofType<WsEnd>();
      expect(endMessages.length, endMessagesBeforeEnd + 1,
          reason: 'end() should send exactly one WsEnd message');
      expect(endMessages.last.testId, testId);
    });

    test('end() fires onRunStateChange callback', () async {
      registry.register(_reg('A'));

      final stateChanges = <RunStateSnapshot>[];
      coordinator.onRunStateChange = (snapshot) => stateChanges.add(snapshot);

      final launchFuture = coordinator.launch('end-test', RunTopology.sim);
      await Future<void>.delayed(const Duration(milliseconds: 50));

      final wsPrepare = channels['A']!.ofType<WsPrepare>().first;
      final testId = wsPrepare.testId;

      // Prepare the coordinator for this test
      final metadata = ScenarioLoader.fromJsonString(testScenarioJson);
      coordinator.prepare(testId, metadata);

      coordinator.handlePrepareResult(
        WsPrepareResult(
            testId: testId, ok: true, devices: const [], errors: const []),
        'A',
      );

      final result = await launchFuture;
      expect(result, isA<LaunchLaunched>());

      // Clear to isolate the end() call
      stateChanges.clear();

      coordinator.end(testId);

      expect(stateChanges, hasLength(1));
      expect(stateChanges.first.testId, testId);
      expect(stateChanges.first.scenarioStep, 'ended');
    });
  });
}
