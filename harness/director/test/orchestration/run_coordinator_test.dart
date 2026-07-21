import 'dart:io';

import 'package:harness_director/src/orchestration/action_scheduler.dart';
import 'package:harness_director/src/orchestration/launch_result.dart';
import 'package:harness_director/src/orchestration/run_coordinator.dart';
import 'package:harness_director/src/orchestration/run_registry.dart';
import 'package:harness_director/src/orchestration/scenario_loader.dart';
import 'package:harness_director/src/orchestration/scenario_watcher.dart';
import 'package:harness_scenarios/scenarios.dart' as sc;
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

/// Stub dbDir shared by all tests that don't invoke launch.
late Directory _dbDir;

/// Build a [RunCoordinator] with no-op stubs for the new launch
/// dependencies (tests in this file only exercise prepare/begin/step/end).
RunCoordinator _coord({
  required RunRegistry registry,
  required Map<String, LaptopChannel> channels,
}) =>
    RunCoordinator(
      registry: registry,
      channels: channels,
      scenarioLookup: (_) => null,
      dbDir: _dbDir.path,
    );

WsRegister _reg(String site) => WsRegister(
      site: site,
      simSlots: 1,
      attachedPhones: const [],
      token: 'tok',
      availableEsps: const ['esp-default'],
    );

/// Fake [LaptopChannel] that records every outgoing frame.
class FakeChannel {
  final List<WsMessage> sent = [];
  void send(WsMessage m) => sent.add(m);
}

/// Stub action whose `describe()` returns the kind/params the scheduler
/// needs. ActionScheduler never calls execute() (it only consumes
/// describe()), so this no-op body is safe.
class _StubAct extends sc.RoleAction {
  final int roleId;
  final String kind;
  const _StubAct({required this.roleId, required this.kind});
  @override
  Future<void> execute(sc.RoleRuntime runtime) async {}
  @override
  Map<String, Object?> describe() =>
      {'kind': kind, 'params': {'role_id': roleId}};
}

/// Build a metadata covering sites A and B.
ScenarioMetadata _twoSiteMeta() => ScenarioLoader.fromYamlString('''
name: two-site
roles:
  - { id: 1, site: A, kind: sim }
  - { id: 2, site: B, kind: sim }
duration_seconds: 30
''');

