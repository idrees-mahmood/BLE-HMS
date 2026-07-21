import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/widgets/conflict_freetext_diff.dart';

void main() {
  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: Center(child: child)));

  group('ConflictFreetextDiff', () {
    testWidgets('renders all common lines unchanged when texts are identical',
        (tester) async {
      await tester.pumpWidget(wrap(const ConflictFreetextDiff(
        mine: 'alpha\nbeta\ngamma',
        theirs: 'alpha\nbeta\ngamma',
      )));

      // All three lines come through as context (space marker).
      expect(find.text('  alpha'), findsOneWidget);
      expect(find.text('  beta'), findsOneWidget);
      expect(find.text('  gamma'), findsOneWidget);
      // No add/remove markers exist anywhere.
      expect(find.textContaining('+ '), findsNothing);
      expect(find.textContaining('− '), findsNothing);
    });

    testWidgets('mine-only line emits a "−" prefix in error colour',
        (tester) async {
      await tester.pumpWidget(wrap(const ConflictFreetextDiff(
        mine: 'shared\nmine-only',
        theirs: 'shared',
      )));

      expect(find.text('  shared'), findsOneWidget);
      expect(find.text('− mine-only'), findsOneWidget);

      final element = tester.element(find.text('− mine-only'));
      final textWidget = tester.widget<Text>(find.text('− mine-only'));
      expect(textWidget.style?.color, Theme.of(element).colorScheme.error);
    });

    testWidgets('theirs-only line emits a "+" prefix in tertiary colour',
        (tester) async {
      await tester.pumpWidget(wrap(const ConflictFreetextDiff(
        mine: 'shared',
        theirs: 'shared\ntheirs-only',
      )));

      expect(find.text('  shared'), findsOneWidget);
      expect(find.text('+ theirs-only'), findsOneWidget);

      final element = tester.element(find.text('+ theirs-only'));
      final textWidget = tester.widget<Text>(find.text('+ theirs-only'));
      expect(textWidget.style?.color, Theme.of(element).colorScheme.tertiary);
    });

    testWidgets('renders +/- markers for a per-line change in order',
        (tester) async {
      await tester.pumpWidget(wrap(const ConflictFreetextDiff(
        mine: 'L1\nL2\nL3',
        theirs: 'L1\nL2X\nL3',
      )));

      expect(find.text('  L1'), findsOneWidget);
      expect(find.text('− L2'), findsOneWidget);
      expect(find.text('+ L2X'), findsOneWidget);
      expect(find.text('  L3'), findsOneWidget);
    });

    testWidgets('diff text uses a monospaced font family', (tester) async {
      await tester.pumpWidget(wrap(const ConflictFreetextDiff(
        mine: 'one',
        theirs: 'two',
      )));

      final mineText = tester.widget<Text>(find.text('− one'));
      final theirsText = tester.widget<Text>(find.text('+ two'));
      expect(mineText.style?.fontFamily, 'monospace');
      expect(theirsText.style?.fontFamily, 'monospace');
    });
  });
}
