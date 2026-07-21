import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/repository/message_queue_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/transport/sync_transport.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'digest_announce_three_roots_test.mocks.dart';

@GenerateMocks([
  SyncTransport,
  PatientRepository,
  VitalSignRepository,
  MedicalRecordRepository,
  SyncRepository,
  MessageQueueRepository,
  LamportClockService,
])
void main() {
  // digest-announcement roots: `digest_announce` carries one Merkle root per
  // table under a top-level `roots` map, replacing the legacy
  // top-level per-table SHA-256 digest layout.

  late MockSyncTransport transport;
  late MockPatientRepository patients;
  late MockVitalSignRepository vitals;
  late MockMedicalRecordRepository records;
  late MockSyncRepository syncRepo;
  late MockMessageQueueRepository queueRepo;
  late MockLamportClockService clock;

  setUp(() {
    debugPrint = (_, {wrapWidth}) {};
    transport = MockSyncTransport();
    patients = MockPatientRepository();
    vitals = MockVitalSignRepository();
    records = MockMedicalRecordRepository();
    syncRepo = MockSyncRepository();
    queueRepo = MockMessageQueueRepository();
    clock = MockLamportClockService();

    when(clock.tick()).thenReturn(1);
    when(clock.current).thenReturn(1);
    when(clock.persist()).thenAnswer((_) async {});
    when(transport.sendMessage(any, any)).thenAnswer((_) async {});
    when(syncRepo.getDeviceMetadata())
        .thenAnswer((_) async => DeviceMetadataRow(
              deviceId: 'phone-A',
              deviceName: 'A',
              deviceType: 'phone',
              firstSeenAt: DateTime.utc(2026, 5, 1),
              lamportClock: 0,
              lastAckedLamportPerPeer: '{}',
              showConflictToasts: true,
            ));
  });

  test('SyncEngine.announceDigest sends one Merkle root per table', () async {
    // Stand up an empty AppDatabase so the Merkle builder has tables
    // to scan. An empty table produces an empty-string root — that's
    // fine for this shape test; what we care about is the envelope
    // layout, not the hash contents (covered by merkle_tree_test).
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final engine = SyncEngine(
      transport: transport,
      clock: clock,
      patientRepo: patients,
      vitalRepo: vitals,
      recordRepo: records,
      syncRepo: syncRepo,
      queueRepo: queueRepo,
      merkleBuilder: MerkleTreeBuilder(db),
    );

    await engine.announceDigest('esp32-1');

    final captured = verify(transport.sendMessage('esp32-1', captureAny))
        .captured
        .single as BleMessage;
    expect(captured.messageType, BleConstants.messageTypeDigestAnnounce);

    final payload = captured.payload;
    expect(payload['roots'], isA<Map>(),
        reason:
            'digest-announcement roots: roots map replaces flat top-level keys.');
    final roots = payload['roots'] as Map;
    expect(
      roots.keys.toSet(),
      {
        DigestTable.patients,
        DigestTable.vitalSigns,
        DigestTable.medicalRecords,
      },
      reason: 'announceDigest must publish all three tables every time.',
    );

    // Each root is a string (empty for an empty table; otherwise the
    // 32-hex-char truncated SHA from the Merkle layer). Length-check
    // is intentionally loose because an empty table legitimately has
    // a zero-length root — see merkle_tree.dart's docstring.
    for (final v in roots.values) {
      expect(v, isA<String>());
    }
  });

  test(
      'handleDigestAnnounce reads `roots` map and starts manifest sync per '
      'mismatched table', () async {
    // Build the engine against an empty AppDatabase so the Merkle
    // builder's local roots are deterministic (empty-string roots for
    // every empty table). Then announce a payload that disagrees on
    // exactly one table and assert manifest sync starts only for
    // that table.
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final engine = SyncEngine(
      transport: transport,
      clock: clock,
      patientRepo: patients,
      vitalRepo: vitals,
      recordRepo: records,
      syncRepo: syncRepo,
      queueRepo: queueRepo,
      digestRequestCooldown: const Duration(milliseconds: 1),
      merkleBuilder: MerkleTreeBuilder(db),
    );

    final announce = BleMessage(
      messageId: 'm-1',
      messageType: BleConstants.messageTypeDigestAnnounce,
      senderDeviceId: 'phone-B',
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: const {
        'roots': {
          'patients': 'PAT-REMOTE-ROOT', // diverges from local empty root
          'vital_signs': '', // matches local empty root
          'medical_records': '', // matches local empty root
        },
      },
    );

    await engine.handleDigestAnnounce(announce, 'esp32-1');

    final requests = verify(transport.sendMessage('esp32-1', captureAny))
        .captured
        .whereType<BleMessage>()
        .where((m) => m.messageType == BleConstants.messageTypeManifestRequest)
        .toList();
    expect(requests, hasLength(1));
    expect(requests.single.payload['table'], DigestTable.patients);
  });

  test(
      'handleDigestAnnounce still accepts the legacy top-level shape '
      '(one-release backwards-compat)', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final engine = SyncEngine(
      transport: transport,
      clock: clock,
      patientRepo: patients,
      vitalRepo: vitals,
      recordRepo: records,
      syncRepo: syncRepo,
      queueRepo: queueRepo,
      digestRequestCooldown: const Duration(milliseconds: 1),
      merkleBuilder: MerkleTreeBuilder(db),
    );

    final legacyAnnounce = BleMessage(
      messageId: 'm-legacy',
      messageType: BleConstants.messageTypeDigestAnnounce,
      senderDeviceId: 'phone-B',
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: 5,
      hopCount: 0,
      payload: const {
        // No `roots` wrapper — pre-Phase-C peer.
        'patients': 'PAT-REMOTE-ROOT',
        'vital_signs': '',
        'medical_records': '',
      },
    );

    await engine.handleDigestAnnounce(legacyAnnounce, 'esp32-1');

    final manifestRequests = verify(
            transport.sendMessage('esp32-1', captureAny))
        .captured
        .whereType<BleMessage>()
        .where((m) => m.messageType == BleConstants.messageTypeManifestRequest)
        .toList();
    expect(manifestRequests, hasLength(1));
    expect(manifestRequests.single.payload['table'], DigestTable.patients);
  });
}
