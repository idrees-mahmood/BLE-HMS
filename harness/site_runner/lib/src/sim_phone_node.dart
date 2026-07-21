// One self-contained sim-phone bundle: BLEManager + BleTransport +
// TetherSession + VirtualPhone. SiteRunner spawns N of these (one per
// sim slot configured in SiteConfig).
//
// Mirrors the production mobile-app wiring at
// mobile-app/lib/main.dart:50-186 — same construction order, same
// classes, so test fidelity matches the real app.
//
// One production-fidelity wrinkle: the real app installs a
// `tetherSession.statusStream.listen` handler at app construction time
// (main.dart:198-210) that fires `performSync + announceDigest` the
// instant we land in Tethered, so the just-tethered phone immediately
// pulls anything the peer has and announces its current digest. Sim
// phones used to skip this; the late-join scenario (role 2 joins at
// T+30s and expects to converge via anti-entropy) needs it or there's
// nothing to trigger the initial pull. We install the same handler in
// `start()` so a SimPhoneNode behaves byte-identically to the real app
// from the moment it tethers.
//
// **Pinned-ESP path** (`pinnedEspDeviceId`): On macOS the
// `flutter_reactive_ble` plugin asserts when two `FlutterReactiveBle`
// instances try to scan concurrently
// (reactive_ble_mobile/PluginController.swift:167). Each SimPhoneNode
// instantiates its own BLEManager (its own FlutterReactiveBle), so a
// second SimPhoneNode spawning while the first is still scan-active
// (TetherSession continues to scan for roaming after Tethered) crashes
// the plugin and the late-joining role's spawn fails with `ble_failure`.
// To avoid this, SiteRunner remembers the ESP id the first role
// tethered to and passes it to subsequent SimPhoneNodes via
// `pinnedEspDeviceId`. The pinned path BYPASSES TetherSession's scan
// entirely and uses `BLEManager.connect(deviceId)` directly — no scan,
// no plugin contention. Production-fidelity trade: pinned roles lose
// roaming and scan-driven reconnect. Acceptable for the V1 harness
// model where all sim phones at a site tether to the same physical
// ESP anyway.

import 'dart:async';
import 'dart:io' show stderr;

import 'package:hms_offline/features/sync/ble_client.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/conflict_reconciler.dart';
import 'package:hms_offline/features/sync/tether/auto_sync_scheduler.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/sync/transport/ble_transport.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

typedef BleManagerFactory = BleClient Function();
typedef TetherSessionFactory = TetherSession Function(BleClient);

class SimPhoneNode {
  final String deviceId;
  final String deviceName;
  final BleClient Function() bleManagerFactory;
  final TetherSessionFactory tetherSessionFactory;

  /// When non-null, skip TetherSession's scan and connect directly to
  /// this ESP id via BLEManager.connect. See file header for why.
  final String? pinnedEspDeviceId;

  late final BleClient _ble;
  late final BleTransport _transport;

  /// Null on the pinned path — we don't need TetherSession's state
  /// machine when we're connecting to a known ESP id, and instantiating
  /// it would subscribe to the shared adapter-status stream a second
  /// time (or run BLE event listeners we don't want).
  TetherSession? _tether;
  late final VirtualPhone virtualPhone;

  /// Production-fidelity sync scheduler. Mirrors main.dart's
  /// composition root: Drift table-update debounce → performSync on
  /// the active peer, plus a periodic safety-net flush. Without this
  /// each phone only shipped data ONCE (during the initial on-Tethered
  /// handshake); subsequent CRUD actions accumulated locally and the
  /// peer never saw them. This is the canonical production path.
  AutoSyncScheduler? _autoSync;
  ConflictReconciler? _conflictReconciler;

  StreamSubscription<TetherStatus>? _onTetheredSub;
  StreamSubscription<BleEvent>? _pinnedBleEventSub;

  /// Synthetic status stream for the pinned path — TetherSession is
  /// not driven, so we manufacture our own TetherStatus transitions
  /// (Searching → Tethered on connect / Disconnected on disconnect)
  /// that the existing on-Tethered handshake + SiteRunner's status
  /// listener can consume unchanged.
  final StreamController<TetherStatus> _pinnedStatusCtrl =
      StreamController<TetherStatus>.broadcast();
  TetherStatus _pinnedStatus = const Idle();

