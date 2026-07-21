// DeviceInventory — persistent observer of devices visible to this
// laptop. Sources: SiteConfig.attachedPhones (static), any
// preflight or runtime BLE scan that flows through `observeScan`,
// and explicit phone reachability updates from `recordPhonePresence`.
//
// Why a separate class from PreflightChecker:
//   - The F6 UI's "Devices" panel needs a live stream of what's
//     connected; PreflightChecker is a one-shot per-launch operation.
//   - Stale BLE entries (ESP32 power-cycled, no longer advertising)
//     prune themselves after `staleAfter` — the panel shouldn't show
//     "last seen 4 hours ago" forever.
//   - A future "rescan ESP32" button on the local UI feeds this
//     instance directly.
//
// Snapshot equality + de-duplication: emit only when the snapshot
// content meaningfully changes (different set of devices, or a
// device's state flipped). Same scan repeated 30 times shouldn't
// fire 30 widget rebuilds.

import 'dart:async';
import 'dart:collection';

import 'package:harness_shared/shared.dart';

import '../ble/raw_ble_adapter.dart';

/// Default freshness window for BLE-observed devices. After this
/// elapses without a new scan observation, a device flips from
/// `present` to `missing` in the snapshot. Picked at ~3× the
/// `PEER_RESCAN_INTERVAL_MS` cadence the ESP32 firmware uses, so a
/// healthy ESP32 always stays present.
const Duration kInventoryStaleAfter = Duration(minutes: 2);

/// Single observation slot for a device the inventory has seen.
class _Entry {
  _Entry({
    required this.kind,
    required this.deviceId,
    required this.lastSeenAtMs,
    this.state = DeviceState.present,
    this.rssi,
  });

  final String kind;
  final String? deviceId;
  int lastSeenAtMs;
  DeviceState state;
  int? rssi;
}

/// Immutable snapshot of what the inventory believes is connected
/// right now. Pairs with the F6 UI's Devices panel — consumed via
/// the `snapshots` broadcast stream.
class DeviceInventorySnapshot {
  /// `null` `deviceId` slots represent aggregate sim capacity (no
  /// per-instance ids; the count is implicit in simSlots).
  final List<DeviceStatus> devices;

  /// Per-device last-seen wall-clock (ms since epoch). Indexed by
  /// `${kind}|${deviceId ?? ""}`. Null if the device has never been
  /// observed (e.g. an attachedPhone that hasn't been pinged yet).
  final Map<String, int> lastSeenByKey;

  const DeviceInventorySnapshot({
    required this.devices,
    required this.lastSeenByKey,
  });

  factory DeviceInventorySnapshot.empty() => const DeviceInventorySnapshot(
        devices: [],
        lastSeenByKey: {},
      );

  Map<String, Object?> toJson() => {
        'devices': devices.map((d) => d.toJson()).toList(),
        'last_seen_by_key': lastSeenByKey,
      };
}

class DeviceInventory {
  DeviceInventory({
    required this.site,
    required Iterable<String> attachedPhoneIds,
    required this.simSlots,
    Duration staleAfter = kInventoryStaleAfter,
    DateTime Function()? wallClock,
  })  : _staleAfter = staleAfter,
        _wallClock = wallClock ?? DateTime.now {
    // Seed entries for attached phones with state=missing (we
    // haven't pinged yet) and lastSeenAtMs=0 so they show up in the
    // panel as "configured, not yet verified".
    for (final id in attachedPhoneIds) {
      _entries['phone|$id'] = _Entry(
        kind: 'phone',
        deviceId: id,
        lastSeenAtMs: 0,
        state: DeviceState.missing,
      );
    }
    // Sim aggregate row.
    if (simSlots > 0) {
      _entries['sim|'] = _Entry(
        kind: 'sim',
        deviceId: null,
        lastSeenAtMs: _wallClock().millisecondsSinceEpoch,
      );
    }
    _emit();
  }

  final String site;
  final int simSlots;
  final Duration _staleAfter;
  final DateTime Function() _wallClock;

