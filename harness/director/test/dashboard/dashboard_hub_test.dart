// harness/director/test/dashboard/dashboard_hub_test.dart
import 'dart:convert';
import 'dart:io';

import 'package:harness_director/src/dashboard/dashboard_hub.dart';
import 'package:harness_director/src/dashboard/runs_index.dart';
import 'package:harness_director/src/orchestration/run_registry.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

class _FakeWatcher {
  List<Map<String, Object?>> scenariosJson = const [];
}

void main() {
  group('DashboardHub', () {
    late Directory tmp;
    late RunRegistry registry;
    late _FakeWatcher watcher;
    late DashboardHub hub;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('hub-test-');
      registry = RunRegistry();
      watcher = _FakeWatcher();
      hub = DashboardHub(
        registry: registry,
        runsIndex: RunsIndex(dbDir: tmp.path),
        scenariosJsonProvider: () => watcher.scenariosJson,
      );
    });
    tearDown(() {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    test('initial snapshot pushes all four envelopes on subscribe', () {
      final sent = <String>[];
      hub.subscribe(sent.add);
      final kinds = sent
          .map((s) => (jsonDecode(s) as Map)['kind'] as String)
          .toList();
      expect(kinds,
          containsAll(['sites_update', 'scenarios_update', 'run_state', 'history_update']));
    });

    test('sites_update reflects registered laptops', () {
      registry.register(WsRegister(
        token: 't', site: 'A', simSlots: 2, attachedPhones: ['phone-A'],
      ));
      final sent = <String>[];
      hub.subscribe(sent.add);
      final sitesMsg = sent
          .map((s) => jsonDecode(s) as Map<String, Object?>)
          .firstWhere((m) => m['kind'] == 'sites_update');
      final sites = (sitesMsg['sites']! as List).cast<Map<String, Object?>>();
      expect(sites, hasLength(1));
      expect(sites.first['site'], 'A');
      expect(sites.first['sim_slots'], 2);
      expect(sites.first['attached_phones'], ['phone-A']);
      expect(sites.first['connected'], true);
    });

    test('notifySitesChanged broadcasts to all subscribers', () {
      final sentA = <String>[];
      final sentB = <String>[];
      hub.subscribe(sentA.add);
      hub.subscribe(sentB.add);
      final beforeA = sentA.length;
      final beforeB = sentB.length;

      registry.register(WsRegister(
        token: 't', site: 'A', simSlots: 1, attachedPhones: [],
      ));
      hub.notifySitesChanged();

      // One additional sites_update broadcast to each subscriber.
      expect(sentA.length, beforeA + 1);
      expect(sentB.length, beforeB + 1);
      final lastA = jsonDecode(sentA.last) as Map<String, Object?>;
      expect(lastA['kind'], 'sites_update');
    });

    test('notifyScenariosChanged broadcasts scenarios_update', () {
      final sent = <String>[];
      hub.subscribe(sent.add);
      watcher.scenariosJson = [
        {'name': 'demo', 'duration_seconds': 10, 'roles': []},
      ];
      hub.notifyScenariosChanged();
      final last = jsonDecode(sent.last) as Map<String, Object?>;
      expect(last['kind'], 'scenarios_update');
      expect((last['scenarios']! as List).single, isA<Map<String, Object?>>());
    });

    test('notifyRunState broadcasts run_state with the snapshot', () {
      final sent = <String>[];
      hub.subscribe(sent.add);
      final snapshot = RunStateSnapshot(
        testId: 't1',
        topology: RunTopology.sim,
        scenarioStep: 'setup',
        startedAt: DateTime.utc(2026, 5, 22),
        aborted: false,
      );
      hub.notifyRunState(snapshot);
      final last = jsonDecode(sent.last) as Map<String, Object?>;
      expect(last['kind'], 'run_state');
      expect((last['snapshot']! as Map)['test_id'], 't1');
    });

    test('unsubscribe removes the sink — no further broadcasts', () {
      final sent = <String>[];
      hub.subscribe(sent.add);
      hub.unsubscribe(sent.add);
      final before = sent.length;
      registry.register(WsRegister(
        token: 't', site: 'A', simSlots: 0, attachedPhones: [],
      ));
      hub.notifySitesChanged();
      expect(sent.length, before, reason: 'no further broadcasts after unsubscribe');
    });
  });
}
