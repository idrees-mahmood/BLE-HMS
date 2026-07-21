import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/widgets/conflict_count_icon.dart';

void main() {
  group('ConflictCountIcon', () {
    testWidgets('renders empty slot when count is 0', (tester) async {
      final ctrl = StreamController<int>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [
            ConflictCountIcon(countStream: ctrl.stream, onTap: () {}),
          ]),
        ),
      ));
      ctrl.add(0);
      await tester.pump();

      expect(find.byIcon(Icons.compare_arrows), findsNothing);
      // The slot is still occupied by the empty Semantics-wrapped
      // SizedBox so the action row layout is stable.
      expect(find.byType(ConflictCountIcon), findsOneWidget);
    });

    testWidgets('renders icon + "1" badge when count is 1', (tester) async {
      final ctrl = StreamController<int>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [
            ConflictCountIcon(countStream: ctrl.stream, onTap: () {}),
          ]),
        ),
      ));
      ctrl.add(1);
      await tester.pump();

      expect(find.byIcon(Icons.compare_arrows), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
    });

    testWidgets('updates badge text when stream emits new counts',
        (tester) async {
      final ctrl = StreamController<int>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [
            ConflictCountIcon(countStream: ctrl.stream, onTap: () {}),
          ]),
        ),
      ));

      ctrl.add(2);
      await tester.pumpAndSettle();
      expect(find.text('2'), findsOneWidget);
      expect(find.byIcon(Icons.compare_arrows), findsOneWidget);

      ctrl.add(5);
      await tester.pumpAndSettle();
      expect(find.text('5'), findsOneWidget);
      expect(find.text('2'), findsNothing);

      // Drops back to 0 -> icon hides again.
      ctrl.add(0);
      await tester.pumpAndSettle();
      expect(find.byIcon(Icons.compare_arrows), findsNothing);
    });

    testWidgets('tap fires onTap callback', (tester) async {
      final ctrl = StreamController<int>();
      addTearDown(ctrl.close);
      var tapped = 0;

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [
            ConflictCountIcon(
              countStream: ctrl.stream,
              onTap: () => tapped++,
            ),
          ]),
        ),
      ));
      ctrl.add(3);
      await tester.pump();

      await tester.tap(find.byIcon(Icons.compare_arrows));
      expect(tapped, 1);

      await tester.tap(find.byIcon(Icons.compare_arrows));
      expect(tapped, 2);
    });

    testWidgets('exposes plural semantic label when count > 1',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ctrl = StreamController<int>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [
            ConflictCountIcon(countStream: ctrl.stream, onTap: () {}),
          ]),
        ),
      ));
      ctrl.add(4);
      await tester.pump();

      expect(
        find.bySemanticsLabel('4 unresolved conflicts'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('exposes singular semantic label when count == 1',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ctrl = StreamController<int>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [
            ConflictCountIcon(countStream: ctrl.stream, onTap: () {}),
          ]),
        ),
      ));
      ctrl.add(1);
      await tester.pump();

      expect(
        find.bySemanticsLabel('1 unresolved conflict'),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('exposes "No unresolved conflicts" label when count == 0',
        (tester) async {
      final handle = tester.ensureSemantics();
      final ctrl = StreamController<int>();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          appBar: AppBar(actions: [
            ConflictCountIcon(countStream: ctrl.stream, onTap: () {}),
          ]),
        ),
      ));
      ctrl.add(0);
      await tester.pump();

      expect(
        find.bySemanticsLabel('No unresolved conflicts'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
