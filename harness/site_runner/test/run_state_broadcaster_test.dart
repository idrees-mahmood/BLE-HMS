import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/run_state_broadcaster.dart';

void main() {
  group('RunStateBroadcaster', () {
    late StreamController<WsMessage> inbound;
    late int? skew;
    late RunStateBroadcaster broadcaster;

    setUp(() {
      inbound = StreamController<WsMessage>.broadcast();
      skew = null;
      broadcaster = RunStateBroadcaster(
        inbound: inbound.stream,
        clockOffsetMsProvider: () => skew,
        wallClock: () => DateTime.utc(2026, 5, 21, 12, 0, 0),
      );
    });

    tearDown(() async {
      await broadcaster.dispose();
      await inbound.close();
    });

    test('initial state is idle (no run)', () {
      expect(broadcaster.current.isActive, isFalse);
      expect(broadcaster.current.testId, isNull);
      expect(broadcaster.current.topology, isNull);
    });

    test('WsBegin transitions to active run', () async {
      final captured = <RunStateSnapshot>[];
      final sub = broadcaster.snapshots.listen(captured.add);

      inbound.add(WsBegin(
        testId: 't9',
        anchorWallTimeMs: 1700000000000,
        topology: RunTopology.hardware,
      ));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      expect(broadcaster.current.isActive, isTrue);
      expect(broadcaster.current.testId, 't9');
      expect(broadcaster.current.topology, RunTopology.hardware);
      expect(broadcaster.current.scenarioStep, 'setup');
      expect(broadcaster.current.startedAt, isNotNull);
    });

    test('WsStep updates scenario step on an active run', () async {
      inbound.add(WsBegin(testId: 't9', anchorWallTimeMs: 0));
      await Future<void>.delayed(Duration.zero);

      inbound.add(WsStep(testId: 't9', step: 'T+5s'));
      await Future<void>.delayed(Duration.zero);

      expect(broadcaster.current.scenarioStep, 'T+5s');
      expect(broadcaster.current.isActive, isTrue);
    });

    test('WsStep is ignored when no run is active (defensive)', () async {
      // No WsBegin first. Director misbehaviour: emit a stray Step.
      inbound.add(WsStep(testId: 't9', step: 'T+5s'));
      await Future<void>.delayed(Duration.zero);

      expect(broadcaster.current.isActive, isFalse);
      expect(broadcaster.current.scenarioStep, isNull);
    });

    test('WsEnd (graceful) sets endedAt and aborted=false', () async {
      inbound.add(WsBegin(testId: 't9', anchorWallTimeMs: 0));
      await Future<void>.delayed(Duration.zero);

      inbound.add(WsEnd(testId: 't9'));
      await Future<void>.delayed(Duration.zero);

      expect(broadcaster.current.isActive, isFalse);
      expect(broadcaster.current.endedAt, isNotNull);
      expect(broadcaster.current.aborted, isFalse);
      expect(broadcaster.current.abortReason, isNull);
    });

    test('WsEnd (aborted) preserves the abort reason', () async {
      inbound.add(WsBegin(testId: 't9', anchorWallTimeMs: 0));
      await Future<void>.delayed(Duration.zero);

      inbound.add(WsEnd(
        testId: 't9',
        aborted: true,
        abortReason: 'hung waiting for tether',
      ));
      await Future<void>.delayed(Duration.zero);

      expect(broadcaster.current.aborted, isTrue);
      expect(broadcaster.current.abortReason, 'hung waiting for tether');
    });

    test('clock skew flows through into snapshots', () async {
      // Pre-Begin: skew unknown.
      expect(broadcaster.current.clockOffsetMs, isNull);

      // Skew lands (e.g. WsRegisterAck arrived) — provider returns 47.
      skew = 47;

      // Republish so the UI sees it without waiting for the next
      // run-lifecycle event.
      broadcaster.republish();
      expect(broadcaster.current.clockOffsetMs, 47);

      // WsBegin captures the current skew at run-start time.
      inbound.add(WsBegin(testId: 't9', anchorWallTimeMs: 0));
      await Future<void>.delayed(Duration.zero);
      expect(broadcaster.current.clockOffsetMs, 47);
    });

    test('snapshots are emitted on every state transition', () async {
      final captured = <RunStateSnapshot>[];
      final sub = broadcaster.snapshots.listen(captured.add);

      inbound.add(WsBegin(testId: 't9', anchorWallTimeMs: 0));
      inbound.add(WsStep(testId: 't9', step: 'T+5s'));
      inbound.add(WsStep(testId: 't9', step: 'T+10s'));
      inbound.add(WsEnd(testId: 't9'));
      await Future<void>.delayed(Duration.zero);
      await sub.cancel();

      // Stream is broadcast: we should see one snapshot per state
      // change emitted after subscription started. 4 transitions =
      // 4 snapshots (idle was already published before subscribe).
      expect(captured, hasLength(4));
      expect(captured[0].scenarioStep, 'setup');
      expect(captured[1].scenarioStep, 'T+5s');
      expect(captured[2].scenarioStep, 'T+10s');
      expect(captured[3].isActive, isFalse);
    });

    test('toJson omits absent fields and surfaces aborted+reason', () {
      final s = RunStateSnapshot(
        testId: 't9',
        topology: RunTopology.hardware,
        scenarioStep: 'T+5s',
        startedAt: DateTime.utc(2026, 5, 21, 12, 0, 0),
        endedAt: DateTime.utc(2026, 5, 21, 12, 5, 0),
        aborted: true,
        abortReason: 'tether dropped',
        clockOffsetMs: 47,
      );
      final j = s.toJson();
      expect(j['test_id'], 't9');
      expect(j['topology'], 'hardware');
      expect(j['scenario_step'], 'T+5s');
      expect(j['aborted'], isTrue);
      expect(j['abort_reason'], 'tether dropped');
      expect(j['clock_offset_ms'], 47);
    });

    test('toJson on an idle snapshot is essentially empty', () {
      // No active run, no skew known: every conditional field is
      // omitted. Pin this so the dashboard's "no run" rendering can
      // treat an empty object as "idle" rather than having to check
      // every individual field.
      final j = RunStateSnapshot.idle().toJson();
      expect(j.containsKey('test_id'), isFalse);
      expect(j.containsKey('topology'), isFalse);
      expect(j.containsKey('aborted'), isFalse);
    });

    test('new run after end transitions back through idle and active',
        () async {
      inbound.add(WsBegin(testId: 't9', anchorWallTimeMs: 0));
      await Future<void>.delayed(Duration.zero);
      inbound.add(WsEnd(testId: 't9'));
      await Future<void>.delayed(Duration.zero);
      expect(broadcaster.current.isActive, isFalse);

      // Second run.
      inbound.add(WsBegin(
        testId: 't10',
        anchorWallTimeMs: 0,
        topology: RunTopology.sim,
      ));
      await Future<void>.delayed(Duration.zero);

      expect(broadcaster.current.testId, 't10');
      expect(broadcaster.current.topology, RunTopology.sim);
      expect(broadcaster.current.endedAt, isNull);
      expect(broadcaster.current.isActive, isTrue);
    });
  });
}
