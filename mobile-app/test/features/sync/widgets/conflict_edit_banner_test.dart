import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/widgets/conflict_edit_banner.dart';

void main() {
  group('ConflictEditBanner', () {
    testWidgets('renders branch count and is tappable', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConflictEditBanner(
              branchCount: 2,
              onReview: () => taps++,
            ),
          ),
        ),
      );

      expect(find.textContaining('2 unresolved'), findsOneWidget);
      expect(find.byType(ConflictEditBanner), findsOneWidget);

      // Tap an area outside the close icon — the InkWell wrapping the
      // Row body. We use the compare_arrows icon as a hit-test target.
      await tester.tap(find.byIcon(Icons.compare_arrows));
      expect(taps, 1);
    });

    testWidgets('dismiss hides the banner for the lifetime of the widget',
        (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConflictEditBanner(branchCount: 1, onReview: () {}),
          ),
        ),
      );

      expect(find.byIcon(Icons.compare_arrows), findsOneWidget);
      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();

      // After dismissal the banner collapses to a SizedBox.shrink — none
      // of its content (icon, text) should remain on-screen.
      expect(find.byIcon(Icons.compare_arrows), findsNothing);
      expect(find.textContaining('unresolved'), findsNothing);
    });

    testWidgets('close button does NOT trigger onReview', (tester) async {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConflictEditBanner(
              branchCount: 3,
              onReview: () => taps++,
            ),
          ),
        ),
      );

      await tester.tap(find.byIcon(Icons.close));
      await tester.pump();
      expect(taps, 0);
    });

    testWidgets('renders correct count for 3 branches', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConflictEditBanner(branchCount: 3, onReview: () {}),
          ),
        ),
      );
      expect(find.textContaining('3 unresolved versions'), findsOneWidget);
    });
  });
}
