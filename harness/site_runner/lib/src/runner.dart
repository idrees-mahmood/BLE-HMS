// harness/site_runner/lib/src/runner.dart
import 'dart:async';
import 'dart:io' show Platform, stderr;

import 'package:harness_shared/shared.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show BleEventType;
import 'package:hms_offline/features/sync/tether/tether_session.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

import 'ble/raw_ble_adapter.dart';
import 'control/test_mode_dispatcher.dart';
import 'discovery_bridge.dart';
import 'scenario/worker_role_peer.dart';
import 'worker/ble_proxy_handle.dart';
import 'worker/ble_proxy_spawner.dart';
import 'worker/worker_spawner.dart';
import 'dispatch/action_registry.dart';
import 'dispatch/node_dispatcher.dart';
import 'dispatch/query_registry.dart';
import 'dispatch/runtime_facade.dart';
import 'dispatch/v1_action_handlers.dart';
import 'dispatch/v1_query_handlers.dart';
import 'event_emitter.dart';
import 'preflight/device_inventory.dart';
import 'preflight/preflight_ble_scanner.dart';
import 'preflight/preflight_checker.dart';
import 'run_state_broadcaster.dart';
import 'scenario/local_role_peer.dart';
import 'scenario/role_lifecycle.dart';
import 'scenario/role_peer.dart';
import 'scenario/scenario_event_emitter.dart';
import 'sim_phone_node.dart';
import 'site_config.dart';
import 'transport/real_ble_transport.dart';
import 'ws_client.dart';

/// Controls whether `_spawnPeerForRole` uses in-process [LocalRolePeer]
/// or out-of-process [WorkerRolePeer] spawning.
///
/// - [always]: always spawn a child subprocess, even for single-assignment runs.
/// - [auto]: spawn in-process when there is exactly 1 assignment; spawn a
///   subprocess when there are 2+ assignments so each role gets its own
///   Dart isolate and BLEManager instance.
/// - [never]: always use [LocalRolePeer] (single-process). Useful for tests
///   and for hardware sites where the production BLE stack manages concurrency
///   differently.
enum WorkerMode { always, auto, never }

WorkerMode _parseWorkerMode(String? raw) {
  switch (raw) {
    case 'always':
      return WorkerMode.always;
    case 'never':
      return WorkerMode.never;
    default:
      return WorkerMode.auto;
  }
}

class SiteRunner {
  final SiteConfig config;
  final RawBleAdapter Function() adapterFactory;

  /// Optional dispatcher that broadcasts BEGIN/STEP/END to every
  /// locally co-located device kind (UART → ESP32, ADB → phones,
  /// in-process → sim endpoints). When null, inbound Begin/Step/End
  /// frames from the director are still observed but no local
  /// broadcast happens — useful for tests that only care about the
  /// transport layer.
  final TestModeDispatcher? testModeDispatcher;

  /// Factory for the production BLE stack. When null, SiteRunner falls
  /// back to the legacy RealBleTransport path (used by unit tests that
  /// inject a MockBleAdapter via adapterFactory). Production main.dart
  /// supplies a real factory:
  ///   `() => BLEManager(const MessageHandler())`.
  final BleManagerFactory? bleManagerFactory;

  /// Factory for the TetherSession that drives each SimPhoneNode. When
  /// null, defaults to a stock TetherSession without preflight or
  /// adapter-status wiring. Production main.dart supplies a factory
  /// that wires those in.
  final TetherSessionFactory? tetherSessionFactory;

  /// Override the worker-mode resolution for tests. When null (the
  /// default), [_effectiveWorkerMode] reads [Platform.environment]
  /// (key `FYP_WORKER_MODE`, values `always|auto|never`; default `auto`).
  final WorkerMode? workerModeOverride;

  /// Spawner used when [_effectiveWorkerMode] resolves to worker mode.
  /// Injectable via [_workerSpawnerOverride] for tests.
  final WorkerSpawner? _workerSpawnerOverride;

  final List<RealBleTransport> _transports = [];
  final List<VirtualPhone> _phones = [];
  // ignore: strict_raw_type
  final List<StreamSubscription<dynamic>> _eventSubs = [];
  final List<PeerDiscoveryBridge> _discoveryBridges = [];

  /// Per-sim-slot SimPhoneNodes (production stack). Empty when the
  /// legacy transport path is used (no bleManagerFactory supplied).
  /// Populated lazily by `RoleLifecycle` once `WsBegin` arrives.
  final List<SimPhoneNode> _nodes = [];

  /// Public accessor for the spawned SimPhoneNodes. Empty in the
  /// legacy unit-test path. This list is also
  /// empty between `start()` and `WsBegin` — nodes are only spawned by
  /// the RoleLifecycle on `WsBegin`.
  List<SimPhoneNode> get nodes => List.unmodifiable(_nodes);
  StreamSubscription<WsMessage>? _wsInboundSub;
  WsClient? _ws;

  /// Test-injected outbound sink. When non-null (set via [startForTest]),
  /// the runner's reply path writes here instead of going through the
  /// WsClient. Lets tests observe WsPrepareResult / WsReady / WsRoleJoined
  /// without standing up a real WebSocket server.
  void Function(WsMessage)? _outboundForTest;

  /// Per-run RoleLifecycle, created on WsBegin and torn down on
  /// WsEnd/WsAbort. Holds the spawn Timers + already-spawned nodes.
  RoleLifecycle? _lifecycle;

  /// Per-run NodeDispatcher, created on WsBegin alongside the lifecycle.
  /// Routes action/query requests onto the registered runtimes.
  NodeDispatcher? _dispatcher;

  /// Assignments cached from the most recent `WsPrepare`. Consumed by
  /// `_onBegin` to build the RoleLifecycle.
  List<RoleAssignment>? _currentAssignments;

  /// Test-injected overrides for the per-run RoleLifecycle. When set,
  /// `_onBegin` builds the lifecycle with these instead of the real
  /// `LocalRolePeer` factory. Used by `runner_lifecycle_test.dart` to
  /// drive the WsBegin path without a real BLE stack.
  SpawnPeerFn? _spawnPeerOverride;
  int Function()? _nowMsOverride;
  int Function()? _clockOffsetMsOverride;

  /// Dedicated BLE adapter for preflight scans. Separate from the sim-phone
  /// adapters so a
  /// preflight scan doesn't disturb an in-flight scenario's BLE
  /// state. Created lazily on first preflight rather than at start()
  /// so sim-only sites never pay for an adapter they won't use.
  RawBleAdapter? _preflightAdapter;
  final PreflightChecker? _preflightCheckerOverride;
  PreflightChecker? _preflightChecker;

