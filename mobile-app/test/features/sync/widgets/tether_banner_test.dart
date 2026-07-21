import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/sync/widgets/tether_banner.dart';

void main() {
  testWidgets('hidden when Tethered', (tester) async {
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TetherBanner(stream: ctrl.stream)),
    ));
    ctrl.add(const Tethered(
      deviceId: 'esp-1',
      deviceName: 'esp-1',
      rssi: -55,
      lastSyncAt: null,
    ));
    await tester.pump();
    expect(find.textContaining('Working offline'), findsNothing);
    expect(find.textContaining('Bluetooth'), findsNothing);
  });

  testWidgets('shows "Working offline" when Searching', (tester) async {
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TetherBanner(stream: ctrl.stream, onPrimaryAction: () {}),
      ),
    ));
    ctrl.add(const Searching());
    await tester.pump();
    expect(find.textContaining('Working offline'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('shows red banner when PermissionMissing', (tester) async {
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TetherBanner(stream: ctrl.stream, onPrimaryAction: () {}),
      ),
    ));
    ctrl.add(const PermissionMissing(which: 'bluetooth'));
    await tester.pump();
    expect(find.textContaining('Bluetooth permission denied'), findsOneWidget);
    expect(find.text('Grant'), findsOneWidget);
  });

  testWidgets('action callback fires on tap', (tester) async {
    var taps = 0;
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TetherBanner(
          stream: ctrl.stream,
          initial: const Disconnected(reason: 'Out of range'),
          onPrimaryAction: () => taps++,
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.text('Retry'));
    expect(taps, 1);
  });
}
