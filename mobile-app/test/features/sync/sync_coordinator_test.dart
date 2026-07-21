import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/sync_coordinator.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'sync_coordinator_test.mocks.dart';

@GenerateMocks([BLEManager, SyncEngine])
void main() {
  late MockBLEManager mockBle;
  late MockSyncEngine mockEngine;
  late StreamController<BleEvent> events;
  late SyncCoordinator coord;

  setUp(() {
    mockBle = MockBLEManager();
    mockEngine = MockSyncEngine();
    events = StreamController<BleEvent>.broadcast();
    when(mockBle.events).thenAnswer((_) => events.stream);
    when(mockEngine.processDataUpdate(any, any)).thenAnswer((_) async => 0);
    when(mockEngine.handleDigestAnnounce(any, any)).thenAnswer((_) async {});
    when(mockEngine.handleDigestRequest(any, any)).thenAnswer((_) async {});
    coord = SyncCoordinator(
      bleManager: mockBle,
      syncEngine: mockEngine,
    )..start();
  });

  tearDown(() async {
    await coord.dispose();
    await events.close();
  });

  BleMessage ack(Map<String, dynamic> payload) => BleMessage(
        messageId: 'a-${payload.hashCode}',
        messageType: 'ack',
        senderDeviceId: 'peer-1',
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: payload,
      );

  BleMessage dataUpdate() => BleMessage(
        messageId: 'd-1',
        messageType: 'data_update',
        senderDeviceId: 'peer-1',
        senderLamportClock: 7,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: const {'dataType': 'patients', 'records': []},
      );

  test('ack with highestLamportSeen does NOT advance the watermark '
      '(post-Step-7: ack carries no correctness signal)', () async {
    // Inverse of pre-Step-7 behaviour: the ack handler used to write
    // `lastAcked = highestLamportSeen`, which caused the trap
    // documented in `docs/sync-design-evolution.md` §2.3. Now the
    // coordinator just logs the ack; the watermark is advanced
    // exclusively by `SyncEngine._sendLocalDelta` from row lamports
    // it actually transmitted. This test pins the new contract:
    // dispatch goes nowhere off-path, no repo writes happen.
    events.add(BleEvent(
      type: BleEventType.messageReceived,
      deviceId: 'peer-1',
      message: ack(const {'ackedMessageId': 'm1', 'highestLamportSeen': 42}),
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    // Engine handlers must not be invoked for an ack.
    verifyNever(mockEngine.processDataUpdate(any, any));
    verifyNever(mockEngine.handleDigestAnnounce(any, any));
    verifyNever(mockEngine.handleDigestRequest(any, any));
  });

  test('ack without highestLamportSeen is also a no-op', () async {
    events.add(BleEvent(
      type: BleEventType.messageReceived,
      deviceId: 'peer-1',
      message: ack(const {'ackedMessageId': 'm1'}),
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verifyNever(mockEngine.processDataUpdate(any, any));
    verifyNever(mockEngine.handleDigestAnnounce(any, any));
    verifyNever(mockEngine.handleDigestRequest(any, any));
  });

  test('data_update is dispatched to SyncEngine.processDataUpdate', () async {
    final m = dataUpdate();
    events.add(BleEvent(
      type: BleEventType.messageReceived,
      deviceId: 'peer-1',
      message: m,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verify(mockEngine.processDataUpdate(m, 'peer-1')).called(1);
  });

  test('messageReceived with null message is ignored', () async {
    events.add(const BleEvent(
      type: BleEventType.messageReceived,
      deviceId: 'peer-1',
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verifyNever(mockEngine.processDataUpdate(any, any));
    verifyNever(mockEngine.handleDigestAnnounce(any, any));
    verifyNever(mockEngine.handleDigestRequest(any, any));
  });

  BleMessage digestAnnounce() => BleMessage(
        messageId: 'da-1',
        messageType: 'digest_announce',
        senderDeviceId: 'peer-1',
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: const {
          'patients': 'pp',
          'vital_signs': 'vv',
          'medical_records': 'rr',
        },
      );

  BleMessage digestRequest() => BleMessage(
        messageId: 'dr-1',
        messageType: 'digest_request',
        senderDeviceId: 'peer-1',
        senderLamportClock: 0,
        timestamp: DateTime.now(),
        ttl: 5,
        hopCount: 0,
        payload: const {'tables': ['patients']},
      );

  test('digest_announce is dispatched to SyncEngine.handleDigestAnnounce',
      () async {
    final m = digestAnnounce();
    events.add(BleEvent(
      type: BleEventType.messageReceived,
      deviceId: 'peer-1',
      message: m,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verify(mockEngine.handleDigestAnnounce(m, 'peer-1')).called(1);
  });

  test('digest_request is dispatched to SyncEngine.handleDigestRequest',
      () async {
    final m = digestRequest();
    events.add(BleEvent(
      type: BleEventType.messageReceived,
      deviceId: 'peer-1',
      message: m,
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verify(mockEngine.handleDigestRequest(m, 'peer-1')).called(1);
  });

  test('non-message events are ignored (no engine/repo calls)', () async {
    events.add(const BleEvent(
      type: BleEventType.deviceConnected,
      deviceId: 'peer-1',
    ));
    events.add(const BleEvent(
      type: BleEventType.deviceDisconnected,
      deviceId: 'peer-1',
    ));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    verifyNever(mockEngine.processDataUpdate(any, any));
    verifyNever(mockEngine.handleDigestAnnounce(any, any));
    verifyNever(mockEngine.handleDigestRequest(any, any));
  });
}