  /// Long-lived inventory of devices visible to this site. Seeded from
  /// SiteConfig at construction (attached phones marked missing until
  /// pinged; sim aggregate row present). Updated by preflight scans
  /// (observeScan), explicit phone pings (recordPhonePresence), and
  /// the UI's [rescanDevices] callback. F6's DevicesPanel subscribes
  /// to `inventory.snapshots`.
  late final DeviceInventory _inventory;

  /// Run-state stream consumed by the F6 RunStatePanel + (eventually)
  /// fanned over the dashboard WS to F5. Created lazily in `start()`
  /// once the WsClient exists so it can subscribe to the inbound
  /// stream; null until then.
  RunStateBroadcaster? _runStateBroadcaster;

  /// True while a UI-triggered rescan is running. Throttles the
  /// rescan button so concurrent presses don't queue duplicate scans.
  bool _rescanInFlight = false;

  /// Periodic background ESP scan — keeps DeviceInventory fresh so
  /// every WsRegister send reflects the current radio state, not a
  /// one-shot 5s window at startup that might have missed the ESP.
  Timer? _periodicEspScanTimer;

  /// Subscription to the in-flight preflight scan (if any). Held so
  /// `_stopPeriodicEspScan` can cancel a scan that's already running
  /// when WsBegin arrives — otherwise the scan keeps owning the BLE
  /// radio for the rest of its 5s window and BLEManager's tether
  /// scan crashes the plugin
  /// (reactive_ble_mobile/PluginController.swift:167 asserts on
  /// concurrent scans across FlutterReactiveBle instances).
  StreamSubscription<BleScanResult>? _activeEspScanSub;

  /// Subscription to inventory snapshots so capacity-update
  /// WsRegisters can be pushed to the director when the ESP set
  /// changes (without waiting for a WS reconnect).
  StreamSubscription<DeviceInventorySnapshot>? _inventorySub;

  /// Last availableEsps list we shipped upstream. Deduped against
  /// each inventory snapshot to avoid spamming the director with
  /// unchanged registers.
  List<String> _lastAdvertisedEsps = const <String>[];

  /// ESP id the most-recently-tethered SimPhoneNode connected to.
  /// Used by `_spawnNodeForRole` to pin later roles to the same ESP
  /// (skipping their scan, avoiding the concurrent-scan plugin
  /// assertion on macOS). Cleared on _onEnd/_onAbort so the next
  /// run discovers fresh.
  String? _lastTetheredEspId;

  /// Visible-for-testing override: when non-null, [start] uses this
  /// scan duration instead of the production 5s. Lets unit tests
  /// drop the scan to a few milliseconds without mocking the adapter.
  final Duration? initialEspScanDurationForTest;

  /// One ble-proxy process PER spawned worker. Each worker gets its own
  /// proxy → its own CBCentralManager → its own BLE connection → a
  /// DISTINCT connHandle on the ESP.
  ///
  /// A single shared proxy multiplexes every sim phone onto ONE BLE handle,
  /// which collapses the ESP's per-device routing: `RoutingTable` maps
  /// connHandle→deviceId 1:1, `getPhoneHandles` excludes by deviceId, and
  /// the proxy fans every frame out to every client — so two sim phones on
  /// one handle can be neither addressed nor excluded independently (the
  /// ESP's delivered-ledger mis-attributes, re-shipping dupes while the
  /// genuinely-missing rows never land), and a phone sees its own writes
  /// echoed back. Per-worker proxies make the harness byte-identical to N
  /// real phones on one ESP. Torn down in [stop()].
  final List<BleProxyHandle> _workerProxies = [];

  SiteRunner({
    required this.config,
    required this.adapterFactory,
    this.testModeDispatcher,
    PreflightChecker? preflightChecker,
    this.bleManagerFactory,
    this.tetherSessionFactory,
    this.initialEspScanDurationForTest,
    this.workerModeOverride,
    WorkerSpawner? workerSpawner,
  })  : _preflightCheckerOverride = preflightChecker,
        _workerSpawnerOverride = workerSpawner {
    _inventory = DeviceInventory(
      site: config.site,
      attachedPhoneIds: config.attachedPhones.map((p) => p.deviceId),
      simSlots: config.simSlots,
    );
  }

  /// Resolve the effective worker mode: use the constructor override when
  /// supplied, otherwise read [Platform.environment].
  WorkerMode _effectiveWorkerMode(int assignmentCount) {
    final mode = workerModeOverride ??
        _parseWorkerMode(Platform.environment['FYP_WORKER_MODE']);
    return mode;
  }

  /// True when the resolved worker mode + assignment count imply that
  /// subprocess-per-role spawning should be used.
  bool _shouldUseWorker(int assignmentCount) {
    switch (_effectiveWorkerMode(assignmentCount)) {
      case WorkerMode.always:
        return true;
      case WorkerMode.never:
        return false;
      case WorkerMode.auto:
        return assignmentCount > 1;
    }
  }

  /// Public accessor for the device inventory. Subscribed by F6's
  /// DevicesPanel; safe to call before [start()].
  DeviceInventory get inventory => _inventory;

  /// Public accessor for the run-state broadcaster. Null until
  /// [start()] runs (the broadcaster needs the WsClient's inbound
  /// stream). F6 wires up to this after start() completes.
  RunStateBroadcaster? get runStateBroadcaster => _runStateBroadcaster;

  /// Public accessor for the WsClient. F6's HeaderStrip polls
  /// `isConnected` and `clockOffsetMs` for the status indicator.
  /// Null until [start()] runs.
  WsClient? get wsClient => _ws;

  /// Visible-for-testing hook so tests can drive the same code path
  /// the WS listener uses without wiring a full BLE stack.
  Future<void> handleIncomingForTest(WsMessage msg) => _onIncoming(msg);

  /// Send a WsMessage upstream — either via the test-injected outbound
  /// sink (when [startForTest] was used) or via the live WsClient.
  void _sendOutbound(WsMessage msg) {
    final sink = _outboundForTest;
    if (sink != null) {
      sink(msg);
      return;
    }
    // No outbound test sink: ship through the real WS client. Best-effort
    // — sendMessage no-ops when the socket isn't connected.
    unawaited(_ws?.sendMessage(msg) ?? Future<void>.value());
  }

