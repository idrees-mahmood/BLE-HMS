import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_site_runner/ui/header_strip.dart';

void main() {
  group('HeaderStrip', () {
    testWidgets('renders site name + director url + connected state',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HeaderStrip(
            site: 'A',
            directorUrl: 'ws://127.0.0.1:8082/',
            isConnected: () => true,
            clockOffsetMs: () => 47,
            pollInterval: const Duration(milliseconds: 10),
          ),
        ),
      ));
      expect(find.text('ws://127.0.0.1:8082/'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Skew +47ms'), findsOneWidget);
    });

    testWidgets('shows Disconnected when isConnected returns false',
        (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HeaderStrip(
            site: 'A',
            directorUrl: 'ws://x/',
            isConnected: () => false,
            clockOffsetMs: () => null,
            pollInterval: const Duration(milliseconds: 10),
          ),
        ),
      ));
      expect(find.text('Disconnected'), findsOneWidget);
      expect(find.text('Skew —'), findsOneWidget);
    });

    testWidgets('renders negative skew with explicit sign', (tester) async {
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HeaderStrip(
            site: 'A',
            directorUrl: 'ws://x/',
            isConnected: () => true,
            clockOffsetMs: () => -25,
            pollInterval: const Duration(milliseconds: 10),
          ),
        ),
      ));
      expect(find.text('Skew -25ms'), findsOneWidget);
    });

    testWidgets('repolls and rebuilds on state change', (tester) async {
      var connected = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: HeaderStrip(
            site: 'A',
            directorUrl: 'ws://x/',
            isConnected: () => connected,
            clockOffsetMs: () => null,
            pollInterval: const Duration(milliseconds: 10),
          ),
        ),
      ));
      expect(find.text('Disconnected'), findsOneWidget);

      connected = true;
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Disconnected'), findsNothing);
      // Cancel the polling timer so the test pump cleanup is clean.
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });
}