  bool _started = false;
  bool _disposed = false;

  /// When true (default), install the production-fidelity on-Tethered
  /// handshake that fires `performSync + announceDigest` against the
  /// peer the moment we land in Tethered. Tests that drive sync
  /// explicitly can opt out via `installOnTetheredHandshake: false`.
  final bool installOnTetheredHandshake;

  SimPhoneNode({
    required this.deviceId,
    required this.deviceName,
    required this.bleManagerFactory,
    required this.tetherSessionFactory,
    this.installOnTetheredHandshake = true,
    this.pinnedEspDeviceId,
  });

  bool get _isPinned => pinnedEspDeviceId != null;

  /// Latest tether status. `Idle` before [start()] runs. For pinned
  /// nodes this is our synthetic status; for unpinned nodes it's
  /// TetherSession's.
  TetherStatus get tetherStatus {
    if (!_started) return const Idle();
    return _isPinned ? _pinnedStatus : _tether!.status;
  }

  /// Stream of TetherStatus transitions. Subscribe AFTER [start()] for
  /// state changes. Pinned nodes get the synthetic stream; unpinned
  /// get TetherSession's.
  Stream<TetherStatus> get statusStream {
    if (!_started) return const Stream.empty();
    return _isPinned ? _pinnedStatusCtrl.stream : _tether!.statusStream;
  }

  /// Public BleTransport reference — used by VirtualPhone setup +
  /// telemetry bridges in SiteRunner.
  BleTransport get transport => _transport;

  /// Public BleClient reference — used by SiteRunner so it can wire
  /// scan-result telemetry into the dashboard.
  BleClient get bleManager => _ble;

  bool get isDisposed => _disposed;

  Future<void> start() async {
    if (_started) {
      throw StateError('SimPhoneNode.start() called twice');
    }
    _started = true;
    _ble = bleManagerFactory();
    _transport = BleTransport(_ble);
    // Skip TetherSession entirely on the pinned path. Construction
    // would subscribe to the shared adapter-status stream + the BLE
    // events stream, then never be used — wasted resources, and on
    // single-subscription adapter streams it would crash with
    // "Stream has already been listened to".
    if (!_isPinned) {
      _tether = tetherSessionFactory(_ble);
    }
    virtualPhone = VirtualPhone(
      deviceId: deviceId,
      deviceName: deviceName,
      transport: _transport,
    );
    await virtualPhone.setup();

    // Production-fidelity sync triggers. main.dart:124-141 instantiates
    // these and ..start()s the scheduler. Without them, post-CRUD
    // writes never ship to the peer — each phone fires sync once
    // (initial on-Tethered handshake) then silently accumulates rows
    // locally. Tighter cadence than production (debounce 500ms vs 3s,
    // periodic 10s vs 2min) so harness scenarios converge in seconds
    // rather than minutes.
    _conflictReconciler = ConflictReconciler(
      db: virtualPhone.db,
      patientsDao: virtualPhone.db.patientsDao,
      medicalRecordsDao: virtualPhone.db.medicalRecordsDao,
      branchesDao: virtualPhone.db.conflictBranchesDao,
    );
    _autoSync = AutoSyncScheduler(
      db: virtualPhone.db,
      syncEngine: virtualPhone.syncEngine,
      reconciler: _conflictReconciler,
      debounce: const Duration(milliseconds: 500),
      periodicInterval: const Duration(seconds: 10),
    )..start();

    // Wire the unified status stream to BOTH the AutoSyncScheduler
    // (so post-CRUD writes have a peer to ship to) AND the optional
    // on-Tethered handshake (mirrors main.dart:198-210 verbatim).
    _onTetheredSub = statusStream.listen((status) async {
      if (status is Tethered) {
        // Hand the freshly-attached peer id to the scheduler so its
        // next debounce/periodic flush targets the right node.
        _autoSync?.setActivePeer(status.deviceId);
        if (installOnTetheredHandshake) {
          // Order matters: performSync first so
          // any local rows ship to the peer before the digest is
          // computed; announceDigest second so the peer compares
          // against state *after* the just-sent delta. Otherwise a
          // peer comparing against the pre-flush digest would request
          // a full sync of rows already on the wire.
          try {
            await virtualPhone.syncEngine.performSync(status.deviceId);
            await virtualPhone.syncEngine.announceDigest(status.deviceId);
          } catch (_) {
            // Best-effort handshake — a failure here doesn't poison
            // the tether state machine. The scheduler's next debounce
            // tick will retry the ship anyway.
          }
        }
      } else {
        // Lost the link — clear the active peer so debounce timers
        // don't keep firing performSync against a dead node.
        _autoSync?.setActivePeer(null);
      }
    });
  }