  /// Dispatches inbound director→laptop frames. Run-management frames
  /// (Prepare/Begin/End/Abort) drive the on-laptop
  /// scenario runtime; broadcast frames (Begin/Step/End) additionally
  /// fan to [testModeDispatcher] when wired.
  Future<void> _onIncoming(WsMessage msg) async {
    switch (msg) {
      case WsBegin(:final testId):
        // Local-broadcast half (existing behaviour) — still routes to the
        // co-located UART/ADB/sim endpoints when a dispatcher is wired.
        if (testModeDispatcher != null) {
          await testModeDispatcher!.begin(testId: testId, step: 'setup');
        }
        // Scenario-runtime half — only fires when a prior
        // WsPrepare cached an assignment list. Without that the
        // RoleLifecycle has nothing to schedule.
        await _onBegin(msg);
      case WsStep(:final step):
        if (testModeDispatcher == null) return;
        await testModeDispatcher!.step(step);
      case WsEnd():
        if (testModeDispatcher != null) {
          await testModeDispatcher!.end();
        }
        await _onEnd(msg);
      case WsAbort(:final testId, :final reason):
        // Operator-triggered abort: tell the test-mode dispatcher to
        // stop, then echo `WsEnd { aborted: true }` so the director's
        // post-run path records a clean aborted entry rather than a
        // hung-with-no-end one. testModeDispatcher.end() is
        // idempotent so the order is robust to a racing graceful end.
        if (testModeDispatcher != null) {
          await testModeDispatcher!.end();
        }
        await _onAbort(msg);
        // Echo a `WsEnd { aborted: true }` upstream so the director
        // records a clean aborted entry instead of "hung with no end".
        _sendOutbound(WsEnd(
          testId: testId,
          aborted: true,
          abortReason: reason,
        ));
      case WsPrepare():
        await _onPrepare(msg);
      case WsPrepareResult():
        // Laptop → director direction; SiteRunner never receives one
        // inbound. Exhaustive-switch placeholder.
        break;
      // Other inbound message types are not expected on this side of
      // the wire; ignore defensively. WsActionRequest / WsQueryRequest
      // are picked up by the NodeDispatcher's own listener on the same
      // inbound stream — SiteRunner only sees them in passing here.
      case WsRegister():
      case WsRegisterAck():
        // RegisterAck is intercepted by WsClient for skew computation
        // (it's also re-emitted on the inbound stream so observers can
        // see it landed); SiteRunner has no business with it directly.
        break;
      case WsReady():
      case WsEventBatch():
      case WsActionRequest():
      case WsActionResponse():
      case WsQueryRequest():
      case WsQueryResponse():
      case WsRoleJoined():
      case WsRoleLeft():
        // Laptop → director direction (or NodeDispatcher's own listener
        // handles requests). SiteRunner has nothing to do here.
        break;
    }
  }

  /// Run preflight, ship the result upstream, cache assignments for the
  /// matching WsBegin. The preflight result is *always* emitted (the checker
  /// never throws) so the director's preflight timeout doesn't need to
  /// fire on the happy path.
  Future<void> _onPrepare(WsPrepare msg) async {
    _currentAssignments = msg.assignments;
    final checker = _ensurePreflightChecker();
    final result = await checker.check(
      testId: msg.testId,
      assignments: msg.assignments,
    );
    _sendOutbound(result);
    if (result.ok) {
      _sendOutbound(WsReady(testId: msg.testId, site: config.site));
    }
  }

  /// On WsBegin: stand up the per-run ScenarioEventEmitter, registries,
  /// NodeDispatcher, and RoleLifecycle. The lifecycle's `spawnNode`
  /// factory constructs a real SimPhoneNode + wires sync-event
  /// listeners; `onRoleReady` registers the runtime against the
  /// dispatcher's map so subsequent WsActionRequests can route.
  Future<void> _onBegin(WsBegin begin) async {
    // Pause the preflight periodic ESP scan for the duration of this
    // run. BLEManager (inside SimPhoneNode) is about to start its
    // own tether scan on a separate FlutterReactiveBle instance;
    // concurrent scans across instances crash the iOS/macOS plugin
    // (reactive_ble_mobile/PluginController.swift:167 asserts).
    // Resumed in _onEnd / _onAbort. Capacity advertisement is
    // meaningful only between runs anyway.
    _stopPeriodicEspScan();

    // A duplicate WsBegin for
    // the same testId would overwrite _lifecycle/_dispatcher and leak
    // the previous per-run stack. Defensively tear the previous run
    // down first, regardless of testId. The director will never send
    // back-to-back WsBegins in normal operation; this guards against
    // misbehaving directors / reconnect-during-run replays.
    if (_lifecycle != null || _dispatcher != null) {
      await _lifecycle?.abortAll();
      await _dispatcher?.stop();
      for (final s in _eventSubs) {
        await s.cancel();
      }
      _eventSubs.clear();
      _lifecycle = null;
      _dispatcher = null;
      // A leaked prior run must not leave proxies holding the ESP.
      await _shutdownWorkerProxies();
    }
    final assignments = _currentAssignments;
    if (assignments == null) {
      // No prior WsPrepare — nothing to spawn. Defensively flag this
      // back to the director as an abort so the run doesn't sit in
      // "begun but no roles ever join" limbo.
      stderr.writeln(
          '[site_runner ${config.site}] _onBegin testId=${begin.testId}: '
          'NO ASSIGNMENTS — aborting (WsBegin without prior WsPrepare)');
      final outboundForError = _outboundForTest ?? _wsOutbound();
      outboundForError(WsAbort(
        testId: begin.testId,
        reason: 'WsBegin received without prior WsPrepare',
      ));
      return;
    }
    final assignmentSummary = assignments
        .map((a) => 'role=${a.roleId} device=${a.deviceId ?? "auto"} '
            'joinAt=${a.joinAtMs ?? 0}ms')
        .join(' | ');
    stderr.writeln(
        '[site_runner ${config.site}] _onBegin testId=${begin.testId}: '
        'spawning ${assignments.length} role(s): $assignmentSummary');
    final outbound = _outboundForTest ?? _wsOutbound();
    final inbound = _ws?.inbound ?? const Stream<WsMessage>.empty();
    final clockOffsetMsFn =
        _clockOffsetMsOverride ?? (() => _ws?.clockOffsetMs ?? 0);

    final emitter = ScenarioEventEmitter(
      testId: begin.testId,
      site: config.site,
      // Snapshot the offset at emitter-construct time; events emitted
      // during this run all use this same offset (the WS skew is
      // resampled per-run, not per-event).
      clockOffsetMs: clockOffsetMsFn(),
      sink: (batch) {
        // In production the events go through WsClient.emitEvents
        // (which may buffer via LogBuffer); in test mode we shed them
        // onto the outbound sink as a WsEventBatch so the test can see
        // them. The emitter contract is `void Function(List<Event>)`,
        // so we pick the right shape based on whether _ws is wired.
        if (_outboundForTest != null) {
          _outboundForTest!(WsEventBatch(events: batch));
        } else {
          unawaited(_ws?.emitEvents(batch) ?? Future<void>.value());
        }
      },
    );

    final actionRegistry = ActionRegistry();
    registerV1ActionHandlers(actionRegistry);
    final queryRegistry = QueryRegistry();
    registerV1QueryHandlers(queryRegistry);

    final dispatcher = NodeDispatcher(
      actionRegistry: actionRegistry,
      queryRegistry: queryRegistry,
      inbound: inbound,
      outbound: outbound,
      runtimes: <String, RuntimeFacade>{},
    );
    _dispatcher = dispatcher;
    await dispatcher.start();

    final lifecycle = RoleLifecycle(
      assignments: assignments,
      spawnPeer: _spawnPeerOverride ?? (a) => _spawnPeerForRole(a, emitter),
      onRoleReady: (roleId, runtime) {
        // NodeDispatcher took a defensive copy of the original runtime
        // map, so we must use its public registration API rather than
        // mutating a shared map reference.
        stderr.writeln('[site_runner ${config.site}] role $roleId ready: '
            'registering runtime for deviceId=${runtime.deviceId}');
        dispatcher.registerRuntime(runtime.deviceId, runtime);
      },
      outbound: outbound,
      testId: begin.testId,
      anchorWallTimeMs: begin.anchorWallTimeMs,
      nowMs: _nowMsOverride,
      clockOffsetMs: clockOffsetMsFn,
    );
    _lifecycle = lifecycle;
    await lifecycle.beginAll();
  }

