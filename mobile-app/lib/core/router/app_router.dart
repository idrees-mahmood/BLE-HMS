import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/core/router/app_dependencies.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/home/bloc/home_cubit.dart';
import 'package:hms_offline/features/home/screens/home_screen.dart';
import 'package:hms_offline/features/patients/bloc/patient_bloc.dart';
import 'package:hms_offline/features/patients/bloc/patient_event.dart';
import 'package:hms_offline/features/patients/screens/add_edit_patient_screen.dart';
import 'package:hms_offline/features/patients/screens/patient_detail_screen.dart';
import 'package:hms_offline/features/patients/screens/patient_list_screen.dart';
import 'package:hms_offline/features/records/bloc/record_bloc.dart';
import 'package:hms_offline/features/records/bloc/record_event.dart';
import 'package:hms_offline/features/records/screens/add_medical_record_screen.dart';
import 'package:hms_offline/features/records/screens/record_detail_screen.dart';
import 'package:hms_offline/features/settings/cubit/onboarding_cubit.dart';
import 'package:hms_offline/features/settings/cubit/theme_cubit.dart';
import 'package:hms_offline/features/settings/screens/onboarding_screen.dart';
import 'package:hms_offline/features/settings/screens/settings_screen.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/screens/conflict_resolution_screen.dart';
import 'package:hms_offline/features/sync/screens/conflicts_inbox_screen.dart';
import 'package:hms_offline/features/sync/screens/sync_status_screen.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/sync/widgets/conflict_count_icon.dart';
import 'package:hms_offline/features/sync/widgets/conflict_diff_sheet.dart';
import 'package:hms_offline/features/sync/widgets/conflict_toast_host.dart';
import 'package:hms_offline/features/sync/widgets/ble_preflight_dialog.dart';
import 'package:hms_offline/features/sync/widgets/tether_banner.dart';
import 'package:hms_offline/features/sync/widgets/tether_pill.dart';
import 'package:hms_offline/features/vitals/bloc/vital_bloc.dart';
import 'package:hms_offline/features/vitals/bloc/vital_event.dart';
import 'package:hms_offline/features/vitals/screens/add_vital_signs_screen.dart';

class AppShell extends StatefulWidget {
  final Widget child;

  const AppShell({super.key, required this.child});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  /// Cached `device_metadata.show_conflict_toasts` preference. Loaded
  /// once on shell mount and re-read on `didChangeDependencies` so a
  /// settings flip is observed without rebuilding the whole router.
  /// Defaults to `true` while loading — matches the column default.
  bool _showInboundToasts = true;

  @override
  void initState() {
    super.initState();
    _refreshToastPref();
  }

  Future<void> _refreshToastPref() async {
    final db = context.read<AppDatabase>();
    final v = await db.deviceMetadataDao.getShowConflictToasts();
    if (!mounted) return;
    setState(() => _showInboundToasts = v);
  }

  @override
  Widget build(BuildContext context) {
    final tether = RepositoryProvider.of<TetherSession>(context);
    final notifier = RepositoryProvider.of<ConflictNotifier>(context);
    final conflictQueue =
        RepositoryProvider.of<ConflictQueueService>(context);
    return ConflictToastHost(
      notifier: notifier,
      onViewTapped: (ev) => ConflictDiffSheet.show(context, ev),
      // Predicate is closed over the cached pref so the toast host
      // can decide synchronously each time a raised event arrives.
      // The setting screen re-flips the cache via [_refreshToastPref]
      // through a router-wide rebuild on shell pop.
      showInboundToasts: () => _showInboundToasts,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('HMS - Offline'),
          actions: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Center(
                child: TetherPill(
                  stream: tether.statusStream,
                  initial: tether.status,
                  onTap: () => _onPillTapped(context, tether),
                ),
              ),
            ),
            ConflictCountIcon(
              countStream: conflictQueue.totalCountStream(),
              // Conflict navigation — push the inbox, then wire
              // the inbox's own tap handler to the resolution modal.
              onTap: () => context.go('/conflicts'),
            ),
            const _ThemeToggleButton(),
            const SizedBox(width: 8),
          ],
        ),
        drawer: const _AppDrawer(),
        body: Column(
          children: [
            TetherBanner(
              stream: tether.statusStream,
              initial: tether.status,
              onPrimaryAction: () => _onBannerAction(context, tether),
            ),
            Expanded(child: widget.child),
          ],
        ),
      ),
    );
  }

  Future<void> _onPillTapped(BuildContext context, TetherSession tether) async {
    final s = tether.status;
    // For error/degraded states, route to the existing preflight dialog
    // so the user can grant perms / open settings.
    if (s is PermissionMissing || s is AdapterOff || s is Disconnected) {
      final result = await BlePreflight().check();
      if (!context.mounted) return;
      if (!result.isReady) {
        await showBlePreflightDialog(context, result);
        if (context.mounted) await tether.onAppForeground();
      }
    }
  }

  Future<void> _onBannerAction(
      BuildContext context, TetherSession tether) async {
    final result = await BlePreflight().check();
    if (!context.mounted) return;
    if (result.isReady) {
      // Trigger a fresh scan if we're not already searching/tethered.
      await tether.onAppForeground();
    } else {
      await showBlePreflightDialog(context, result);
      if (context.mounted) await tether.onAppForeground();
    }
  }
}

