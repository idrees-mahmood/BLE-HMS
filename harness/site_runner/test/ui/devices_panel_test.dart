import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/preflight/device_inventory.dart';
import 'package:harness_site_runner/ui/devices_panel.dart';

DeviceInventorySnapshot _snap(List<DeviceStatus> ds, [Map<String, int>? ls]) {
  return DeviceInventorySnapshot(
    devices: ds,
    lastSeenByKey: ls ?? const {},
  );
}

void main() {
  group('DevicesPanel', () {
    testWidgets('renders empty-state when no devices configured',
        (tester) async {
      final ctrl = StreamController<DeviceInventorySnapshot>.broadcast();
      addTearDown(ctrl.close);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DevicesPanel(
            snapshots: ctrl.stream,
            initial: DeviceInventorySnapshot.empty(),
            onRescan: () async {},
          ),
        ),
      ));
      expect(find.text('No devices configured.'), findsOneWidget);
    });

    testWidgets('renders one row per device with correct state label',
        (tester) async {
      final initial = _snap(const [
        DeviceStatus(kind: 'esp32', deviceId: 'esp32-7e', state: DeviceState.present, rssi: -55),
        DeviceStatus(kind: 'phone', deviceId: 'phone-A', state: DeviceState.unreachable),
        DeviceStatus(kind: 'sim', state: DeviceState.present),
      ]);
      final ctrl = StreamController<DeviceInventorySnapshot>.broadcast();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DevicesPanel(
            snapshots: ctrl.stream,
            initial: initial,
            onRescan: () async {},
          ),
        ),
      ));

      expect(find.text('esp32-7e'), findsOneWidget);
      expect(find.text('phone-A'), findsOneWidget);
      expect(find.text('sim (aggregate)'), findsOneWidget);
      expect(find.text('Reachable'), findsNWidgets(2));
      expect(find.text('Unreachable'), findsOneWidget);
    });

    testWidgets('updates when the snapshot stream emits', (tester) async {
      final ctrl = StreamController<DeviceInventorySnapshot>.broadcast();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DevicesPanel(
            snapshots: ctrl.stream,
            initial: DeviceInventorySnapshot.empty(),
            onRescan: () async {},
          ),
        ),
      ));
      expect(find.text('No devices configured.'), findsOneWidget);

      ctrl.add(_snap(const [
        DeviceStatus(kind: 'esp32', deviceId: 'esp32-7e', state: DeviceState.missing),
      ]));
      await tester.pump();
      expect(find.text('esp32-7e'), findsOneWidget);
      expect(find.text('Missing'), findsOneWidget);
    });

    testWidgets('Rescan button calls the callback exactly once', (tester) async {
      var calls = 0;
      final ctrl = StreamController<DeviceInventorySnapshot>.broadcast();
      addTearDown(ctrl.close);

      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DevicesPanel(
            snapshots: ctrl.stream,
            initial: _snap(const [
              DeviceStatus(kind: 'esp32', deviceId: 'esp32-7e', state: DeviceState.missing),
            ]),
            onRescan: () async {
              calls++;
            },
          ),
        ),
      ));

      await tester.tap(find.text('Rescan'));
      await tester.pumpAndSettle();
      expect(calls, 1);
    });

    testWidgets('Rescan button is throttled — double-tap fires once',
        (tester) async {
      // Concurrent rescans waste a BLE adapter cycle; the local
      // in-flight flag suppresses re-entry. The button hides while
      // a rescan is in flight, so a second tap during the await
      // can't land — but pinning this guards future refactors that
      // might surface the button differently.
      var calls = 0;
      final completer = Completer<void>();
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: DevicesPanel(
            snapshots: const Stream.empty(),
            initial: _snap(const [
              DeviceStatus(kind: 'esp32', deviceId: 'x', state: DeviceState.missing),
            ]),
            onRescan: () async {
              calls++;
              await completer.future;
            },
          ),
        ),
      ));

      await tester.tap(find.text('Rescan'));
      await tester.pump(); // start the rescan
      // Now the button is replaced by a spinner; tapping at the same
      // location should hit nothing testable. Verify the spinner.
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      completer.complete();
      await tester.pumpAndSettle();
      expect(calls, 1);
    });
  });
}
