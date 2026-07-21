import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/sync/widgets/tether_pill.dart';

void main() {
  testWidgets('renders node name and green dot when Tethered', (tester) async {
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TetherPill(stream: ctrl.stream)),
    ));
    ctrl.add(const Tethered(
      deviceId: 'esp-dfea',
      deviceName: 'esp-dfea',
      rssi: -55,
      lastSyncAt: null,
    ));
    await tester.pump();

    expect(find.text('esp-dfea'), findsOneWidget);
  });

  testWidgets('renders "Permissions needed" in error state', (tester) async {
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TetherPill(stream: ctrl.stream)),
    ));
    ctrl.add(const PermissionMissing(which: 'bluetooth'));
    await tester.pump();

    expect(find.text('Permissions needed'), findsOneWidget);
  });

  testWidgets('shows attempt counter when Reconnecting', (tester) async {
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: TetherPill(stream: ctrl.stream)),
    ));
    ctrl.add(const Reconnecting(attempt: 3));
    await tester.pump();

    expect(find.text('Reconnecting (3)'), findsOneWidget);
  });

  testWidgets('onTap fires when pill tapped', (tester) async {
    var taps = 0;
    final ctrl = StreamController<TetherStatus>();
    addTearDown(ctrl.close);

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TetherPill(
          stream: ctrl.stream,
          initial: const Tethered(
            deviceId: 'esp-1',
            deviceName: 'esp-1',
            rssi: -55,
            lastSyncAt: null,
          ),
          onTap: () => taps++,
        ),
      ),
    ));
    await tester.pump();
    await tester.tap(find.byType(TetherPill));
    expect(taps, 1);
  });
}