  final LinkedHashMap<String, _Entry> _entries = LinkedHashMap();
  final StreamController<DeviceInventorySnapshot> _ctrl =
      StreamController<DeviceInventorySnapshot>.broadcast();

  DeviceInventorySnapshot _last = DeviceInventorySnapshot.empty();

  Stream<DeviceInventorySnapshot> get snapshots => _ctrl.stream;
  DeviceInventorySnapshot get current => _last;

  /// Record a fresh BLE scan. Every result is treated as an `esp32`
  /// observation (the only BLE-discovered kind in our stack today);
  /// the entry's state becomes `present` and lastSeen updates.
  /// Existing entries that aren't in [results] keep their state but
  /// risk going stale on the next prune.
  void observeScan(List<BleScanResult> results) {
    final nowMs = _wallClock().millisecondsSinceEpoch;
    for (final r in results) {
      final key = 'esp32|${r.deviceId}';
      _entries[key] = _Entry(
        kind: 'esp32',
        deviceId: r.deviceId,
        lastSeenAtMs: nowMs,
        state: DeviceState.present,
        rssi: r.rssi,
      );
    }
    _pruneStale();
    _emit();
  }

  /// Record a phone reachability check result.
  void recordPhonePresence(String deviceId, bool reachable) {
    final key = 'phone|$deviceId';
    final entry = _entries[key] ??
        _Entry(
          kind: 'phone',
          deviceId: deviceId,
          lastSeenAtMs: 0,
          state: DeviceState.missing,
        );
    entry.state = reachable ? DeviceState.present : DeviceState.unreachable;
    if (reachable) {
      entry.lastSeenAtMs = _wallClock().millisecondsSinceEpoch;
    }
    _entries[key] = entry;
    _emit();
  }

  /// Force a fresh emission with the current state — useful when the
  /// UI subscribes and wants the initial snapshot. Bypasses dedup so
  /// the subscriber receives a snapshot even if nothing has changed
  /// since the last emit.
  void republish() => _emit(force: true);

  void _pruneStale() {
    final nowMs = _wallClock().millisecondsSinceEpoch;
    final staleMs = _staleAfter.inMilliseconds;
    for (final entry in _entries.values) {
      if (entry.kind != 'esp32') continue; // only BLE entries go stale
      if (entry.lastSeenAtMs > 0 && (nowMs - entry.lastSeenAtMs) > staleMs) {
        entry.state = DeviceState.missing;
        entry.rssi = null;
      }
    }
  }

  void _emit({bool force = false}) {
    final devices = _entries.values
        .map((e) => DeviceStatus(
              kind: e.kind,
              deviceId: e.deviceId,
              state: e.state,
              rssi: e.rssi,
            ))
        .toList(growable: false);
    final lastSeen = <String, int>{
      for (final entry in _entries.entries)
        if (entry.value.lastSeenAtMs > 0) entry.key: entry.value.lastSeenAtMs,
    };
    final next = DeviceInventorySnapshot(
      devices: devices,
      lastSeenByKey: lastSeen,
    );
    if (!force && _isEqual(next, _last)) return; // dedup unless forced
    _last = next;
    _ctrl.add(next);
  }

  bool _isEqual(DeviceInventorySnapshot a, DeviceInventorySnapshot b) {
    if (a.devices.length != b.devices.length) return false;
    for (var i = 0; i < a.devices.length; i++) {
      final x = a.devices[i];
      final y = b.devices[i];
      if (x.kind != y.kind ||
          x.deviceId != y.deviceId ||
          x.state != y.state ||
          x.rssi != y.rssi) {
        return false;
      }
    }
    if (a.lastSeenByKey.length != b.lastSeenByKey.length) return false;
    for (final k in a.lastSeenByKey.keys) {
      if (a.lastSeenByKey[k] != b.lastSeenByKey[k]) return false;
    }
    return true;
  }

  Future<void> dispose() async {
    if (!_ctrl.isClosed) await _ctrl.close();
  }
}
