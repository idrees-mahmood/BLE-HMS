import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/main.dart';

void main() {
  testWidgets('shows foundation completion message', (WidgetTester tester) async {
    await tester.pumpWidget(const StubApp());

    expect(find.text('HMS - Foundation layer complete'), findsOneWidget);
  });
}
