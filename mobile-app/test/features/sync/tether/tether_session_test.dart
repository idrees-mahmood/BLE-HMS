import 'dart:async';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'tether_session_test.mocks.dart';

@GenerateMocks([BLEManager, BlePreflight])
void main() {
  late MockBLEManager ble;
  late StreamController<BleEvent> events;
  late TetherSession session;

  setUp(() {
    ble = MockBLEManager();
    events = StreamController<BleEvent>.broadcast();
    when(ble.events).thenAnswer((_) => events.stream);
    when(ble.startScan())
        .thenReturn(const Stream<DiscoveredDevice>.empty().listen((_) {}));
    when(ble.connect(any)).thenAnswer((_) async {});
    when(ble.disconnect(any)).thenAnswer((_) async {});
    // Use millisecond-scale backoff so the suite doesn't sleep for seconds.
    session = TetherSession(
      bleManager: ble,
      backoffSchedule: const [
        Duration(milliseconds: 20),
        Duration(milliseconds: 40),
        Duration(milliseconds: 60),
      ],
    );
  });

  tearDown(() async {
    await session.dispose();
    await events.close();
  });

  test('initial status is Idle', () {
    expect(session.status, isA<Idle>());
  });

  test('onAppForeground transitions Idle → Searching', () async {
    final fut = session.statusStream.firstWhere((s) => s is Searching);
    session.onAppForeground();
    expect(
        await fut.timeout(const Duration(milliseconds: 100)), isA<Searching>());
  });

  test('discovery → connect → connected promotes to Tethered with RSSI',
      () async {
    session.onAppForeground();
    await Future<void>.delayed(Duration.zero);

    // Emit a discovery event. TetherSession should call connect.
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-1',
      deviceName: 'ESP32-Mesh-Node',
      rssi: -55,
    ));
    await Future<void>.delayed(Duration.zero);
    verify(ble.connect('esp-1')).called(1);

    // Once the BLE manager reports connected, status becomes Tethered.
    final fut = session.statusStream.firstWhere((s) => s is Tethered);
    events.add(const BleEvent(
      type: BleEventType.deviceConnected,
      deviceId: 'esp-1',
    ));
    final tethered = await fut.timeout(const Duration(milliseconds: 100));
    expect(tethered, isA<Tethered>());
    final t = tethered as Tethered;
    expect(t.deviceId, 'esp-1');
    expect(t.deviceName, 'ESP32-Mesh-Node');
    expect(t.rssi, -55);
  });

  test('only first discovery while Searching triggers a connect', () async {
    session.onAppForeground();
    await Future<void>.delayed(Duration.zero);

    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-1',
      rssi: -55,
    ));
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-2',
      rssi: -60,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    verify(ble.connect('esp-1')).called(1);
    verifyNever(ble.connect('esp-2'));
  });

  test('disconnect event from Tethered drops back through Searching path',
      () async {
    session.onAppForeground();
    await Future<void>.delayed(Duration.zero);
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-1',
      rssi: -50,
    ));
    events.add(const BleEvent(
      type: BleEventType.deviceConnected,
      deviceId: 'esp-1',
    ));
    await Future<void>.delayed(Duration.zero);

    final fut = session.statusStream
        .firstWhere((s) => s is! Tethered)
        .timeout(const Duration(milliseconds: 100));
    events.add(const BleEvent(
      type: BleEventType.deviceDisconnected,
      deviceId: 'esp-1',
    ));
    final next = await fut;
    // Disconnects enter Reconnecting (backoff schedule below).
    expect(next, isA<Reconnecting>());
  });

  test('disconnect from Tethered → Reconnecting{1} → connect retried',
      () async {
    session.onAppForeground();
    await Future<void>.delayed(Duration.zero);
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-1',
      rssi: -50,
    ));
    events.add(const BleEvent(
      type: BleEventType.deviceConnected,
      deviceId: 'esp-1',
    ));
    await Future<void>.delayed(Duration.zero);

    // Drop the connection. Events are processed via async stream, so
    // yield before asserting.
    events.add(const BleEvent(
      type: BleEventType.deviceDisconnected,
      deviceId: 'esp-1',
    ));
    await Future<void>.delayed(Duration.zero);
    expect(session.status, isA<Reconnecting>());
    expect((session.status as Reconnecting).attempt, 1);

    // Wait past the first backoff slot (20ms in tests).
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // Reconnect was attempted against the previously-tethered peer.
    verify(ble.connect('esp-1')).called(greaterThanOrEqualTo(2));
  });

  test('exhausting backoff schedule falls back to Searching', () async {
    session.onAppForeground();
    await Future<void>.delayed(Duration.zero);
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-1',
      rssi: -50,
    ));
    events.add(const BleEvent(
      type: BleEventType.deviceConnected,
      deviceId: 'esp-1',
    ));
    await Future<void>.delayed(Duration.zero);

    // Trigger a disconnect that will fail to reconnect 3 times
    // (matching the 3-slot test backoff schedule).
    events.add(const BleEvent(
      type: BleEventType.deviceDisconnected,
      deviceId: 'esp-1',
    ));
    // Each retry attempt fires another disconnected event from the BLE
    // adapter. Simulate three failures in a row.
    for (var i = 0; i < 4; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 80));
      // After backoff fires, reconnect attempts; we feed another disconnect
      // to simulate a failed attempt.
      events.add(const BleEvent(
        type: BleEventType.deviceDisconnected,
        deviceId: 'esp-1',
      ));
    }
    await Future<void>.delayed(const Duration(milliseconds: 80));
    // Should have given up backoff and gone back to Searching.
    expect(session.status, isA<Searching>());
  });

  Future<void> establishTether(
    StreamController<BleEvent> events,
    String id,
    int rssi,
  ) async {
    session.onAppForeground();
    await Future<void>.delayed(Duration.zero);
    events.add(BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: id,
      rssi: rssi,
    ));
    events.add(BleEvent(
      type: BleEventType.deviceConnected,
      deviceId: id,
    ));
    await Future<void>.delayed(Duration.zero);
  }

  test('roam: stronger candidate seen twice triggers handoff', () async {
    await establishTether(events, 'esp-1', -70);
    expect(session.status, isA<Tethered>());

    // Candidate seen once at much stronger RSSI — not enough yet.
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-2',
      rssi: -50,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect((session.status as Tethered).deviceId, 'esp-1');

    // Second sighting at the threshold — should trigger handoff.
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-2',
      rssi: -50,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 10));

    verify(ble.disconnect('esp-1')).called(1);
    verify(ble.connect('esp-2')).called(1);
    expect(session.status, isA<Searching>());

    // After the new connection lands, status becomes Tethered{esp-2}.
    events.add(const BleEvent(
      type: BleEventType.deviceConnected,
      deviceId: 'esp-2',
    ));
    await Future<void>.delayed(Duration.zero);
    expect((session.status as Tethered).deviceId, 'esp-2');
    expect((session.status as Tethered).rssi, -50);
  });

  test('roam: candidate within hysteresis window is ignored', () async {
    await establishTether(events, 'esp-1', -60);

    // -55 is only 5 dBm stronger; threshold is 10 dBm.
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-2',
      rssi: -55,
    ));
    events.add(const BleEvent(
      type: BleEventType.deviceDiscovered,
      deviceId: 'esp-2',
      rssi: -55,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    // Still tethered to esp-1; never disconnected.
    expect((session.status as Tethered).deviceId, 'esp-1');
    verifyNever(ble.disconnect(any));
  });

  group('preflight + adapter status', () {
    test('preflight failure on foreground → PermissionMissing', () async {
      final preflight = MockBlePreflight();
      when(preflight.check()).thenAnswer(
        (_) async => const BlePreflightResult(
          BlePreflightStatus.permissionDenied,
          'denied',
        ),
      );
      final s = TetherSession(bleManager: ble, preflight: preflight);
      await s.onAppForeground();
      expect(s.status, isA<PermissionMissing>());
      expect((s.status as PermissionMissing).which, 'bluetooth');
      verifyNever(ble.startScan());
      await s.dispose();
    });

    test('preflight bluetoothOff → AdapterOff', () async {
      final preflight = MockBlePreflight();
      when(preflight.check()).thenAnswer(
        (_) async => const BlePreflightResult(
          BlePreflightStatus.bluetoothOff,
          'off',
        ),
      );
      final s = TetherSession(bleManager: ble, preflight: preflight);
      await s.onAppForeground();
      expect(s.status, isA<AdapterOff>());
      await s.dispose();
    });

    test('adapter poweredOff while Tethered drops to AdapterOff', () async {
      final adapterCtrl = StreamController<BleStatus>.broadcast();
      final s = TetherSession(
        bleManager: ble,
        adapterStatusStream: adapterCtrl.stream,
      );
      // Force a Tethered state via the existing flow.
      await s.onAppForeground();
      events.add(const BleEvent(
        type: BleEventType.deviceDiscovered,
        deviceId: 'esp-1',
        rssi: -50,
      ));
      events.add(const BleEvent(
        type: BleEventType.deviceConnected,
        deviceId: 'esp-1',
      ));
      await Future<void>.delayed(Duration.zero);
      expect(s.status, isA<Tethered>());

      adapterCtrl.add(BleStatus.poweredOff);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(s.status, isA<AdapterOff>());

      await s.dispose();
      await adapterCtrl.close();
    });
  });
}
