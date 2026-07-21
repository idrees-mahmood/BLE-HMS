// PreflightChecker — verifies the laptop can host its assigned share
// of a scenario before the director issues WsBegin. Closes the
// long-standing "ESP32 missing at run start" failure mode where
// scenarios silently hung waiting for a peer that wasn't there.
//
// Algorithm:
//   bucket assignments by kind
//   sim:    count vs simSlots → sim_slots_exceeded if over
//   phone:  presence (SiteConfig) → missing_phone if absent
//           reachability (HTTP /test/ping) → phone_unreachable if probe fails
//   esp32:  BLE scan → missing_esp32 if not seen in scan window
//
// Cross-cutting failures wrap as ble_unavailable (scanner throws) or
// preflight_timeout (overall budget exceeded). Unknown role kinds
// surface as 'unknown_kind' so a contract-violating director gets a
// clear failure mode rather than a silent partial success.

import 'dart:async';

import 'package:harness_shared/shared.dart';

import '../ble/raw_ble_adapter.dart';
import 'phone_pinger.dart';
import 'preflight_ble_scanner.dart';

/// Default ESP32 BLE scan window. Pinned in shared so the director's
/// preflight timeout can be tuned to accommodate it (the director
/// allows PREPARE_TIMEOUT_MS = 15000 ms; this gives us 10 s headroom
/// after a 5 s scan).
const Duration kDefaultPreflightScanDuration = Duration(seconds: 5);

/// Default per-checker overall budget. Caller can override per-test
/// for diagnostic scenarios that legitimately take longer (e.g.
/// scanning a busy BLE environment).
const Duration kDefaultPreflightOverallTimeout = Duration(seconds: 10);

class PreflightChecker {
  PreflightChecker({
    required this.site,
    required this.attachedPhoneIds,
    required this.simSlots,
    required this.bleScanner,
    required this.phonePinger,
    required this.serviceUuid,
    this.scanDuration = kDefaultPreflightScanDuration,
    this.overallTimeout = kDefaultPreflightOverallTimeout,
  });

  final String site;
  final Set<String> attachedPhoneIds;
  final int simSlots;
  final PreflightBleScanner bleScanner;
  final PhonePinger phonePinger;
  final String serviceUuid;
  final Duration scanDuration;
  final Duration overallTimeout;

  /// Returns a [WsPrepareResult] suitable for shipping back over the
  /// director WebSocket. Never throws — every internal failure is
  /// captured as a `PrepareError` so the operator sees a structured
  /// result on the dashboard.
  Future<WsPrepareResult> check({
    required String testId,
    required List<RoleAssignment> assignments,
  }) async {
    try {
      return await _check(testId: testId, assignments: assignments)
          .timeout(overallTimeout);
    } on TimeoutException {
      return WsPrepareResult(
        testId: testId,
        ok: false,
        devices: const [],
        errors: [
          PrepareError(
            code: 'preflight_timeout',
            message: 'Preflight exceeded ${overallTimeout.inSeconds}s budget',
          ),
        ],
      );
    } catch (e) {
      // Defensive: any uncaught exception collapses to ble_unavailable
      // with the message attached. Production code paths don't reach
      // here — the inner _check catches BLE-side throws explicitly —
      // but the safety net keeps the run-launch flow from hanging.
      return WsPrepareResult(
        testId: testId,
        ok: false,
        devices: const [],
        errors: [
          PrepareError(code: 'ble_unavailable', message: e.toString()),
        ],
      );
    }
  }

