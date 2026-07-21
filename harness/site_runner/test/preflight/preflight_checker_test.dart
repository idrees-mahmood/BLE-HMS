import 'package:flutter_test/flutter_test.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/ble/raw_ble_adapter.dart';
import 'package:harness_site_runner/src/preflight/preflight_ble_scanner.dart';
import 'package:harness_site_runner/src/preflight/preflight_checker.dart';

/// Stub scanner the tests inject. Records every call + returns the
/// canned `results` list. Set `throws` to simulate adapter-level
/// failure (BLE off, permission denied).
class _StubScanner implements PreflightBleScanner {
  _StubScanner({this.results = const [], this.throws, this.delay});

  final List<BleScanResult> results;
  final Object? throws;
  final Duration? delay;

  final List<({String serviceUuid, Duration duration})> calls = [];

  @override
  Future<List<BleScanResult>> scanFor({
    required String serviceUuid,
    required Duration duration,
  }) async {
    calls.add((serviceUuid: serviceUuid, duration: duration));
    if (delay != null) await Future<void>.delayed(delay!);
    if (throws != null) throw throws!;
    return results;
  }
}

const _kServiceUuid = 'a1b2c3d4-e5f6-7890-abcd-ef1234567890';

PreflightChecker _make({
  String site = 'A',
  Set<String> attachedPhoneIds = const {},
  int simSlots = 0,
  PreflightBleScanner? scanner,
  Future<bool> Function(String)? pinger,
  Duration scanDuration = const Duration(milliseconds: 50),
  Duration overallTimeout = const Duration(seconds: 5),
}) {
  return PreflightChecker(
    site: site,
    attachedPhoneIds: attachedPhoneIds,
    simSlots: simSlots,
    bleScanner: scanner ?? _StubScanner(),
    phonePinger: pinger ?? (_) async => true,
    serviceUuid: _kServiceUuid,
    scanDuration: scanDuration,
    overallTimeout: overallTimeout,
  );
}