  /// Default production `spawnPeer` factory: build a [RolePeer] (either
  /// [LocalRolePeer] or [WorkerRolePeer] depending on effective worker mode),
  /// wire sync-event listeners SYNCHRONOUSLY before calling [beginTether] so
  /// no events are dropped from the broadcast stream, then kick the tether
  /// lifecycle. Errors propagate so the RoleLifecycle's WsRoleLeft/WsAbort
  /// path can fire.
  ///
  /// **ESP pinning for late roles:** macOS flutter_reactive_ble crashes when
  /// two FlutterReactiveBle instances scan concurrently. `_lastTetheredEspId`
  /// is set by the tether-status listener whenever any node reaches Tethered.
  /// Subsequent spawns receive that id as `pinnedEspDeviceId`, which makes
  /// SimPhoneNode skip TetherSession's scan and call BLEManager.connect(id)
  /// directly. All sim phones at a site tether to the same physical ESP
  /// anyway, so this is semantically equivalent.
  Future<RolePeer> _spawnPeerForRole(
    RoleAssignment a,
    ScenarioEventEmitter emitter,
  ) async {
    final assignments = _currentAssignments ?? const <RoleAssignment>[];
    final useWorker = _shouldUseWorker(assignments.length);
    final deviceId = a.deviceId ?? 'sim-${config.site}-${a.roleId}';

    if (useWorker) {
      return _spawnWorkerPeer(a, deviceId, emitter);
    }
    return _spawnLocalPeer(a, deviceId, emitter);
  }

  /// Spawn a [WorkerRolePeer] via [WorkerSpawner]. Subscribes to
  /// [peer.eventStream] BEFORE calling [peer.beginTether] to avoid the
  /// broadcast-stream event-drop window.
  Future<RolePeer> _spawnWorkerPeer(
    RoleAssignment a,
    String deviceId,
    ScenarioEventEmitter emitter,
  ) async {
    // Pin priority: (1) any node already tethered, (2) the supervisor's
    // preflight ESP. In subprocess mode each child has its own
    // FlutterReactiveBle/CoreBluetooth scanner; multiple concurrent scans
    // across processes don't reliably receive advertisements on macOS, so
    // children scan-and-never-find. Pinning skips the child's scan and
    // calls BLEManager.connect(id) directly against the supervisor's
    // already-discovered ESP.
    final pinned = _lastTetheredEspId ?? _firstKnownEspId();
    if (pinned != null) {
      stderr.writeln(
          '[site_runner ${config.site}] _spawnWorkerPeer role=${a.roleId}: '
          'pinning to known ESP $pinned'
          '${_lastTetheredEspId == null ? " (from preflight inventory)" : ""}');
    } else {
      stderr.writeln(
          '[site_runner ${config.site}] _spawnWorkerPeer role=${a.roleId}: '
          'no known ESP — child will scan (likely to fail in subprocess mode)');
    }
    // Spawn a dedicated ble-proxy for THIS worker so it owns its own BLE
    // connection (distinct connHandle on the ESP). Gated on the production
    // BLE stack exactly as the old shared-proxy spawn was — the legacy/test
    // path (null bleManagerFactory) passes no port, same as before.
    final proxy = bleManagerFactory != null ? await _spawnWorkerProxy() : null;

    final spawner = _workerSpawnerOverride ?? const WorkerSpawner();
    final handle = await spawner.spawn(
      deviceId: deviceId,
      deviceName: 'Sim ${config.site}-${a.roleId}',
      site: config.site,
      roleId: a.roleId,
      pinnedEspDeviceId: pinned,
      proxyPort: proxy?.port,
    );
    final peer = WorkerRolePeer(
      deviceId: deviceId,
      roleId: a.roleId,
      handle: handle,
    );

    // Subscribe to tether events and event stream SYNCHRONOUSLY before
    // beginTether so no events are dropped from the broadcast streams.
    _wireSyncEvents(peer, emitter, isWorker: true);

    // Crash recovery: if the worker exits with a non-zero code
    // before the lifecycle's graceful endAll(), emit WsRoleLeft + WsAbort
    // upstream so the director marks the run aborted.
    final testId = emitter.testId;
    handle.exitCode.then((code) {
      if (code != 0 && _lifecycle != null) {
        // _lifecycle still present ⟹ the graceful path hasn't run yet.
        stderr.writeln('[site_runner ${config.site}] worker role=${a.roleId} '
            'crashed (exit=$code) — aborting run $testId');
        _sendOutbound(WsRoleLeft(
          testId: testId,
          roleId: a.roleId,
          reason: 'child_crashed exit=$code',
        ));
        _sendOutbound(WsAbort(
          testId: testId,
          reason: 'role ${a.roleId} child crashed (exit=$code)',
        ));
      }
    });

    await peer.beginTether();
    return peer;
  }