  Future<WsPrepareResult> _check({
    required String testId,
    required List<RoleAssignment> assignments,
  }) async {
    final devices = <DeviceStatus>[];
    final errors = <PrepareError>[];

    // Bucket assignments by kind.
    var simCount = 0;
    final phoneAssignments = <RoleAssignment>[];
    final esp32Assignments = <RoleAssignment>[];
    for (final a in assignments) {
      switch (a.kind) {
        case 'sim':
          simCount++;
        case 'phone':
          phoneAssignments.add(a);
        case 'esp32':
          esp32Assignments.add(a);
        default:
          errors.add(PrepareError(
            code: 'unknown_kind',
            message: "Unsupported role kind '${a.kind}'",
            roleId: a.roleId,
          ));
      }
    }

    // Sim slot capacity. Emit a single rollup device status for sims
    // (count + capacity) rather than N entries — the dashboard only
    // cares about the aggregate.
    if (simCount > 0) {
      final overCapacity = simCount > simSlots;
      devices.add(DeviceStatus(
        kind: 'sim',
        state: overCapacity ? DeviceState.missing : DeviceState.present,
      ));
      if (overCapacity) {
        errors.add(PrepareError(
          code: 'sim_slots_exceeded',
          message:
              'Scenario assigned $simCount sims; site $site has only $simSlots',
        ));
      }
    }

    // Phone presence + reachability.
    for (final a in phoneAssignments) {
      final id = a.deviceId;
      if (id == null) {
        // Phone assignments require deviceId. A null here is a director bug;
        // report it as missing_phone.
        errors.add(PrepareError(
          code: 'missing_phone',
          message: 'Phone assignment has no device_id',
          roleId: a.roleId,
        ));
        continue;
      }
      if (!attachedPhoneIds.contains(id)) {
        devices.add(DeviceStatus(
          kind: 'phone',
          deviceId: id,
          state: DeviceState.missing,
        ));
        errors.add(PrepareError(
          code: 'missing_phone',
          message: 'Phone $id is not in SiteConfig.attachedPhones',
          roleId: a.roleId,
        ));
        continue;
      }
      bool reachable;
      try {
        reachable = await phonePinger(id);
      } catch (_) {
        // PhonePinger should not throw — but defensively treat
        // any throw as unreachable.
        reachable = false;
      }
      devices.add(DeviceStatus(
        kind: 'phone',
        deviceId: id,
        state: reachable ? DeviceState.present : DeviceState.unreachable,
      ));
      if (!reachable) {
        errors.add(PrepareError(
          code: 'phone_unreachable',
          message:
              'Phone $id is attached but TestControlServer did not respond',
          roleId: a.roleId,
        ));
      }
    }

    // ESP32 BLE scan. Only fires when at least one esp32 assignment
    // is present — saves the 5s scan cost on sim-only or
    // phone-only scenarios.
    if (esp32Assignments.isNotEmpty) {
      List<BleScanResult> scanResults;
      try {
        scanResults = await bleScanner.scanFor(
          serviceUuid: serviceUuid,
          duration: scanDuration,
        );
      } catch (e) {
        errors.add(PrepareError(
          code: 'ble_unavailable',
          message: 'BLE scan failed: $e',
        ));
        // Surface every ESP32 as missing under this error; the
        // operator sees both the cause (ble_unavailable) and the
        // downstream effect (which roles can't proceed).
        for (final a in esp32Assignments) {
          devices.add(DeviceStatus(
            kind: 'esp32',
            deviceId: a.deviceId,
            state: DeviceState.unreachable,
          ));
        }
        return WsPrepareResult(
          testId: testId,
          ok: false,
          devices: devices,
          errors: errors,
        );
      }

      final byId = <String, BleScanResult>{
        for (final r in scanResults) r.deviceId: r,
      };
      for (final a in esp32Assignments) {
        final id = a.deviceId;
        if (id == null) {
          errors.add(PrepareError(
            code: 'missing_esp32',
            message: 'ESP32 assignment has no device_id',
            roleId: a.roleId,
          ));
          continue;
        }
        final r = byId[id];
        if (r == null) {
          devices.add(DeviceStatus(
            kind: 'esp32',
            deviceId: id,
            state: DeviceState.missing,
          ));
          errors.add(PrepareError(
            code: 'missing_esp32',
            message:
                'ESP32 $id not seen during ${scanDuration.inSeconds}s scan',
            roleId: a.roleId,
          ));
        } else {
          devices.add(DeviceStatus(
            kind: 'esp32',
            deviceId: id,
            state: DeviceState.present,
            rssi: r.rssi,
          ));
        }
      }
    }

    return WsPrepareResult(
      testId: testId,
      ok: errors.isEmpty,
      devices: devices,
      errors: errors,
    );
  }
}