class _ThemeToggleButton extends StatelessWidget {
  const _ThemeToggleButton();

  @override
  Widget build(BuildContext context) {
    return IconButton(
      icon: const Icon(Icons.brightness_auto),
      onPressed: () => context.read<ThemeCubit>().cycle(),
      tooltip: 'Toggle theme',
    );
  }
}

class _AppDrawer extends StatelessWidget {
  const _AppDrawer();

  @override
  Widget build(BuildContext context) {
    return NavigationDrawer(
      children: [
        const DrawerHeader(
          child: Text(
            'HMS - Offline',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
          ),
        ),
        ListTile(
          leading: const Icon(Icons.home),
          title: const Text('Home'),
          onTap: () {
            Navigator.pop(context);
            context.go('/');
          },
        ),
        ListTile(
          leading: const Icon(Icons.people),
          title: const Text('Patients'),
          onTap: () {
            Navigator.pop(context);
            context.go('/patients');
          },
        ),
        ListTile(
          leading: const Icon(Icons.sync),
          title: const Text('Sync'),
          onTap: () {
            Navigator.pop(context);
            context.go('/sync');
          },
        ),
        ListTile(
          leading: const Icon(Icons.settings),
          title: const Text('Settings'),
          onTap: () {
            Navigator.pop(context);
            context.go('/settings');
          },
        ),
      ],
    );
  }
}

GoRouter buildRouter(OnboardingCubit onboardingCubit) {
  return GoRouter(
    initialLocation: '/patients',
    redirect: (context, state) {
      final onboardingState = onboardingCubit.state;
      final isOnboarding = state.matchedLocation == '/onboarding';

      if (onboardingState is OnboardingRequired && !isOnboarding) {
        return '/onboarding';
      }
      if (onboardingState is OnboardingComplete && isOnboarding) {
        return '/patients';
      }

      return null;
    },
    refreshListenable: _CubitListenable(onboardingCubit),
    routes: [
      GoRoute(
        path: '/onboarding',
        builder: (_, __) => const OnboardingScreen(),
      ),
      ShellRoute(
        builder: (_, __, child) => AppShell(child: child),
        routes: [
          GoRoute(path: '/', builder: (context, __) => _buildHome(context)),
          GoRoute(
            path: '/patients',
            builder: (context, __) => _buildPatientList(context),
            routes: [
              GoRoute(
                path: 'new',
                builder: (context, __) =>
                    _buildAddEditPatient(context, patientId: null),
              ),
              GoRoute(
                path: ':id',
                builder: (context, state) =>
                    _buildPatientDetail(context, state.pathParameters['id']!),
                routes: [
                  GoRoute(
                    path: 'edit',
                    builder: (context, state) => _buildAddEditPatient(
                      context,
                      patientId: state.pathParameters['id']!,
                    ),
                  ),
                  GoRoute(
                    path: 'vitals/new',
                    builder: (context, state) =>
                        _buildAddVitals(context, state.pathParameters['id']!),
                  ),
                  GoRoute(
                    path: 'records/new',
                    builder: (context, state) =>
                        _buildAddRecord(context, state.pathParameters['id']!),
                  ),
                  GoRoute(
                    path: 'records/:recordId',
                    builder: (context, state) => _buildRecordDetail(
                      context,
                      patientId: state.pathParameters['id']!,
                      recordId: state.pathParameters['recordId']!,
                    ),
                  ),
                ],
              ),
            ],
          ),
          GoRoute(path: '/sync', builder: (_, __) => const SyncStatusScreen()),
          GoRoute(
            path: '/conflicts',
            builder: (context, __) => _buildConflictsInbox(context),
          ),
          GoRoute(
            path: '/settings',
            builder: (_, __) => const SettingsScreen(),
          ),
        ],
      ),
    ],
  );
}