  /// Spawn a [LocalRolePeer] (in-process). Subscribes to [peer.eventStream]
  /// SYNCHRONOUSLY before calling [peer.beginTether] so no events are
  /// dropped. The direct `node.virtualPhone.syncEngine.*` subscriptions that
  /// previously lived in `_wireSyncEvents` are now owned exclusively by
  /// [LocalRolePeer]'s constructor, eliminating duplicate subscriptions.
  Future<RolePeer> _spawnLocalPeer(
    RoleAssignment a,
    String deviceId,
    ScenarioEventEmitter emitter,
  ) async {
    // Same pin priority as _spawnWorkerPeer: prefer the actually-tethered
    // ESP, fall back to the preflight inventory. In local mode the
    // concurrent-scan concern is the in-process FlutterReactiveBle race;
    // in subprocess mode it's cross-process radio contention. Pinning
    // resolves both.
    final pinned = _lastTetheredEspId ?? _firstKnownEspId();
    if (pinned != null) {
      stderr.writeln(
          '[site_runner ${config.site}] _spawnLocalPeer role=${a.roleId}: '
          'pinning to known ESP $pinned');
    }
    final node = SimPhoneNode(
      deviceId: deviceId,
      deviceName: 'Sim ${config.site}-${a.roleId}',
      bleManagerFactory: bleManagerFactory!,
      tetherSessionFactory:
          tetherSessionFactory ?? ((mgr) => TetherSession(bleManager: mgr)),
      pinnedEspDeviceId: pinned,
    );
    await node.start();
    _nodes.add(node);

    final peer = LocalRolePeer(
      deviceId: deviceId,
      roleId: a.roleId,
      node: node,
      site: config.site,
    );

    // Subscribe to tether events and event stream SYNCHRONOUSLY before
    // beginTether so no events are dropped from the broadcast streams.
    _wireSyncEvents(peer, emitter, isWorker: false);

    // Discovery bridge: surfaces peer_discovered events to the director
    // independent of the tether state machine.
    final bridge = PeerDiscoveryBridge(
      observerDeviceId: node.deviceId,
      source: node.transport.events,
      sink: (e) {
        if (_outboundForTest != null) {
          _outboundForTest!(WsEventBatch(events: [e]));
        } else {
          unawaited(_ws?.emitEvents([e]) ?? Future<void>.value());
        }
      },
      nowMs: () => DateTime.now().millisecondsSinceEpoch,
    )..start();
    _discoveryBridges.add(bridge);

    await peer.beginTether();
    return peer;
  }

  /// Bridge a [RolePeer]'s tether transitions and [RolePeer.eventStream]
  /// into the per-run [ScenarioEventEmitter]. Must be called SYNCHRONOUSLY
  /// before [peer.beginTether] so no events are lost from the broadcast
  /// stream.
  ///
  /// For [LocalRolePeer] the `eventStream` is [LocalRolePeer._eventCtrl]
  /// — the canonical single source, so runner.dart no longer taps
  /// `node.virtualPhone.syncEngine.*` directly, avoiding double subscription.
  ///
  /// For [WorkerRolePeer] the `eventStream` is [WorkerRolePeer._eventCtrl]
  /// which fans [WorkerHandle.eventBatches] into individual reduced maps.
  ///
  /// In worker mode, [PeerDiscoveryBridge] construction is skipped with a
  /// stderr log — the child process's BLE transport is not
  /// directly accessible from the supervisor.
  void _wireSyncEvents(
    RolePeer peer,
    ScenarioEventEmitter emitter, {
    required bool isWorker,
  }) {
    // Tether-status events: update ESP pin + emit to director.
    _eventSubs.add(peer.tetherEvents.listen((ev) {
      if (ev.status == 'tethered' && ev.peerId != null) {
        _lastTetheredEspId ??= ev.peerId;
        emitter.recordTetherStatus(
          deviceId: peer.deviceId,
          roleId: peer.roleId,
          isTethered: true,
          peerId: ev.peerId,
          rssi: ev.rssi,
        );
      } else if (ev.status == 'disconnected' || ev.status == 'reconnecting') {
        emitter.recordTetherStatus(
          deviceId: peer.deviceId,
          roleId: peer.roleId,
          isTethered: false,
          peerId: null,
          rssi: null,
        );
      }
    }));

    // Sync events (local_write, data_update_applied) via the peer's own
    // event stream — single subscription, no duplicate emissions.
    _eventSubs.add(peer.eventStream.listen(emitter.recordRaw));

    if (isWorker) {
      stderr.writeln(
          '[site_runner ${config.site}] peer_discovered telemetry disabled '
          'in worker mode — role=${peer.roleId}');
    }
  }

  /// Default production outbound: forward to the live WsClient.
  void Function(WsMessage) _wsOutbound() => (msg) => _sendOutbound(msg);

  /// Graceful end: tear down the lifecycle + dispatcher + per-node
  /// sync-event subscriptions. _eventSubs were previously only
  /// cancelled in stop(); end/abort must also clear them or stale
  /// callbacks fire post-run.
  Future<void> _onEnd(WsEnd msg) async {
    stderr.writeln('[site_runner ${config.site}] _onEnd testId=${msg.testId} '
        '(aborted=${msg.aborted}${msg.abortReason != null ? ", reason=${msg.abortReason}" : ""}): '
        'tearing down lifecycle + dispatcher');
    await _lifecycle?.endAll();
    await _dispatcher?.stop();
    for (final s in _eventSubs) {
      await s.cancel();
    }
    _eventSubs.clear();
    _lifecycle = null;
    _dispatcher = null;
    _lastTetheredEspId = null;
    // Kill this run's per-worker proxies BEFORE resuming scans, so the ESP
    // connection is released (a connected ESP stops advertising) and the
    // next preflight scan can actually see it.
    await _shutdownWorkerProxies();
    // Run done — resume capacity-advertisement scans so the next
    // launch sees an up-to-date inventory.
    _startPeriodicEspScan();
  }

