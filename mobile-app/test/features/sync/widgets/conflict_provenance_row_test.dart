import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/widgets/conflict_provenance_row.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
        home: Scaffold(body: SizedBox(width: 800, child: child)),
      );

  testWidgets('renders one chip per branch with user, device, and time',
      (tester) async {
    await tester.pumpWidget(wrap(
      ConflictProvenanceRow(
        branches: [
          BranchProvenance(
            deviceName: 'Phone-B',
            userName: 'Dr Patel',
            modifiedAt: DateTime(2026, 5, 10, 14, 32),
          ),
          BranchProvenance(
            deviceName: 'Phone-C',
            userName: 'Nurse Singh',
            modifiedAt: DateTime(2026, 5, 10, 9, 5),
          ),
        ],
      ),
    ));

    // Two chips for two branches.
    expect(find.byType(Chip), findsNWidgets(2));
    // The chip text contains all three fields, joined by a separator.
    expect(find.textContaining('Dr Patel'), findsOneWidget);
    expect(find.textContaining('Phone-B'), findsOneWidget);
    expect(find.textContaining('14:32'), findsOneWidget);
    expect(find.textContaining('Nurse Singh'), findsOneWidget);
    expect(find.textContaining('Phone-C'), findsOneWidget);
    expect(find.textContaining('09:05'), findsOneWidget);
  });

  testWidgets('empty list renders nothing of substance', (tester) async {
    await tester.pumpWidget(wrap(
      const ConflictProvenanceRow(branches: []),
    ));
    expect(find.byType(Chip), findsNothing);
  });

  testWidgets('three or more branches scroll horizontally', (tester) async {
    await tester.pumpWidget(wrap(
      ConflictProvenanceRow(
        branches: [
          for (var i = 0; i < 4; i++)
            BranchProvenance(
              deviceName: 'Phone-$i',
              userName: 'User $i',
              modifiedAt: DateTime(2026, 5, 10, 10, i),
            ),
        ],
      ),
    ));
    final scroll = tester.widget<SingleChildScrollView>(
      find.descendant(
        of: find.byType(ConflictProvenanceRow),
        matching: find.byType(SingleChildScrollView),
      ),
    );
    expect(scroll.scrollDirection, Axis.horizontal);
    expect(find.byType(Chip), findsNWidgets(4));
  });
}
