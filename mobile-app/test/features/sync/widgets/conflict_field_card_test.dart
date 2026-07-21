import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/widgets/conflict_field_card.dart';

void main() {
  Widget wrap(Widget child) =>
      MaterialApp(home: Scaffold(body: Center(child: child)));

  group('ConflictFieldCard', () {
    testWidgets('renders fieldLabel, value, and subtitle', (tester) async {
      await tester.pumpWidget(wrap(
        ConflictFieldCard(
          fieldLabel: 'firstName',
          value: 'AdaB',
          subtitle: 'from Phone-B',
          isSelected: false,
          onTap: () {},
          width: 160,
        ),
      ));

      expect(find.text('firstName'), findsOneWidget);
      expect(find.text('AdaB'), findsOneWidget);
      expect(find.text('from Phone-B'), findsOneWidget);
    });

    testWidgets('tap fires callback', (tester) async {
      var taps = 0;
      await tester.pumpWidget(wrap(
        ConflictFieldCard(
          fieldLabel: 'firstName',
          value: 'AdaB',
          isSelected: false,
          onTap: () => taps++,
          width: 160,
        ),
      ));

      await tester.tap(find.byType(ConflictFieldCard));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('selected state shows thicker border in primary colour',
        (tester) async {
      Widget build(bool selected) => wrap(
            ConflictFieldCard(
              fieldLabel: 'firstName',
              value: 'AdaB',
              isSelected: selected,
              onTap: () {},
              width: 160,
            ),
          );

      await tester.pumpWidget(build(false));
      final unselectedContainer = tester.widget<Container>(
        find.descendant(
          of: find.byType(ConflictFieldCard),
          matching: find.byType(Container),
        ),
      );
      final unselectedDecoration =
          unselectedContainer.decoration as BoxDecoration;
      final unselectedBorder = unselectedDecoration.border as Border;
      final unselectedWidth = unselectedBorder.top.width;

      await tester.pumpWidget(build(true));
      final selectedContainer = tester.widget<Container>(
        find.descendant(
          of: find.byType(ConflictFieldCard),
          matching: find.byType(Container),
        ),
      );
      final selectedDecoration = selectedContainer.decoration as BoxDecoration;
      final selectedBorder = selectedDecoration.border as Border;
      final selectedWidth = selectedBorder.top.width;

      expect(selectedWidth, greaterThan(unselectedWidth));
    });

    testWidgets('selected state has elevation > 0', (tester) async {
      await tester.pumpWidget(wrap(
        ConflictFieldCard(
          fieldLabel: 'firstName',
          value: 'AdaB',
          isSelected: true,
          onTap: () {},
          width: 160,
        ),
      ));
      final material = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(ConflictFieldCard),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(material.elevation, greaterThan(0));
    });

    testWidgets('renders empty placeholder when value is empty',
        (tester) async {
      await tester.pumpWidget(wrap(
        ConflictFieldCard(
          fieldLabel: 'firstName',
          value: '',
          isSelected: false,
          onTap: () {},
          width: 160,
        ),
      ));
      expect(find.text('(empty)'), findsOneWidget);
    });
  });

  group('ConflictAgreedFieldRow', () {
    testWidgets('renders {label}: {value} as a single row', (tester) async {
      await tester.pumpWidget(wrap(
        const ConflictAgreedFieldRow(
          fieldLabel: 'lastName',
          value: 'Lovelace',
        ),
      ));
      expect(find.text('lastName'), findsOneWidget);
      expect(find.text('Lovelace'), findsOneWidget);
    });

    testWidgets('does not have any tap interaction (no InkWell)',
        (tester) async {
      await tester.pumpWidget(wrap(
        const ConflictAgreedFieldRow(
          fieldLabel: 'lastName',
          value: 'Lovelace',
        ),
      ));
      expect(
        find.descendant(
          of: find.byType(ConflictAgreedFieldRow),
          matching: find.byType(InkWell),
        ),
        findsNothing,
      );
    });
  });
}
