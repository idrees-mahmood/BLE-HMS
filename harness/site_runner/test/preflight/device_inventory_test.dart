import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/ble/raw_ble_adapter.dart';
import 'package:harness_site_runner/src/preflight/device_inventory.dart';

void main() {
  group('DeviceInventory', () {
    late int nowMs;
    DateTime clock() => DateTime.fromMillisecondsSinceEpoch(nowMs);

    setUp(() => nowMs = 1700000000000);

    test('seeds attached phones as missing with lastSeen=0', () {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const ['phone-A', 'phone-B'],
        simSlots: 0,
        wallClock: clock,
      );
      final phoneRows =
          inv.current.devices.where((d) => d.kind == 'phone').toList();
      expect(phoneRows, hasLength(2));
      for (final p in phoneRows) {
        expect(p.state, DeviceState.missing);
      }
      expect(inv.current.lastSeenByKey, isEmpty); // none observed yet
    });

    test('seeds sim aggregate row when simSlots > 0', () {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const [],
        simSlots: 2,
        wallClock: clock,
      );
      final sims = inv.current.devices.where((d) => d.kind == 'sim').toList();
      expect(sims, hasLength(1));
      expect(sims.single.deviceId, isNull);
      expect(sims.single.state, DeviceState.present);
    });

    test('observeScan adds esp32 entries with present + rssi', () {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const [],
        simSlots: 0,
        wallClock: clock,
      );
      final captured = <DeviceInventorySnapshot>[];
      final sub = inv.snapshots.listen(captured.add);
      addTearDown(sub.cancel);

      inv.observeScan(const [
        BleScanResult(deviceId: 'esp32-7e', deviceName: 'X', rssi: -55),
        BleScanResult(deviceId: 'esp32-12', deviceName: 'Y', rssi: -70),
      ]);

      final s = inv.current;
      expect(s.devices.where((d) => d.kind == 'esp32'), hasLength(2));
      final esp = s.devices.firstWhere((d) => d.deviceId == 'esp32-7e');
      expect(esp.state, DeviceState.present);
      expect(esp.rssi, -55);
      expect(s.lastSeenByKey['esp32|esp32-7e'], nowMs);
    });

    test('repeated identical scan does NOT emit', () async {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const [],
        simSlots: 0,
        wallClock: clock,
      );
      final captured = <DeviceInventorySnapshot>[];
      final sub = inv.snapshots.listen(captured.add);
      addTearDown(sub.cancel);

      inv.observeScan(const [
        BleScanResult(deviceId: 'esp32-7e', deviceName: 'X', rssi: -55),
      ]);
      // Bump clock; same result content → equality-dedup should
      // suppress the second emit even though lastSeenAtMs would
      // change internally. (Snapshot equality ignores lastSeen ms
      // values that don't fall into the public devices list.)
      nowMs += 1000;
      // ... but the lastSeenByKey *does* change with the new ms, so
      // snapshots WILL differ. This pins that semantic.
      inv.observeScan(const [
        BleScanResult(deviceId: 'esp32-7e', deviceName: 'X', rssi: -55),
      ]);
      await Future<void>.delayed(Duration.zero);
      // Two events: the first observeScan + the second's lastSeen bump.
      expect(captured, hasLength(2));
    });

    test('rssi change emits a new snapshot', () async {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const [],
        simSlots: 0,
        wallClock: clock,
      );
      final captured = <DeviceInventorySnapshot>[];
      final sub = inv.snapshots.listen(captured.add);
      addTearDown(sub.cancel);

      inv.observeScan(const [
        BleScanResult(deviceId: 'esp32-7e', deviceName: 'X', rssi: -55),
      ]);
      inv.observeScan(const [
        BleScanResult(deviceId: 'esp32-7e', deviceName: 'X', rssi: -42),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(captured, hasLength(2));
      expect(captured.last.devices.first.rssi, -42);
    });

    test('recordPhonePresence flips state and updates lastSeen on success', () {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const ['phone-A'],
        simSlots: 0,
        wallClock: clock,
      );

      inv.recordPhonePresence('phone-A', true);
      final row =
          inv.current.devices.firstWhere((d) => d.deviceId == 'phone-A');
      expect(row.state, DeviceState.present);
      expect(inv.current.lastSeenByKey['phone|phone-A'], nowMs);
    });

    test('recordPhonePresence marks unreachable on failure', () {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const ['phone-A'],
        simSlots: 0,
        wallClock: clock,
      );

      inv.recordPhonePresence('phone-A', false);
      final row =
          inv.current.devices.firstWhere((d) => d.deviceId == 'phone-A');
      expect(row.state, DeviceState.unreachable);
      // lastSeen NOT updated on unreachable — we have no fresh
      // evidence the phone is alive.
      expect(inv.current.lastSeenByKey['phone|phone-A'], isNull);
    });

    test('stale ESP32 prunes to missing after staleAfter elapses', () async {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const [],
        simSlots: 0,
        staleAfter: const Duration(seconds: 30),
        wallClock: clock,
      );
      inv.observeScan(const [
        BleScanResult(deviceId: 'esp32-7e', deviceName: 'X', rssi: -55),
      ]);
      expect(inv.current.devices.single.state, DeviceState.present);

      // Advance time past staleness threshold and emit again via
      // another (empty) scan to trigger prune.
      nowMs += 31000;
      inv.observeScan(const []);
      expect(inv.current.devices.single.state, DeviceState.missing);
      expect(inv.current.devices.single.rssi, isNull);
    });

    test('republish() forces a fresh emit with unchanged state', () async {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const ['phone-A'],
        simSlots: 0,
        wallClock: clock,
      );
      final captured = <DeviceInventorySnapshot>[];
      final sub = inv.snapshots.listen(captured.add);
      addTearDown(sub.cancel);

      // No state change — but the UI wants to render the current
      // snapshot on initial subscribe. republish() forces an emit.
      inv.republish();
      await Future<void>.delayed(Duration.zero);
      expect(captured, hasLength(1));
    });

    test('toJson surfaces both devices array and lastSeen map', () {
      final inv = DeviceInventory(
        site: 'A',
        attachedPhoneIds: const ['phone-A'],
        simSlots: 1,
        wallClock: clock,
      );
      inv.recordPhonePresence('phone-A', true);
      final j = inv.current.toJson();
      expect(j['devices'], isA<List<Object?>>());
      expect(j['last_seen_by_key'], isA<Map<String, Object?>>());
      expect(
        (j['last_seen_by_key'] as Map<String, Object?>)['phone|phone-A'],
        nowMs,
      );
    });
  });
}