  void _setPinnedStatus(TetherStatus s) {
    if (s == _pinnedStatus) return;
    _pinnedStatus = s;
    stderr.writeln('[SimPhoneNode $deviceId] pinned-tether status → $s');
    _pinnedStatusCtrl.add(s);
  }

  /// Begin the tether lifecycle. Unpinned: mirrors what the mobile app
  /// calls on app-foreground (TetherSession scan + auto-connect +
  /// backoff/reconnect + roaming). Pinned: skip scan, connect directly
  /// to [pinnedEspDeviceId], manufacture a Tethered status.
  Future<void> beginTether() async {
    if (!_isPinned) {
      await _tether!.onAppForeground();
      return;
    }
    final pinned = pinnedEspDeviceId!;
    stderr.writeln('[SimPhoneNode $deviceId] beginTether (pinned to $pinned) — '
        'bypassing scan, direct BLEManager.connect');
    _setPinnedStatus(Searching(since: DateTime.now()));
    // Register the BLE-event listener BEFORE calling _ble.connect so a
    // synchronous deviceConnected emission can't be missed (events is a
    // broadcast stream; late listeners would drop earlier events).
    //
    // BLEManager.connect() returns IMMEDIATELY after registering its
    // own connectToDevice() subscription — the actual connection state
    // changes + MTU negotiation arrive via the listener AFTER the
    // Future resolves. Treating connect()'s return as "tethered" was
    // the bug that broke divergence-sync's Mac smoke (every GATT
    // write failed because services weren't discovered yet).
    //
    // Tethered fires ONLY on receipt of BleEventType.deviceConnected,
    // which BLEManager emits after MTU negotiation + notification
    // subscription completes — i.e. when GATT is actually ready.
    _pinnedBleEventSub = _ble.events.listen((ev) {
      if (ev.deviceId != pinned) return;
      switch (ev.type) {
        case BleEventType.deviceConnected:
          _setPinnedStatus(Tethered(
            deviceId: pinned,
            deviceName: 'pinned-esp',
            rssi: 0,
            lastSyncAt: null,
          ));
        case BleEventType.deviceDisconnected:
          _setPinnedStatus(const Disconnected(reason: 'peer dropped'));
        case BleEventType.error:
          _setPinnedStatus(
              Disconnected(reason: 'ble error: ${ev.errorMessage}'));
        case BleEventType.deviceDiscovered:
        case BleEventType.messageReceived:
          // Not status-relevant for the pinned-tether lifecycle.
          break;
      }
    });
    try {
      // connect() is fire-and-forget — it registers the connectToDevice
      // subscription and returns. The listener above will flip status
      // to Tethered when the real connection is up.
      await _ble.connect(pinned);
    } catch (e) {
      _setPinnedStatus(Disconnected(reason: 'connect failed: $e'));
      rethrow;
    }
  }

  Future<void> stop() async {
    if (_disposed) return;
    _disposed = true;
    if (_started) {
      await _onTetheredSub?.cancel();
      _onTetheredSub = null;
      await _pinnedBleEventSub?.cancel();
      _pinnedBleEventSub = null;
      if (!_pinnedStatusCtrl.isClosed) {
        await _pinnedStatusCtrl.close();
      }
      // Tear down the sync scheduler before the DB closes — otherwise
      // a pending debounce-tick performSync could run against a closed
      // AppDatabase and throw.
      await _autoSync?.dispose();
      _autoSync = null;
      _conflictReconciler = null;
      if (_isPinned) {
        // We bypassed TetherSession so it never owned a connection;
        // disconnect via BLEManager directly.
        try {
          await _ble.disconnect(pinnedEspDeviceId!);
        } catch (_) {
          // Best-effort
        }
      } else {
        await _tether!.dispose();
      }
      await virtualPhone.teardown();
      // BleTransport.dispose() also calls _ble.dispose() — single cleanup path.
      await _transport.dispose();
    }
  }
}
