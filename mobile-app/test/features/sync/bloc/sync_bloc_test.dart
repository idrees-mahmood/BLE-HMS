import 'dart:async';

import 'package:bloc_test/bloc_test.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/bloc/sync_bloc.dart';
import 'package:hms_offline/features/sync/bloc/sync_event.dart';
import 'package:hms_offline/features/sync/bloc/sync_state.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'sync_bloc_test.mocks.dart';

@GenerateMocks([BLEManager, SyncEngine])
void main() {
  late MockBLEManager mockBle;
  late MockSyncEngine mockEngine;
  late StreamController<BleEvent> bleEventController;

  setUp(() {
    mockBle = MockBLEManager();
    mockEngine = MockSyncEngine();
    bleEventController = StreamController<BleEvent>.broadcast();

    when(mockBle.events).thenAnswer((_) => bleEventController.stream);
    when(mockBle.startScan())
        .thenReturn(Stream<DiscoveredDevice>.empty().listen((_) {}));
    when(mockBle.connect(any)).thenAnswer((_) async {});
    when(mockBle.disconnect(any)).thenAnswer((_) async {});
    when(mockBle.dispose()).thenAnswer((_) async {});
  });

  tearDown(() async {
    await bleEventController.close();
  });

  SyncBloc makeBloc() => SyncBloc(
        bleManager: mockBle,
        syncEngine: mockEngine,
      );

  group('SyncBloc', () {
    test('initial state is SyncIdle', () {
      final bloc = makeBloc();
      expect(bloc.state, isA<SyncIdle>());
      bloc.close();
    });

    blocTest<SyncBloc, SyncState>(
      'SyncStartScanEvent emits SyncScanning',
      build: makeBloc,
      act: (bloc) => bloc.add(const SyncStartScanEvent()),
      expect: () => [isA<SyncScanning>()],
    );

    blocTest<SyncBloc, SyncState>(
      'SyncStopScanEvent after scan emits SyncIdle',
      build: makeBloc,
      act: (bloc) async {
        bloc.add(const SyncStartScanEvent());
        await Future<void>.delayed(Duration.zero);
        bloc.add(const SyncStopScanEvent());
      },
      expect: () => [isA<SyncScanning>(), isA<SyncIdle>()],
    );

    blocTest<SyncBloc, SyncState>(
      'SyncConnectToDeviceEvent emits SyncConnecting',
      build: makeBloc,
      act: (bloc) => bloc.add(const SyncConnectToDeviceEvent('dev-b')),
      expect: () => [isA<SyncConnecting>()],
    );

    blocTest<SyncBloc, SyncState>(
      'SyncPerformSyncEvent emits InProgress then Complete on success',
      build: makeBloc,
      setUp: () {
        when(mockEngine.performSync(any)).thenAnswer(
          (_) async => const SyncSummary(
            peerDeviceId: 'dev-b',
            recordsSent: 3,
            recordsReceived: 1,
            conflictsResolved: 0,
          ),
        );
      },
      act: (bloc) => bloc.add(const SyncPerformSyncEvent('dev-b')),
      expect: () => [isA<SyncInProgress>(), isA<SyncComplete>()],
    );

    blocTest<SyncBloc, SyncState>(
      'SyncPerformSyncEvent emits SyncError when engine throws',
      build: makeBloc,
      setUp: () {
        when(mockEngine.performSync(any)).thenThrow(Exception('BLE failed'));
      },
      act: (bloc) => bloc.add(const SyncPerformSyncEvent('dev-b')),
      expect: () => [isA<SyncInProgress>(), isA<SyncError>()],
    );

    // ACK / data_update routing is now SyncCoordinator's responsibility —
    // see test/features/sync/sync_coordinator_test.dart.
  });
}