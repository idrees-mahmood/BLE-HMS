import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:hms_offline/core/router/app_dependencies.dart';
import 'package:hms_offline/core/router/app_router.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/settings/cubit/onboarding_cubit.dart';
import 'package:hms_offline/features/settings/cubit/theme_cubit.dart';
import 'package:hms_offline/features/settings/repository/staff_profile_repository.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';
import 'package:hms_offline/features/sync/bloc/sync_bloc.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_reconciler.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/repository/message_queue_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/sync_coordinator.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/tether/auto_sync_scheduler.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/sync/transport/ble_transport.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';
import 'package:hms_offline/features/testing/peer_discovery_forwarder.dart';
import 'package:hms_offline/features/testing/test_control_server.dart';
import 'package:hms_offline/features/testing/test_mode_service.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

late AppDatabase _db;

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  _db = AppDatabase();

  final syncRepo = SyncRepositoryImpl(_db.syncLogsDao, _db.deviceMetadataDao);
  await syncRepo.initDevice(deviceName: 'HMS Device');

  final meta = await _db.deviceMetadataDao.getDevice();
  final deviceId = meta!.deviceId;

  final clock = LamportClockService(
    _db.deviceMetadataDao,
    deviceId,
    // Self-heal the clock on boot: never seed below a Lamport already durable
    // on a row, even if a crash lost the clock persist.
    highestRowLamport: () async {
      final maxes = await Future.wait([
        _db.patientsDao.maxLamport(),
        _db.vitalSignsDao.maxLamport(),
        _db.medicalRecordsDao.maxLamport(),
      ]);
      return maxes.reduce((a, b) => a > b ? a : b);
    },
  );
  await clock.init();

  final messageHandler = const MessageHandler();
  final bleManager = BLEManager(messageHandler);
  final patientRepo = PatientRepositoryImpl(_db.patientsDao);
  final vitalRepo = VitalSignRepositoryImpl(_db.vitalSignsDao);
  final recordRepo = MedicalRecordRepositoryImpl(_db.medicalRecordsDao);
  final queueRepo = MessageQueueRepositoryImpl(_db.messageQueueDao);

  final staffRepo = StaffProfileRepositoryImpl(_db.staffProfilesDao);
  final onboardingCubit = OnboardingCubit(staffRepo);
  await onboardingCubit.check();

  var staffName = 'Unknown Staff';
  var staffRole = 'Other';
  final onboardingState = onboardingCubit.state;
  if (onboardingState is OnboardingComplete) {
    staffName = onboardingState.profile.name;
    staffRole = onboardingState.profile.role;
  }

  final bleTransport = BleTransport(bleManager);
  final conflictNotifier = ConflictNotifier();
  final conflictQueueService = ConflictQueueService(
    branchesDao: _db.conflictBranchesDao,
    patientsDao: _db.patientsDao,
    medicalRecordsDao: _db.medicalRecordsDao,
  );
  final syncEngine = SyncEngine(
    transport: bleTransport,
    clock: clock,
    patientRepo: patientRepo,
    vitalRepo: vitalRepo,
    recordRepo: recordRepo,
    syncRepo: syncRepo,
    queueRepo: queueRepo,
    conflictQueue: conflictQueueService,
    patientsDao: _db.patientsDao,
    medicalRecordsDao: _db.medicalRecordsDao,
    vitalSignsDao: _db.vitalSignsDao,
    staffNameProvider: () async => staffName,
    conflictNotifier: conflictNotifier,
    // digest-announcement roots: wire the Merkle-tree builder so `digest_announce`
    // payloads carry per-table Merkle roots instead of flat SHA-256
    // table digests. Tests that don't exercise the Merkle path keep
    // working because the constructor parameter is optional.
    merkleBuilder: MerkleTreeBuilder(_db),
  );

  // conflict-resolution service: imperative half of the conflict-resilience layer.
  // Provided to the widget tree (the router wires the resolution modal to
  // it) via [HmsApp.conflictResolutionService].
  final conflictResolutionService = ConflictResolutionService(
    db: _db,
    patientsDao: _db.patientsDao,
    medicalRecordsDao: _db.medicalRecordsDao,
    branchesDao: _db.conflictBranchesDao,
    conflictQueue: conflictQueueService,
    clock: clock,
    localDeviceId: deviceId,
  );

  // Safety-net reconciler for the denormalised `conflict_pending`
  // cache. The scheduler fires it every Nth periodic
  // tick. Constructed here so AutoSyncScheduler stays decoupled from
  // the individual DAOs.
  final conflictReconciler = ConflictReconciler(
    db: _db,
    patientsDao: _db.patientsDao,
    medicalRecordsDao: _db.medicalRecordsDao,
    branchesDao: _db.conflictBranchesDao,
  );

  final autoSyncScheduler = AutoSyncScheduler(
    db: _db,
    syncEngine: syncEngine,
    reconciler: conflictReconciler,
  )..start();

  // Test-harness Phase 3: in debug builds only, stand up the in-process
  // TestModeService + localhost HTTP control server (laptop reaches it
  // via `adb forward tcp:8765`) and wire a DebugEventEmitter into the
  // SyncEngine so emitted events carry the active test_id/step. Phase 5
  // will replace the `print` sink with a real WebSocket sink.
  if (kDebugMode) {
    final testModeService = TestModeService();
    try {
      await TestControlServer.start(
        port: 8765,
        service: testModeService,
        deviceId: deviceId,
      );
      debugPrint(
          '[TEST_HARNESS] TestControlServer listening on 127.0.0.1:8765');
      final emitter = DebugEventEmitter(
        service: testModeService,
        // ignore: avoid_print
        sink: (event) => print('[TEST_EVENT] $event'),
      );
      syncEngine.setDebugEmitter(emitter);
      // Bridge production BLE scan events into the harness event
      // stream. No-op outside of an active test run because
      // DebugEventEmitter gates on TestModeService.isActive.
      //
      // Intentionally not captured: lifetime is the process. The
      // forwarder owns one StreamSubscription on bleManager.events
      // which lives as long as main() does. If main ever grows a
      // graceful-shutdown path, capture this and await stop() there.
      PeerDiscoveryForwarder(
        source: bleManager.events,
        emitter: emitter,
        nowMs: () => DateTime.now().millisecondsSinceEpoch,
      ).start();
    } catch (e, st) {
      debugPrint('[TEST_HARNESS] failed to start TestControlServer: $e\n$st');
    }
  }

  // Long-lived sync coordinator: subscribes to BLE events at app start
  // (independent of any UI) and routes inbound data_updates + acks into
  // the SyncEngine + SyncRepository. Without this, the message-handling
  // wiring lived inside SyncBloc — which is created lazily by
  // BlocProvider, so any session that never opened a SyncBloc-bearing
  // screen would silently drop every inbound message.
  final syncCoordinator = SyncCoordinator(
    bleManager: bleManager,
    syncEngine: syncEngine,
  )..start();

  // Wire the always-on tether session. Production wires real BlePreflight
  // and the FlutterReactiveBle adapter status stream so the state machine
  // reacts to OS-level toggles. Tests bypass these via constructor args.
  final tetherSession = TetherSession(
    bleManager: bleManager,
    preflight: BlePreflight(),
    adapterStatusStream: FlutterReactiveBle().statusStream,
  );

  // Status-driven scheduler hookup: when we land in Tethered, fire one
  // immediate sync (catches any rows accumulated while disconnected),
  // hand the active peer id to AutoSyncScheduler so its event-driven
  // and periodic flushes target the right node, and then immediately
  // announce a digest so any divergence the incremental path missed
  // is detected within one round-trip. Order matters: performSync
  // first, announceDigest second — so the digest reflects state
  // *after* the just-sent delta, and a peer comparing against it
  // doesn't spuriously request a full sync of rows that are already
  // on the wire. See docs/sync-design-evolution.md §3.4.
  tetherSession.statusStream.listen((s) async {
    if (s is Tethered) {
      autoSyncScheduler.setActivePeer(s.deviceId);
      try {
        await syncEngine.performSync(s.deviceId);
        await syncEngine.announceDigest(s.deviceId);
      } catch (e, st) {
        debugPrint('[MAIN] Tethered handler failed: $e\n$st');
      }
    } else {
      autoSyncScheduler.setActivePeer(null);
    }
  });

  final appDependencies = AppDependencies(
    patientRepo: patientRepo,
    vitalRepo: vitalRepo,
    recordRepo: recordRepo,
    syncRepo: syncRepo,
    staffRepo: staffRepo,
    clock: clock,
    deviceId: deviceId,
    staffName: staffName,
    staffRole: staffRole,
  );

  final themeCubit = ThemeCubit();
  await themeCubit.load();

  runApp(
    HmsApp(
      dependencies: appDependencies,
      bleManager: bleManager,
      syncEngine: syncEngine,
      syncCoordinator: syncCoordinator,
      autoSyncScheduler: autoSyncScheduler,
      tetherSession: tetherSession,
      conflictNotifier: conflictNotifier,
      conflictQueueService: conflictQueueService,
      conflictResolutionService: conflictResolutionService,
      database: _db,
      onboardingCubit: onboardingCubit,
      themeCubit: themeCubit,
    ),
  );
}

