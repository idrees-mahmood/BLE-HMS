// Telemetry coverage for the dormant legacy positional-Merkle pipeline.
//
// The coordinator emits four kinds of envelope:
//
//   - `merkle_walk_request_sent` per outbound walk_request frame.
//   - `merkle_walk_response_received` on every inbound walk_response.
//   - `row_request_sent` when a leaf-mismatch triggers a row pull.
//   - `merkle_walk_round` aggregated once the round-silence timer fires
//     (or `flushPendingRound` is called).
//
// Walk-round completion is best-effort because the wire protocol is
// stateless), so the assertions here cover the structure of the emitted
// envelope rather than tight timing guarantees.

import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/ble_manager.dart' show PeerDeviceInfo;
import 'package:hms_offline/features/sync/merkle/merkle_message.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/merkle/merkle_walk_coordinator.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/features/testing/debug_event_emitter.dart';
import 'package:hms_offline/features/testing/test_mode_service.dart';

class _CapturingTransport implements SyncTransport {
  final List<({String peer, BleMessage msg})> sent = [];
  final _events = StreamController<TransportEvent>.broadcast();
  @override
  Stream<TransportEvent> get events => _events.stream;
  @override
  Future<void> sendMessage(String peerDeviceId, BleMessage message) async {
    sent.add((peer: peerDeviceId, msg: message));
  }

  @override
  Future<PeerDeviceInfo> readPeerInfo(String peerId) async =>
      const PeerDeviceInfo(
        deviceId: '',
        deviceName: '',
        deviceType: 'esp32_relay',
        lamportClock: 0,
      );
  @override
  dynamic startScan() => null;
  @override
  Future<void> connectToPeer(String peerId) async {}
  @override
  Future<void> disconnect(String peerId) async {}
  @override
  Future<void> dispose() async => _events.close();
}

Future<void> _seedPatient(
  AppDatabase db, {
  required String id,
  required int lamport,
  String? leafHash,
}) async {
  await db.into(db.patients).insert(
        PatientsCompanion.insert(
          patientId: id,
          firstName: 'F$id',
          lastName: 'L$id',
          dateOfBirth: DateTime.utc(2000),
          gender: 'Other',
          registrationDate: DateTime.utc(2026, 5, 1),
          lamportTimestamp: lamport,
          originDeviceId: 'phA',
          lastModifiedDeviceId: 'phA',
          lastModifiedAt: DateTime.utc(2026, 5, 1),
          rowLeafHash: Value(leafHash),
        ),
      );
}

void main() {
  setUpAll(() => debugPrint = (_, {wrapWidth}) {});

  late AppDatabase db;
  late _CapturingTransport transport;
  late MerkleTreeBuilder builder;
  late MerkleWalkCoordinator coord;
  late TestModeService testMode;
  late List<Map<String, Object?>> captured;
  late DebugEventEmitter emitter;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    transport = _CapturingTransport();
    builder = MerkleTreeBuilder(db);
    captured = <Map<String, Object?>>[];
    testMode = TestModeService()..begin(testId: 't-merkle', step: 'main');
    emitter = DebugEventEmitter(service: testMode, sink: captured.add);
    coord = MerkleWalkCoordinator(
      builder: builder,
      transport: transport,
      peerDeviceId: 'phB',
      localDeviceId: 'phA',
      debugEmitter: emitter,
      // Tight quiet window so tests don't sit on a real-time timer.
      roundQuietWindow: const Duration(milliseconds: 30),
    );
  });

  tearDown(() async => db.close());

  List<Map<String, Object?>> eventsOfType(String type) =>
      captured.where((e) => e['event_type'] == type).toList();

  Map<String, dynamic> payloadOf(Map<String, Object?> e) =>
      e['payload']! as Map<String, dynamic>;

  test('start() emits merkle_walk_request_sent with byte_size > 0', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
    final reqs = eventsOfType('merkle_walk_request_sent');
    expect(reqs, hasLength(1));
    final p = payloadOf(reqs.single);
    expect(p['table'], 'patients');
    expect(p['path'], <int>[]);
    expect(p['byte_size'] as int, greaterThan(0));
  });

  test('start() with matching roots emits nothing — no round opened', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    final tree = await builder.buildForPatients();
    await coord.start(table: 'patients', remoteRoot: tree.rootHash);
    expect(captured, isEmpty);
  });

  test(
      'onWalkResponse(internal) emits merkle_walk_response_received '
      'plus the bisected walk_request', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
    final resp = MerkleWalkResponse.internal(
      table: 'patients',
      path: const <int>[],
      leftHash: 'aa' * 16,
      rightHash: 'cc' * 16,
    );
    await coord.onWalkResponse(resp);
    final received = eventsOfType('merkle_walk_response_received');
    expect(received, hasLength(1));
    final p = payloadOf(received.single);
    expect(p['table'], 'patients');
    expect(p['kind'], 'internal');
    expect(p['byte_size'] as int, greaterThan(0));
    // The bisected walk also surfaces as a request.
    expect(eventsOfType('merkle_walk_request_sent'), hasLength(1));
  });

  test('onWalkResponse(leaf-mismatch) emits row_request_sent', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await _seedPatient(db, id: 'P2', lamport: 2, leafHash: 'bb' * 16);
    final resp = MerkleWalkResponse.leaf(
      table: 'patients',
      path: const [0],
      rowId: 'P9',
      leafHash: 'ff' * 16,
    );
    await coord.onWalkResponse(resp);
    final rowReqs = eventsOfType('row_request_sent');
    expect(rowReqs, hasLength(1));
    final p = payloadOf(rowReqs.single);
    expect(p['table'], 'patients');
    expect(p['row_id'], 'P9');
    expect(p['byte_size'] as int, greaterThan(0));
  });

  test(
      'round-completion timer flushes merkle_walk_round with aggregated '
      'byte counters and table set', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
    // Wait past the quiet window for the round-completion timer to fire.
    await Future<void>.delayed(const Duration(milliseconds: 80));
    final rounds = eventsOfType('merkle_walk_round');
    expect(rounds, hasLength(1));
    final p = payloadOf(rounds.single);
    expect(p['peer_device_id'], 'phB');
    expect(p['tables'], ['patients']);
    expect(p['total_walk_bytes'] as int, greaterThan(0));
    expect(p['total_row_bytes'], 0);
    expect(p['duration_ms'] as int, greaterThanOrEqualTo(0));
  });

  test('flushPendingRound emits the aggregate immediately', () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
    coord.flushPendingRound();
    final rounds = eventsOfType('merkle_walk_round');
    expect(rounds, hasLength(1));
  });

  test('multiple tables in the same round collapse to a single envelope',
      () async {
    await _seedPatient(db, id: 'P1', lamport: 1, leafHash: 'aa' * 16);
    await coord.start(table: 'patients', remoteRoot: 'ff' * 16);
    // Second start before the quiet window expires — should extend the
    // current round, not open a new one.
    await coord.start(table: 'medical_records', remoteRoot: 'ee' * 16);
    coord.flushPendingRound();
    final rounds = eventsOfType('merkle_walk_round');
    expect(rounds, hasLength(1));
    final tables = payloadOf(rounds.single)['tables'] as List;
    expect(tables, containsAll(['patients', 'medical_records']));
  });
}