  /// Operator abort: tear down the lifecycle + dispatcher + sync-event
  /// subscriptions. The lifecycle's `abortAll` cancels
  /// pending Timers and stops any already-spawned nodes; the upstream
  /// WsEnd echo is sent by the caller (`_onIncoming` for WsAbort).
  Future<void> _onAbort(WsAbort msg) async {
    stderr.writeln('[site_runner ${config.site}] _onAbort testId=${msg.testId} '
        'reason=${msg.reason}: tearing down + echoing WsEnd(aborted=true)');
    await _lifecycle?.abortAll();
    await _dispatcher?.stop();
    for (final s in _eventSubs) {
      await s.cancel();
    }
    _eventSubs.clear();
    _lifecycle = null;
    _dispatcher = null;
    _lastTetheredEspId = null;
    // Kill this run's per-worker proxies before resuming scans (release the
    // ESP so it advertises again for the next preflight).
    await _shutdownWorkerProxies();
    // Run done (aborted) — resume capacity-advertisement scans.
    _startPeriodicEspScan();
  }

  /// Start the runner: register with director, subscribe to the
  /// inbound stream. No SimPhoneNodes are spawned
  /// here — they're created lazily by the RoleLifecycle on WsBegin so
  /// joinAt semantics can hold.
  ///
  /// [esp32DeviceId] is retained for the legacy unit-test path (no
  /// `bleManagerFactory`) — when supplied, sim endpoints in that path
  /// skip discovery and connect directly to that id.
  Future<void> start({String? esp32DeviceId}) async {
    // NOTE: the ble-proxy is no longer spawned here. Each worker gets its
    // OWN proxy at spawn time (see [_workerProxies] / [_spawnWorkerProxy])
    // so two sim phones never share one BLE connection handle.

    // Run an initial ESP scan now AND kick a periodic scan loop. Both
    // feed the SAME DeviceInventory the F6 UI panel reads from. The
    // provider passed to WsClient reads from inventory — single
    // source of truth across UI, capacity advertisement, preflight.
    //
    // Best-effort: any failure (adapter off, permission denied, scan
    // never returns) is logged. WsRegister advertises whatever
    // inventory currently believes is present.
    await _runEspScanIntoInventory(reason: 'initial');
    _startPeriodicEspScan();

    final ws = WsClient(
      url: config.homePc.url,
      site: config.site,
      simSlots: config.simSlots,
      attachedPhones: config.attachedPhones.map((p) => p.deviceId).toList(),
      token: config.homePc.token,
      // No static fallback — the provider always wins.
      availableEsps: const [],
      // Single source of truth: read whatever inventory believes is
      // present right now. No new scan triggered at register time;
      // the periodic loop keeps inventory fresh.
      availableEspsProvider: () async => _espsFromInventory(),
    );
    _ws = ws;
    await ws.connectAndRegister();
    _wsInboundSub = ws.inbound.listen((m) {
      // Cheap inbound log so operator can see what's arriving from
      // the director. The full handling happens in _onIncoming.
      stderr
          .writeln('[site_runner ${config.site}] WS inbound: ${m.runtimeType}');
      _onIncoming(m);
    });

    // Push a fresh WsRegister whenever the inventory's ESP set
    // changes (typically: cold-start scan returned 0, periodic scan
    // 15s later found the ESP). Without this the director keeps the
    // empty-availableEsps registration until the WS drops + reconnects.
    _inventorySub = _inventory.snapshots.listen((_) {
      final esps = _espsFromInventory();
      if (_listEquals(esps, _lastAdvertisedEsps)) return;
      _lastAdvertisedEsps = List<String>.from(esps);
      final localSendTime = DateTime.now().millisecondsSinceEpoch;
      stderr.writeln('[site_runner ${config.site}] capacity update: '
          'availableEsps=$esps (sending WsRegister update)');
      unawaited(ws.sendMessage(WsRegister(
        site: config.site,
        simSlots: config.simSlots,
        attachedPhones: config.attachedPhones.map((p) => p.deviceId).toList(),
        token: config.homePc.token,
        localTimeMs: localSendTime,
        availableEsps: esps,
      )));
    });

    _runStateBroadcaster = RunStateBroadcaster(
      inbound: ws.inbound,
      clockOffsetMsProvider: () => ws.clockOffsetMs,
    );

    if (bleManagerFactory != null) {
      // Production stack: nothing to do at start-time. Every
      // SimPhoneNode is spawned lazily by the RoleLifecycle on WsBegin.
      return;
    }
    await _startLegacyTransportStack(ws, esp32DeviceId);
  }

  /// Visible-for-testing entrypoint: bypass the real WsClient and wire
  /// the runner directly against an in-memory inbound stream + outbound
  /// sink. Used by `runner_lifecycle_test.dart` to drive WsPrepare →
  /// WsBegin → WsEnd transitions deterministically.
  ///
  /// Optional lifecycle overrides bypass the real SimPhoneNode / BLE
  /// stack:
  ///   * [spawnPeerOverride] replaces `_spawnPeerForRole` — return a
  ///     stub peer instead of running the real factories.
  ///   * [nowMsOverride] / [clockOffsetMsOverride] are forwarded to the
  ///     `RoleLifecycle` so fake_async tests stay in sync.
  Future<void> startForTest({
    required Stream<WsMessage> inbound,
    required void Function(WsMessage) outbound,
    SpawnPeerFn? spawnPeerOverride,
    int Function()? nowMsOverride,
    int Function()? clockOffsetMsOverride,
  }) async {
    _outboundForTest = outbound;
    _spawnPeerOverride = spawnPeerOverride;
    _nowMsOverride = nowMsOverride;
    _clockOffsetMsOverride = clockOffsetMsOverride;
    _wsInboundSub = inbound.listen(_onIncoming);
  }