void main() {
  group('PreflightChecker', () {
    test('empty assignments → ok=true, no devices, no errors', () async {
      final checker = _make();
      final r = await checker.check(testId: 't9', assignments: const []);
      expect(r.ok, isTrue);
      expect(r.testId, 't9');
      expect(r.devices, isEmpty);
      expect(r.errors, isEmpty);
    });

    // ── Sim slots ────────────────────────────────────────────────

    test('sim within capacity → ok=true', () async {
      final checker = _make(simSlots: 2);
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim'),
          RoleAssignment(roleId: 2, kind: 'sim'),
        ],
      );
      expect(r.ok, isTrue);
      expect(r.devices.single.kind, 'sim');
      expect(r.devices.single.state, DeviceState.present);
    });

    test('sim over capacity → ok=false, sim_slots_exceeded', () async {
      final checker = _make(simSlots: 1);
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim'),
          RoleAssignment(roleId: 2, kind: 'sim'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'sim_slots_exceeded');
      expect(r.devices.single.state, DeviceState.missing);
    });

    // ── Phone presence + reachability ────────────────────────────

    test('phone present + reachable → ok=true', () async {
      final checker = _make(
        attachedPhoneIds: const {'phone-A'},
        pinger: (id) async => id == 'phone-A',
      );
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'phone', deviceId: 'phone-A'),
        ],
      );
      expect(r.ok, isTrue);
      expect(r.devices.single.state, DeviceState.present);
    });

    test('phone not in attachedPhones → missing_phone', () async {
      final checker = _make(attachedPhoneIds: const {'phone-A'});
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'phone', deviceId: 'phone-B'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'missing_phone');
      expect(r.errors.single.roleId, 1);
      expect(r.devices.single.state, DeviceState.missing);
    });

    test('phone present but pinger returns false → phone_unreachable',
        () async {
      // L8.6.1: phone is in attachedPhones (ADB sees it) but its
      // TestControlServer doesn't respond — surface as unreachable,
      // not missing.
      final checker = _make(
        attachedPhoneIds: const {'phone-A'},
        pinger: (_) async => false,
      );
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'phone', deviceId: 'phone-A'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'phone_unreachable');
      expect(r.devices.single.state, DeviceState.unreachable);
    });

    test('phone pinger throwing is treated as unreachable, not crash',
        () async {
      final checker = _make(
        attachedPhoneIds: const {'phone-A'},
        pinger: (_) async => throw StateError('socket refused'),
      );
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'phone', deviceId: 'phone-A'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'phone_unreachable');
    });

    test('phone assignment with null deviceId → missing_phone', () async {
      // Defensive: a phone assignment without device_id is invalid; treat it
      // as missing rather than crashing.
      final checker = _make();
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'phone'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'missing_phone');
    });

    // ── ESP32 BLE scan ───────────────────────────────────────────

    test('esp32 found in scan → present with rssi', () async {
      final scanner = _StubScanner(results: const [
        BleScanResult(
          deviceId: 'esp32-node-7e',
          deviceName: 'ESP32-Mesh-Node',
          rssi: -55,
        ),
      ]);
      final checker = _make(scanner: scanner);
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'esp32', deviceId: 'esp32-node-7e'),
        ],
      );
      expect(r.ok, isTrue);
      expect(r.devices.single.state, DeviceState.present);
      expect(r.devices.single.rssi, -55);
      expect(scanner.calls, hasLength(1));
      expect(scanner.calls.single.serviceUuid, _kServiceUuid);
    });

    test('esp32 not in scan → missing_esp32', () async {
      final scanner = _StubScanner(results: const []);
      final checker = _make(scanner: scanner);
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'esp32', deviceId: 'esp32-node-7e'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'missing_esp32');
      expect(r.errors.single.roleId, 1);
      expect(r.devices.single.state, DeviceState.missing);
    });

    test('esp32 scan only fires when esp32 assignments exist', () async {
      final scanner = _StubScanner();
      final checker = _make(scanner: scanner, simSlots: 1);
      await checker.check(
        testId: 't9',
        assignments: const [RoleAssignment(roleId: 1, kind: 'sim')],
      );
      // No esp32 in the assignment list → no scan.
      expect(scanner.calls, isEmpty);
    });

    test('ble scanner throws → ble_unavailable + esp32 marked unreachable',
        () async {
      final scanner = _StubScanner(throws: StateError('adapter off'));
      final checker = _make(scanner: scanner);
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'esp32', deviceId: 'esp32-7e'),
          RoleAssignment(roleId: 2, kind: 'esp32', deviceId: 'esp32-12'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.first.code, 'ble_unavailable');
      // Both ESP32s surface as unreachable so the operator sees what
      // would have been needed even though the cause is BLE-wide.
      expect(r.devices.where((d) => d.kind == 'esp32'),
          everyElement(predicate<DeviceStatus>((d) {
        return d.state == DeviceState.unreachable;
      })));
    });

    // ── Mixed assignments ────────────────────────────────────────

    test('sim + phone + esp32 all present → ok=true with three device rows',
        () async {
      final scanner = _StubScanner(results: const [
        BleScanResult(deviceId: 'esp32-7e', deviceName: 'X', rssi: -42),
      ]);
      final checker = _make(
        attachedPhoneIds: const {'phone-A'},
        simSlots: 1,
        scanner: scanner,
      );
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim'),
          RoleAssignment(roleId: 2, kind: 'phone', deviceId: 'phone-A'),
          RoleAssignment(roleId: 3, kind: 'esp32', deviceId: 'esp32-7e'),
        ],
      );
      expect(r.ok, isTrue);
      expect(r.devices, hasLength(3));
      expect(r.devices.map((d) => d.kind).toSet(), {'sim', 'phone', 'esp32'});
    });

    test('all three kinds with all failures → all errors surface', () async {
      final scanner = _StubScanner(results: const []);
      final checker = _make(
        attachedPhoneIds: const {},
        simSlots: 0,
        scanner: scanner,
        pinger: (_) async => false, // unused — phone missing first
      );
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'sim'),
          RoleAssignment(roleId: 2, kind: 'phone', deviceId: 'phone-X'),
          RoleAssignment(roleId: 3, kind: 'esp32', deviceId: 'esp32-X'),
        ],
      );
      expect(r.ok, isFalse);
      final codes = r.errors.map((e) => e.code).toSet();
      expect(
          codes,
          containsAll(<String>[
            'sim_slots_exceeded',
            'missing_phone',
            'missing_esp32',
          ]));
    });

    // ── Overall timeout ──────────────────────────────────────────

    test('overall timeout → preflight_timeout error', () async {
      final scanner = _StubScanner(
        results: const [],
        delay: const Duration(seconds: 1),
      );
      final checker = _make(
        scanner: scanner,
        overallTimeout: const Duration(milliseconds: 50),
      );
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'esp32', deviceId: 'esp32-7e'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'preflight_timeout');
    });

    // ── Unknown kinds ────────────────────────────────────────────

    test('unknown role kind → unknown_kind error', () async {
      final checker = _make();
      final r = await checker.check(
        testId: 't9',
        assignments: const [
          RoleAssignment(roleId: 1, kind: 'quantum_phone'),
        ],
      );
      expect(r.ok, isFalse);
      expect(r.errors.single.code, 'unknown_kind');
      expect(r.errors.single.roleId, 1);
    });
  });
}