class _CubitListenable extends ChangeNotifier {
  late final StreamSubscription _subscription;

  _CubitListenable(OnboardingCubit cubit) {
    _subscription = cubit.stream.listen((_) => notifyListeners());
  }

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}

Widget _buildHome(BuildContext context) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  return BlocProvider(
    create: (_) => HomeCubit(
      patientRepo: deps.patientRepo,
      syncRepo: deps.syncRepo,
    )..refreshLastSync(),
    child: const HomeScreen(),
  );
}

Widget _buildPatientList(BuildContext context) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  return BlocProvider(
    create: (_) => PatientBloc(
      repository: deps.patientRepo,
      clock: deps.clock,
      deviceId: deps.deviceId,
      staffName: deps.staffName,
      staffRole: deps.staffRole,
    )..add(const PatientLoadEvent()),
    child: const PatientListScreen(),
  );
}

Widget _buildAddEditPatient(BuildContext context, {required String? patientId}) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  return BlocProvider(
    create: (_) => PatientBloc(
      repository: deps.patientRepo,
      clock: deps.clock,
      deviceId: deps.deviceId,
      staffName: deps.staffName,
      staffRole: deps.staffRole,
    )..add(const PatientLoadEvent()),
    child: AddEditPatientScreen(patientId: patientId),
  );
}

Widget _buildPatientDetail(BuildContext context, String patientId) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  return MultiBlocProvider(
    providers: [
      BlocProvider(
        create: (_) => PatientBloc(
          repository: deps.patientRepo,
          clock: deps.clock,
          deviceId: deps.deviceId,
          staffName: deps.staffName,
          staffRole: deps.staffRole,
        )..add(const PatientLoadEvent()),
      ),
      BlocProvider(
        create: (_) => VitalBloc(
          repository: deps.vitalRepo,
          clock: deps.clock,
          deviceId: deps.deviceId,
          staffName: deps.staffName,
        )..add(VitalLoadEvent(patientId)),
      ),
      BlocProvider(
        create: (_) => RecordBloc(
          repository: deps.recordRepo,
          clock: deps.clock,
          deviceId: deps.deviceId,
          staffName: deps.staffName,
          staffRole: deps.staffRole,
        )..add(RecordLoadEvent(patientId)),
      ),
    ],
    child: PatientDetailScreen(patientId: patientId),
  );
}

Widget _buildAddVitals(BuildContext context, String patientId) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  return BlocProvider(
    create: (_) => VitalBloc(
      repository: deps.vitalRepo,
      clock: deps.clock,
      deviceId: deps.deviceId,
      staffName: deps.staffName,
    )..add(VitalLoadEvent(patientId)),
    child: AddVitalSignsScreen(patientId: patientId),
  );
}

Widget _buildAddRecord(BuildContext context, String patientId) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  return BlocProvider(
    create: (_) => RecordBloc(
      repository: deps.recordRepo,
      clock: deps.clock,
      deviceId: deps.deviceId,
      staffName: deps.staffName,
      staffRole: deps.staffRole,
    )..add(RecordLoadEvent(patientId)),
    child: AddMedicalRecordScreen(patientId: patientId),
  );
}

Widget _buildRecordDetail(
  BuildContext context, {
  required String patientId,
  required String recordId,
}) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  return RecordDetailScreen(
    patientId: patientId,
    recordId: recordId,
    repository: deps.recordRepo,
  );
}

Widget _buildConflictsInbox(BuildContext context) {
  final deps = RepositoryProvider.of<AppDependencies>(context);
  final queue = RepositoryProvider.of<ConflictQueueService>(context);
  final resolutionService =
      RepositoryProvider.of<ConflictResolutionService>(context);
  final db = RepositoryProvider.of<AppDatabase>(context);
  return Builder(
    builder: (innerContext) => ConflictsInboxScreen(
      summariesStream: queue.listSummariesStream(),
      patientRepo: deps.patientRepo,
      recordRepo: deps.recordRepo,
      // Conflict resolution — push the modal as a bottom sheet rooted on
      // the inbox's own context so dismiss-on-pop works without
      // jumping back to `/patients`.
      onOpenResolution: (table, rowId) {
        ConflictResolutionScreen.show(
          innerContext,
          tableName: table,
          rowId: rowId,
          resolutionService: resolutionService,
          patientsDao: db.patientsDao,
          medicalRecordsDao: db.medicalRecordsDao,
          conflictQueue: queue,
        );
      },
    ),
  );
}