void main() {
  setUp(() {
    _dbDir = Directory.systemTemp.createTempSync('rc_existing_test_');
  });
  tearDown(() {
    if (_dbDir.existsSync()) _dbDir.deleteSync(recursive: true);
  });

  group('RunCoordinator', () {
    test('prepare with all sites registered + ready returns ok', () {
      final registry = RunRegistry()..register(_reg('A'))..register(_reg('B'));
      registry.markReady('A', 't1');
      registry.markReady('B', 't1');
      final coord = _coord(registry: registry, channels: const {});
      final result = coord.prepare('t1', _twoSiteMeta());
      expect(result.ok, isTrue);
      expect(result.missingSites, isEmpty);
      expect(result.notReadySites, isEmpty);
    });

    test('prepare with a missing site reports it and is not ok', () {
      final registry = RunRegistry()..register(_reg('A'));
      // No laptop for site B.
      final coord = _coord(registry: registry, channels: const {});
      final result = coord.prepare('t1', _twoSiteMeta());
      expect(result.ok, isFalse);
      expect(result.missingSites, contains('B:sim'));
    });

    test('prepare flags registered-but-not-yet-ready sites in notReadySites',
        () {
      final registry = RunRegistry()..register(_reg('A'))..register(_reg('B'));
      registry.markReady('A', 't1');
      // B never replied READY.
      final coord = _coord(registry: registry, channels: const {});
      final result = coord.prepare('t1', _twoSiteMeta());
      expect(result.ok, isFalse);
      expect(result.missingSites, isEmpty);
      expect(result.notReadySites, ['B']);
    });

    test('begin emits WsBegin to every site addressed by the scenario', () {
      final registry = RunRegistry()..register(_reg('A'))..register(_reg('B'));
      registry.markReady('A', 't1');
      registry.markReady('B', 't1');
      final chA = FakeChannel();
      final chB = FakeChannel();
      final coord = _coord(
        registry: registry,
        channels: {'A': chA.send, 'B': chB.send},
      );
      coord.prepare('t1', _twoSiteMeta());
      coord.begin('t1', 12345);
      expect(chA.sent, hasLength(1));
      expect(chB.sent, hasLength(1));
      expect(chA.sent.single, isA<WsBegin>());
      final wb = chA.sent.single as WsBegin;
      expect(wb.testId, 't1');
      expect(wb.anchorWallTimeMs, 12345);
    });

    test('a second begin for the same test_id raises StateError', () {
      final registry = RunRegistry()..register(_reg('A'))..register(_reg('B'));
      final chA = FakeChannel();
      final chB = FakeChannel();
      final coord = _coord(
        registry: registry,
        channels: {'A': chA.send, 'B': chB.send},
      );
      coord.prepare('t1', _twoSiteMeta());
      coord.begin('t1', 1);
      expect(() => coord.begin('t1', 2), throwsStateError);
    });

    test('begin called before prepare raises StateError', () {
      final registry = RunRegistry();
      final coord = _coord(registry: registry, channels: const {});
      expect(() => coord.begin('never-prepared', 1), throwsStateError);
    });

    test('step emits WsStep to every addressed site', () {
      final registry = RunRegistry()..register(_reg('A'))..register(_reg('B'));
      final chA = FakeChannel();
      final chB = FakeChannel();
      final coord = _coord(
        registry: registry,
        channels: {'A': chA.send, 'B': chB.send},
      );
      coord.prepare('t1', _twoSiteMeta());
      coord.step('t1', 'phase-2');
      expect(chA.sent.single, isA<WsStep>());
      expect((chA.sent.single as WsStep).step, 'phase-2');
      expect((chB.sent.single as WsStep).step, 'phase-2');
    });

    test(
        'after successful launch, scheduler is installed; onActionResponse '
        'routes; end() disposes', () async {
      final dbDir = _dbDir;
      final meta = ScenarioLoader.fromYamlString('''
name: sched-wire
roles:
  - { id: 1, site: A, kind: sim }
duration_seconds: 30
''');
      final scenarioObj = sc.scenario('sched-wire', (b) {
        b.role(1, site: 'A', kind: sc.RoleKind.sim);
        b.at(millis: 0).parallel([_StubAct(roleId: 1, kind: 'CreatePatient')]);
      });

      final registry = RunRegistry()..register(_reg('A'));
      final chA = FakeChannel();

      String? testIdCaptured;
      final coord = RunCoordinator(
        registry: registry,
        channels: {'A': chA.send},
        scenarioLookup: (_) => ScenarioReady(
          filePath: '/fake.dart',
          observedMtime: DateTime(2026, 6, 5),
          metadata: meta,
        ),
        scenarioBuilderLookup: (id) => id == 'sched-wire' ? scenarioObj : null,
        dbDir: dbDir.path,
        newTestId: (sid, _) {
          testIdCaptured = '$sid-fixed';
          return testIdCaptured!;
        },
      );

      final launchFuture = coord.launch('sched-wire', RunTopology.sim);
      await Future<void>.delayed(Duration.zero);

      // Reply to the prepare so launch completes the begin path.
      coord.handlePrepareResult(
        WsPrepareResult(
            testId: testIdCaptured!, ok: true, devices: [], errors: []),
        'A',
      );

      final result = await launchFuture;
      expect(result, isA<LaunchLaunched>());

      // Production no longer immediate-joins; the scheduler waits for an
      // actual WsRoleJoined. Simulate the supervisor announcing role 1
      // is ready so its T+0 action fires.
      coord.onRoleJoined(WsRoleJoined(
        testId: testIdCaptured!,
        roleId: 1,
        deviceId: 'sim-1',
        joinedAtMs: DateTime.now().millisecondsSinceEpoch,
      ));

      // Give the scheduler's Timer.run a beat so it fires its first action.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      // Scheduler exists for this test_id.
      final scheduler = coord.schedulerFor(testIdCaptured!);
      expect(scheduler, isA<ActionScheduler>(),
          reason: 'scheduler should be installed after WsBegin');

      // The scheduled action should have emitted a WsActionRequest to A.
      final reqs = chA.sent.whereType<WsActionRequest>().toList();
      expect(reqs, hasLength(1));
      final corrId = reqs.single.correlationId;

      // Route a synthetic WsActionResponse via the coordinator.
      coord.onActionResponse(
        WsActionResponse(correlationId: corrId, ok: true),
      );

      // Disposing on end() removes the scheduler from the map.
      coord.end(testIdCaptured!);
      expect(coord.schedulerFor(testIdCaptured!), isNull);
    });

    test('end emits WsEnd, clears the run, and is idempotent', () {
      final registry = RunRegistry()..register(_reg('A'))..register(_reg('B'));
      registry.markReady('A', 't1');
      final chA = FakeChannel();
      final chB = FakeChannel();
      final coord = _coord(
        registry: registry,
        channels: {'A': chA.send, 'B': chB.send},
      );
      coord.prepare('t1', _twoSiteMeta());
      coord.end('t1');
      expect(chA.sent.single, isA<WsEnd>());
      expect(chB.sent.single, isA<WsEnd>());
      expect(registry.runFor('t1'), isNull);
      // Second end is a no-op (no extra frames, no throw).
      coord.end('t1');
      expect(chA.sent, hasLength(1));
    });
  });
}
