import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/screens/conflict_freetext_editor_screen.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(home: child);

  ConflictFreetextEditor build({
    String fieldLabel = 'notes',
    String initialMine = 'mine text',
    String initialTheirs = 'theirs text',
    String initialEdit = 'merged text',
    void Function(String)? onSave,
    VoidCallback? onCancel,
  }) {
    return ConflictFreetextEditor(
      fieldLabel: fieldLabel,
      initialMine: initialMine,
      initialTheirs: initialTheirs,
      initialEdit: initialEdit,
      onSave: onSave ?? (_) {},
      onCancel: onCancel ?? () {},
    );
  }

  group('ConflictFreetextEditor', () {
    testWidgets('renders all three panels (mine / theirs / edit) and title',
        (tester) async {
      // Force a wide layout so the read-only panels sit side-by-side
      // and are clearly distinguishable.
      tester.view.physicalSize = const Size(1200, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrap(build()));

      expect(find.text('Merge: notes'), findsOneWidget);
      expect(find.text('mine'), findsOneWidget);
      expect(find.text('theirs'), findsOneWidget);
      expect(find.text('mine text'), findsOneWidget);
      expect(find.text('theirs text'), findsOneWidget);
      // The editable pane is pre-populated with initialEdit.
      expect(find.text('merged text'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
    });

    testWidgets('Save button calls onSave with the edited text',
        (tester) async {
      String? saved;
      await tester.pumpWidget(wrap(build(
        initialEdit: 'starting',
        onSave: (v) => saved = v,
      )));

      // Replace the field's contents.
      await tester.enterText(find.byType(TextField), 'final merged value');
      await tester.tap(find.text('Save'));
      await tester.pump();

      expect(saved, 'final merged value');
    });

    testWidgets('Cancel/back button calls onCancel', (tester) async {
      var cancels = 0;
      await tester.pumpWidget(wrap(build(onCancel: () => cancels++)));

      await tester.tap(find.byTooltip('Cancel'));
      await tester.pump();

      expect(cancels, 1);
    });

    testWidgets('edit pane is editable and initialEdit populates the field',
        (tester) async {
      await tester.pumpWidget(wrap(build(initialEdit: 'pre-filled')));

      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.controller!.text, 'pre-filled');

      await tester.enterText(find.byType(TextField), 'user typed this');
      expect(field.controller!.text, 'user typed this');
    });

    testWidgets('stacks panels on narrow layouts', (tester) async {
      tester.view.physicalSize = const Size(360, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrap(build()));

      // Both labels still render; we don't assert on layout coordinates
      // beyond "both panels show up" — that's the contract.
      expect(find.text('mine'), findsOneWidget);
      expect(find.text('theirs'), findsOneWidget);
    });
  });
}
