import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/widgets/conflict_bulk_actions.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets(
    '"Keep all mine" button is always present and emits its callback',
    (tester) async {
      var mineTaps = 0;
      await tester.pumpWidget(wrap(
        ConflictBulkActions(
          branchOptions: const [],
          onSaveMerge: () {},
          onReviewLater: () {},
          onKeepMine: () => mineTaps++,
        ),
      ));
      expect(find.text('Keep all mine'), findsOneWidget);
      await tester.tap(find.text('Keep all mine'));
      expect(mineTaps, 1);
    },
  );

  testWidgets('renders one outlined button per branch and routes callbacks',
      (tester) async {
    var bTaps = 0, cTaps = 0;
    await tester.pumpWidget(wrap(
      ConflictBulkActions(
        branchOptions: [
          BranchActionLabel(label: 'Phone-B', onTap: () => bTaps++),
          BranchActionLabel(label: 'Phone-C', onTap: () => cTaps++),
        ],
        onSaveMerge: () {},
        onReviewLater: () {},
        onKeepMine: () {},
      ),
    ));

    expect(find.text('Keep all from Phone-B'), findsOneWidget);
    expect(find.text('Keep all from Phone-C'), findsOneWidget);

    await tester.tap(find.text('Keep all from Phone-B'));
    await tester.tap(find.text('Keep all from Phone-C'));
    expect(bTaps, 1);
    expect(cTaps, 1);
  });

  testWidgets('Save merge is a FilledButton (primary CTA)', (tester) async {
    await tester.pumpWidget(wrap(
      ConflictBulkActions(
        branchOptions: const [],
        onSaveMerge: () {},
        onReviewLater: () {},
        onKeepMine: () {},
      ),
    ));
    expect(find.byType(FilledButton), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(FilledButton),
        matching: find.text('Save merge'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Review later is a TextButton (least prominent)', (tester) async {
    await tester.pumpWidget(wrap(
      ConflictBulkActions(
        branchOptions: const [],
        onSaveMerge: () {},
        onReviewLater: () {},
        onKeepMine: () {},
      ),
    ));
    expect(
      find.descendant(
        of: find.byType(TextButton),
        matching: find.text('Review later'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('Save merge is disabled when enabled=false', (tester) async {
    var saved = 0;
    await tester.pumpWidget(wrap(
      ConflictBulkActions(
        branchOptions: const [],
        onSaveMerge: () => saved++,
        onReviewLater: () {},
        onKeepMine: () {},
        enabled: false,
      ),
    ));
    final btn = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(btn.onPressed, isNull);
    await tester.tap(find.text('Save merge'));
    expect(saved, 0);
  });

  testWidgets('Save merge fires its callback when enabled', (tester) async {
    var saved = 0, reviewed = 0;
    await tester.pumpWidget(wrap(
      ConflictBulkActions(
        branchOptions: const [],
        onSaveMerge: () => saved++,
        onReviewLater: () => reviewed++,
        onKeepMine: () {},
      ),
    ));
    await tester.tap(find.text('Save merge'));
    await tester.tap(find.text('Review later'));
    expect(saved, 1);
    expect(reviewed, 1);
  });
}
