// Pluggable BLE scanner for the preflight phase. Production uses
// [RawBleAdapterScanner] which wraps the same `RawBleAdapter` the
// site_runner already holds for sim/real BLE I/O. Tests inject
// [FakePreflightBleScanner] (in test/preflight/) to seed scan
// results deterministically without standing up a BLE stack.
//
// Returns a list (not a stream) because preflight cares about
// "everything seen in the scan window" — there's no value in
// emitting results as they trickle in; the timer-bounded `scanFor`
// API matches that semantic.

import 'dart:async';

import '../ble/raw_ble_adapter.dart';

/// Interface preflight uses for BLE scanning.
abstract class PreflightBleScanner {
  /// Scan for advertisements matching [serviceUuid] for [duration].
  /// Returns the union of all unique device-id observations. Multiple
  /// advertisements from the same device collapse to a single
  /// [BleScanResult] — the most-recent observation wins (most-recent
  /// RSSI).
  ///
  /// Throws on adapter-level failure (e.g. BLE off, permission
  /// denied). The caller maps these to `ble_unavailable` /
  /// `permission_denied` PrepareError codes.
  Future<List<BleScanResult>> scanFor({
    required String serviceUuid,
    required Duration duration,
  });
}

/// Production scanner wrapping [RawBleAdapter]. Buffers scan results
/// for the duration then returns them; the underlying scan stream is
/// cancelled after the window closes.
class RawBleAdapterScanner implements PreflightBleScanner {
  RawBleAdapterScanner(this._adapter);

  final RawBleAdapter _adapter;

  @override
  Future<List<BleScanResult>> scanFor({
    required String serviceUuid,
    required Duration duration,
  }) async {
    final byId = <String, BleScanResult>{};
    final stream = _adapter.startScan(serviceUuid: serviceUuid);
    final sub = stream.listen((r) => byId[r.deviceId] = r);
    try {
      await Future<void>.delayed(duration);
    } finally {
      await sub.cancel();
    }
    return byId.values.toList(growable: false);
  }
}