class HmsApp extends StatefulWidget {
  final AppDependencies dependencies;
  final BLEManager bleManager;
  final SyncEngine syncEngine;
  // Held only to keep its BLE event subscription alive for the app
  // lifetime; the coordinator otherwise has no public API to call.
  final SyncCoordinator syncCoordinator;
  final AutoSyncScheduler autoSyncScheduler;
  final TetherSession tetherSession;
  final ConflictNotifier conflictNotifier;
  final ConflictQueueService conflictQueueService;
  final ConflictResolutionService conflictResolutionService;
  final AppDatabase database;
  final OnboardingCubit onboardingCubit;
  final ThemeCubit themeCubit;

  const HmsApp({
    super.key,
    required this.dependencies,
    required this.bleManager,
    required this.syncEngine,
    required this.syncCoordinator,
    required this.autoSyncScheduler,
    required this.tetherSession,
    required this.conflictNotifier,
    required this.conflictQueueService,
    required this.conflictResolutionService,
    required this.database,
    required this.onboardingCubit,
    required this.themeCubit,
  });

  @override
  State<HmsApp> createState() => _HmsAppState();
}

class _HmsAppState extends State<HmsApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Kick off the initial scan once the framework is ready.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.tetherSession.onAppForeground();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.tetherSession.onAppForeground();
    } else if (state == AppLifecycleState.paused) {
      widget.tetherSession.onAppBackground();
    }
  }

  @override
  Widget build(BuildContext context) {
    final router = buildRouter(widget.onboardingCubit);

    return MultiRepositoryProvider(
      providers: [
        RepositoryProvider.value(value: widget.dependencies),
        RepositoryProvider.value(value: widget.tetherSession),
        RepositoryProvider.value(value: widget.conflictNotifier),
        RepositoryProvider.value(value: widget.conflictQueueService),
        RepositoryProvider.value(value: widget.conflictResolutionService),
        RepositoryProvider.value(value: widget.database),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider.value(value: widget.themeCubit),
          BlocProvider.value(value: widget.onboardingCubit),
          BlocProvider(
            create: (_) => SyncBloc(
              bleManager: widget.bleManager,
              syncEngine: widget.syncEngine,
            ),
          ),
        ],
        child: BlocBuilder<ThemeCubit, AppThemeMode>(
          bloc: widget.themeCubit,
          builder: (_, themeMode) => MaterialApp.router(
            title: 'HMS - Offline',
            theme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF1565C0),
              ),
              useMaterial3: true,
            ),
            darkTheme: ThemeData(
              colorScheme: ColorScheme.fromSeed(
                seedColor: const Color(0xFF89B4FA),
                brightness: Brightness.dark,
              ),
              useMaterial3: true,
            ),
            themeMode: widget.themeCubit.flutterThemeMode,
            routerConfig: router,
          ),
        ),
      ),
    );
  }
}

class StubApp extends StatelessWidget {
  const StubApp({super.key});

  @override
  Widget build(BuildContext context) {
    return const MaterialApp(
      home: Scaffold(
        body: Center(child: Text('HMS - Foundation layer complete')),
      ),
    );
  }
}
