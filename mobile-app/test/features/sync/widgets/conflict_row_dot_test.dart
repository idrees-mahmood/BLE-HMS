import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/widgets/conflict_row_dot.dart';

void main() {
  group('ConflictRowDot', () {
    testWidgets('renders an invisible same-sized slot when not pending',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: ConflictRowDot(conflictPending: false),
        ),
      ));

      // No DecoratedBox / Container painted when nothing is pending —
      // the slot is just an empty SizedBox so callers don't reflow.
      expect(find.byType(DecoratedBox), findsNothing);

      // Slot still occupies the reserved 6×6 footprint for layout
      // stability.
      final size = tester.getSize(find.byType(ConflictRowDot));
      expect(size, const Size(6.0, 6.0));

      // Should not announce a conflict to assistive tech.
      expect(find.bySemanticsLabel('Has unresolved conflicts'), findsNothing);
    });

    testWidgets('renders a small coloured circle when pending', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: ConflictRowDot(conflictPending: true),
        ),
      ));

      final decorated = tester.widget<DecoratedBox>(find.descendant(
        of: find.byType(ConflictRowDot),
        matching: find.byType(DecoratedBox),
      ));
      final decoration = decorated.decoration as BoxDecoration;
      expect(decoration.shape, BoxShape.circle);
      expect(decoration.color, isNotNull);

      final size = tester.getSize(find.byType(ConflictRowDot));
      expect(size, const Size(6.0, 6.0));
    });

    testWidgets('honours custom size when pending', (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: ConflictRowDot(conflictPending: true, size: 10),
        ),
      ));

      final size = tester.getSize(find.byType(ConflictRowDot));
      expect(size, const Size(10.0, 10.0));
    });

    testWidgets('exposes accessible "Has unresolved conflicts" semantic label',
        (tester) async {
      await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
          body: ConflictRowDot(conflictPending: true),
        ),
      ));

      expect(find.bySemanticsLabel('Has unresolved conflicts'), findsOneWidget);
    });
  });
}