  Future<void> _startLegacyTransportStack(
      WsClient ws, String? esp32DeviceId) async {
    for (var i = 0; i < config.simSlots; i++) {
      final adapter = adapterFactory();
      final transport = RealBleTransport(adapter: adapter);
      final deviceId = 'sim-${config.site}-${i + 1}';
      final emitter = EventEmitter(
        site: config.site,
        deviceId: deviceId,
        deviceKind: DeviceKind.sim,
        sink: (e) => ws.emitEvents([e]),
      );

      // VirtualPhone reuses the existing harness mesh-sim phone code.
      // Its constructor takes a SyncTransport; we hand it our
      // RealBleTransport so the simulated phone speaks real BLE.
      final phone = VirtualPhone(
        deviceId: deviceId,
        deviceName: 'Sim ${config.site}-${i + 1}',
        transport: transport,
      );
      await phone.setup();
      _phones.add(phone);
      _transports.add(transport);

      // Start scanning for BLE advertisements. If esp32DeviceId is
      // null we also wire an auto-tether: the first deviceDiscovered
      // event with the FYP service UUID triggers connectToPeer().
      // Subsequent discoveries are ignored — one tether per sim phone,
      // same single-peer model the real app's TetherSession uses.
      transport.startScan();
      StreamSubscription<dynamic>? autoTetherSub;
      if (esp32DeviceId == null) {
        autoTetherSub = transport.events.listen((ev) {
          if (ev.type == BleEventType.deviceDiscovered && ev.deviceId != null) {
            // First discovery — fire the connect and tear down this
            // listener so we don't auto-tether a second time.
            final peer = ev.deviceId!;
            autoTetherSub?.cancel();
            autoTetherSub = null;
            unawaited(transport.connectToPeer(peer));
          }
        });
        _eventSubs.add(autoTetherSub!);
      }

      // Bridge transport events to the WsClient as harness Events.
      _eventSubs.add(transport.events.listen((ev) {
        switch (ev.type) {
          case BleEventType.deviceConnected:
            emitter.emit(
              eventType: EventType.peerConnect,
              lamport: 0,
              payload: {'peer': ev.deviceId},
            );
          case BleEventType.deviceDisconnected:
            emitter.emit(
              eventType: EventType.peerDisconnect,
              lamport: 0,
              payload: {'peer': ev.deviceId},
            );
          default:
            // Other events are routed via VirtualPhone's own listener
            // (data_update → SyncEngine, etc.).
            break;
        }
      }));

      final discoveryBridge = PeerDiscoveryBridge(
        observerDeviceId: deviceId,
        source: transport.events,
        sink: (e) => ws.emitEvents([e]),
        nowMs: () => DateTime.now().millisecondsSinceEpoch,
      )..start();
      _discoveryBridges.add(discoveryBridge);

      if (esp32DeviceId != null) {
        await transport.connectToPeer(esp32DeviceId);
      }
    }
  }

  /// Build (or reuse) the PreflightChecker for this site. Lazy so a
  /// laptop that never receives WsPrepare doesn't pay for the extra
  /// BLE adapter; idempotent so multiple WsPrepares in one session
  /// reuse the same checker + adapter (BLE scanning works against a
  /// fresh adapter every call inside the scanner).
  PreflightChecker _ensurePreflightChecker() {
    if (_preflightChecker != null) return _preflightChecker!;
    if (_preflightCheckerOverride != null) {
      _preflightChecker = _preflightCheckerOverride;
      return _preflightChecker!;
    }
    _preflightAdapter ??= adapterFactory();
    _preflightChecker = PreflightChecker(
      site: config.site,
      attachedPhoneIds: config.attachedPhones.map((p) => p.deviceId).toSet(),
      simSlots: config.simSlots,
      bleScanner: RawBleAdapterScanner(_preflightAdapter!),
      // Default production pinger: presence-only check. Will return
      // true for any deviceId already in attachedPhones (which the
      // PreflightChecker only invokes after passing its own presence
      // check, so this is effectively a no-op). A future follow-up
      // commit extends SiteConfig.AttachedPhone with `baseUrl` and
      // swaps this for HttpPhonePinger — covered by L8.6.1's
      // amendment to the preflight algorithm.
      phonePinger: _defaultPhonePinger,
      serviceUuid: BleConstants.serviceUuid.toString(),
    );
    return _preflightChecker!;
  }

  Future<bool> _defaultPhonePinger(String deviceId) async => true;

  /// Spawn ONE Swift ble-proxy for a single worker and record it for
  /// teardown. Each call yields an independent CBCentralManager → an
  /// independent BLE connection to the ESP → a distinct connHandle, which
  /// is what keeps two sim phones from collapsing onto one handle (see
  /// [_workerProxies]). Hard-fails on spawn failure: a missing/old proxy
  /// binary is the real cause of every subsequent worker timeout, so we
  /// surface it here rather than mask it.
  Future<BleProxyHandle> _spawnWorkerProxy() async {
    final proxy = await const BleProxySpawner().spawn();
    _workerProxies.add(proxy);
    stderr.writeln('[site_runner ${config.site}] ble-proxy started '
        'on 127.0.0.1:${proxy.port} (${_workerProxies.length} live)');
    return proxy;
  }

  /// Shut down + clear every per-worker ble-proxy. Called at each run
  /// termination (_onEnd / _onAbort / the _onBegin defensive teardown) and
  /// from [stop()]. Per-worker proxies are PER-RUN: if a finished run
  /// leaves one alive it keeps its CoreBluetooth connection to the ESP, and
  /// a connected ESP stops advertising — so the NEXT run's preflight scan
  /// finds zero ESPs. Tearing them down here releases the radio for the
  /// next run.
  Future<void> _shutdownWorkerProxies() async {
    if (_workerProxies.isEmpty) return;
    final n = _workerProxies.length;
    await Future.wait(_workerProxies.map((p) => p.shutdown()));
    _workerProxies.clear();
    stderr
        .writeln('[site_runner ${config.site}] shut down $n worker proxy(ies)');
  }

  /// Best-effort short BLE scan at `start()` to seed
  /// `WsRegister.availableEsps`. Bounded to 5s so a misbehaving
  /// adapter never blocks register. Returns an empty list on any
  /// failure — `availableEsps` defaulting to empty is the safe
  /// "scan didn't run" sentinel the director already handles.
  static bool _listEquals(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }

  /// Read the current ESPs the inventory believes are present. This
  /// is the synchronous side of the new single-source-of-truth model
  /// — the F6 UI and the WsRegister payload both derive ESP
  /// availability from this snapshot.
  List<String> _espsFromInventory() {
    return _inventory.current.devices
        .where((d) =>
            d.kind == 'esp32' &&
            d.state == DeviceState.present &&
            d.deviceId != null)
        .map((d) => d.deviceId!)
        .toList(growable: false);
  }

  /// First ESP the inventory knows about, or null if none. Used by the
  /// spawn paths to seed child `pinnedEspDeviceId` so the worker skips
  /// its own scan and connects directly to the supervisor's
  /// preflight-known ESP. Returning the FIRST is fine for V1 (a site
  /// typically has one ESP in range); multi-ESP topology assignment is
  /// future work.
  String? _firstKnownEspId() {
    final esps = _espsFromInventory();
    return esps.isEmpty ? null : esps.first;
  }

