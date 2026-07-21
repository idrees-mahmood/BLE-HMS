import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/ui/run_state_panel.dart';

void main() {
  group('RunStatePanel', () {
    testWidgets('idle snapshot renders "No run active"', (tester) async {
      final ctrl = StreamController<RunStateSnapshot>.broadcast();
      addTearDown(ctrl.close);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RunStatePanel(
            snapshots: ctrl.stream,
            initial: RunStateSnapshot.idle(),
          ),
        ),
      ));
      expect(find.text('No run active.'), findsOneWidget);
    });

    testWidgets('active run renders testId, topology badge, step',
        (tester) async {
      final ctrl = StreamController<RunStateSnapshot>.broadcast();
      addTearDown(ctrl.close);
      final initial = RunStateSnapshot(
        testId: 'baseline-conv-1',
        topology: RunTopology.hardware,
        scenarioStep: 'T+5s',
        startedAt: DateTime.now(),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RunStatePanel(
            snapshots: ctrl.stream,
            initial: initial,
          ),
        ),
      ));

      expect(find.text('baseline-conv-1'), findsOneWidget);
      expect(find.text('HARDWARE'), findsOneWidget);
      expect(find.text('T+5s'), findsOneWidget);
    });

    testWidgets('aborted run surfaces abortReason', (tester) async {
      final ctrl = StreamController<RunStateSnapshot>.broadcast();
      addTearDown(ctrl.close);
      final initial = RunStateSnapshot(
        testId: 't9',
        topology: RunTopology.hardware,
        scenarioStep: 'T+5s',
        startedAt: DateTime.now(),
        endedAt: DateTime.now(),
        aborted: true,
        abortReason: 'tether dropped',
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RunStatePanel(
            snapshots: ctrl.stream,
            initial: initial,
          ),
        ),
      ));
      expect(find.text('tether dropped'), findsOneWidget);
      // Aborted label appears as a left-hand row label too.
      expect(find.text('Aborted'), findsOneWidget);
    });

    testWidgets('topology badge text changes between sim/hardware/hybrid',
        (tester) async {
      // Pump a fresh widget per topology with a UniqueKey so the
      // State gets re-initialized each time (otherwise the initial-
      // snapshot read in initState is skipped on re-pump and the
      // panel keeps the first topology). Stream emission is the
      // alternative; both pin the same invariant.
      final ctrl = StreamController<RunStateSnapshot>.broadcast();
      addTearDown(ctrl.close);

      for (final t in [
        RunTopology.sim,
        RunTopology.hardware,
        RunTopology.hybrid,
      ]) {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: RunStatePanel(
              key: ValueKey('topology-${t.name}'),
              snapshots: ctrl.stream,
              initial: RunStateSnapshot(
                testId: 't',
                topology: t,
                scenarioStep: 's',
                startedAt: DateTime.now(),
              ),
              elapsedTickInterval: const Duration(seconds: 60),
            ),
          ),
        ));
        expect(find.text(t.name.toUpperCase()), findsOneWidget);
      }
      // Tear down ticker.
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('elapsed time advances on tick when run is active',
        (tester) async {
      final ctrl = StreamController<RunStateSnapshot>.broadcast();
      addTearDown(ctrl.close);
      final initial = RunStateSnapshot(
        testId: 't9',
        topology: RunTopology.sim,
        scenarioStep: 'T+5s',
        startedAt: DateTime.now().subtract(const Duration(seconds: 10)),
      );
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RunStatePanel(
            snapshots: ctrl.stream,
            initial: initial,
            elapsedTickInterval: const Duration(milliseconds: 50),
          ),
        ),
      ));
      // Started 10s ago → format MM:SS = 00:10 (or one more depending
      // on timing slack). Pin the regex.
      await tester.pump(const Duration(milliseconds: 100));
      final elapsedFinder = find.textContaining(RegExp(r'00:1\d'));
      expect(elapsedFinder, findsOneWidget);

      // Tear down to cancel the ticker.
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('stream emission updates the panel', (tester) async {
      final ctrl = StreamController<RunStateSnapshot>.broadcast();
      addTearDown(ctrl.close);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: RunStatePanel(
            snapshots: ctrl.stream,
            initial: RunStateSnapshot.idle(),
          ),
        ),
      ));
      expect(find.text('No run active.'), findsOneWidget);

      ctrl.add(RunStateSnapshot(
        testId: 't9',
        topology: RunTopology.sim,
        scenarioStep: 'setup',
        startedAt: DateTime.now(),
      ));
      await tester.pump();
      expect(find.text('No run active.'), findsNothing);
      expect(find.text('t9'), findsOneWidget);
    });
  });
}