  /// One ESP scan that ALSO feeds DeviceInventory — used by both the
  /// initial startup scan and the periodic background refresh. Empty
  /// list on failure (logged). Tests can short-circuit the scan by
  /// passing `initialEspScanDurationForTest: Duration.zero`.
  ///
  /// Refuses to start if a run is in flight (`_lifecycle != null`):
  /// during a run, BLEManager's tether scan owns the radio.
  Future<void> _runEspScanIntoInventory({
    required String reason,
    Duration? overrideDuration,
  }) async {
    final duration = overrideDuration ??
        initialEspScanDurationForTest ??
        const Duration(seconds: 5);
    if (duration == Duration.zero) return;
    if (_lifecycle != null) {
      stderr.writeln('[site_runner ${config.site}] ESP scan skipped ($reason): '
          'run in flight, BLEManager owns the radio');
      return;
    }
    if (_activeEspScanSub != null) {
      // Previous scan still running; don't stack a second one.
      stderr.writeln('[site_runner ${config.site}] ESP scan skipped ($reason): '
          'previous scan still running');
      return;
    }
    try {
      _preflightAdapter ??= adapterFactory();
      stderr.writeln('[site_runner ${config.site}] ESP scan starting ($reason, '
          'duration=${duration.inSeconds}s, '
          'serviceUuid=${BleConstants.serviceUuid})');
      final byId = <String, BleScanResult>{};
      final stream = _preflightAdapter!
          .startScan(serviceUuid: BleConstants.serviceUuid.toString());
      _activeEspScanSub = stream.listen((r) => byId[r.deviceId] = r);
      try {
        await Future<void>.delayed(duration);
      } finally {
        await _activeEspScanSub?.cancel();
        _activeEspScanSub = null;
      }
      _inventory.observeScan(byId.values.toList(growable: false));
      stderr
          .writeln('[site_runner ${config.site}] ESP scan complete ($reason): '
              'found ${byId.length} ESP(s): ${byId.keys.toList()}');
    } catch (e, st) {
      stderr.writeln(
          '[site_runner ${config.site}] ESP scan FAILED ($reason): $e\n$st');
      await _activeEspScanSub?.cancel();
      _activeEspScanSub = null;
    }
  }

  /// Periodic 15s ESP scan that keeps DeviceInventory fresh, so
  /// availableEspsProvider sees the current radio state on every
  /// WsRegister rather than a frozen startup snapshot. Stops on
  /// [stop()], and paused for the lifetime of any in-flight run
  /// (BLEManager's tether scan running on a separate
  /// FlutterReactiveBle instance would race the preflight scan and
  /// crash the plugin — reactive_ble_mobile/PluginController.swift
  /// asserts on concurrent scans).
  void _startPeriodicEspScan() {
    _periodicEspScanTimer?.cancel();
    _periodicEspScanTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => unawaited(_runEspScanIntoInventory(reason: 'periodic')),
    );
  }

  void _stopPeriodicEspScan() {
    _periodicEspScanTimer?.cancel();
    _periodicEspScanTimer = null;
    // Cancel any in-flight scan subscription so the BLE plugin
    // releases the radio for BLEManager's tether scan. Without this,
    // a scan started ~1s before WsBegin would keep owning the radio
    // for the rest of its 5s window and the plugin would assert.
    _activeEspScanSub?.cancel();
    _activeEspScanSub = null;
  }

  /// Fire a one-shot BLE scan against the preflight adapter and feed
  /// the results into [inventory]. Wired to the F6 DevicesPanel's
  /// "Rescan" button. Throttled — concurrent presses while a scan is
  /// in flight are no-ops.
  ///
  /// Uses a shorter window (3 s) than preflight's default 5 s — the
  /// operator is waiting for a UI response, not preparing for a
  /// scenario launch.
  Future<void> rescanDevices({
    Duration scanDuration = const Duration(seconds: 3),
  }) async {
    if (_rescanInFlight) return;
    _rescanInFlight = true;
    try {
      // Route through the SINGLE scan path so the `_activeEspScanSub`
      // guard serialises us against the periodic scan, and the
      // `_lifecycle != null` guard skips us during a run. Rescan used to
      // start its OWN scanForDevices on the shared FlutterReactiveBle
      // instance — concurrent with the periodic scan (or a run's
      // BLEManager tether scan) that tripped
      // reactive_ble_mobile/PluginController.swift:167 and crashed the
      // app. If a scan is already in flight this is now a safe no-op
      // (_runEspScanIntoInventory logs the skip and returns).
      await _runEspScanIntoInventory(
          reason: 'manual', overrideDuration: scanDuration);
    } finally {
      _rescanInFlight = false;
    }
  }

  Future<void> stop() async {
    _periodicEspScanTimer?.cancel();
    _periodicEspScanTimer = null;
    await _inventorySub?.cancel();
    _inventorySub = null;
    await _wsInboundSub?.cancel();
    _wsInboundSub = null;
    // Tear down any in-flight per-run state. abortAll is idempotent;
    // if a graceful WsEnd already cleared them this is a no-op.
    await _lifecycle?.abortAll();
    await _dispatcher?.stop();
    _lifecycle = null;
    _dispatcher = null;
    _currentAssignments = null;
    for (final sub in _eventSubs) {
      await sub.cancel();
    }
    _eventSubs.clear();
    for (final bridge in _discoveryBridges) {
      await bridge.stop();
    }
    _discoveryBridges.clear();

    // Production-stack nodes: tear down each SimPhoneNode (cascades to
    // TetherSession.dispose, VirtualPhone.teardown, BleTransport.dispose,
    // BLEManager.dispose). The lifecycle's own teardown already calls
    // node.stop(); this is the belt-and-braces path for nodes the
    // lifecycle didn't own (legacy code paths, future direct injection).
    for (final node in _nodes) {
      await node.stop();
    }
    _nodes.clear();

    // Legacy transport teardown — these lists are empty if the production
    // path was used, populated if the legacy MockBleAdapter path was used.
    for (final phone in _phones) {
      await phone.teardown();
    }
    for (final t in _transports) {
      await t.dispose();
    }
    await _preflightAdapter?.dispose();
    _preflightAdapter = null;
    await _runStateBroadcaster?.dispose();
    _runStateBroadcaster = null;
    await _inventory.dispose();
    await _ws?.dispose();
    await _shutdownWorkerProxies();
  }
}
