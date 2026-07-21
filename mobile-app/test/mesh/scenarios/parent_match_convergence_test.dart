// test/mesh/scenarios/parent_match_convergence_test.dart
//
// End-to-end coverage of the Phase A parent-match conflict-detection
// semantics through the in-process virtual-mesh harness. Three
// scenarios that together prove the new model converges silently when
// a write descends from the receiver's local version, surfaces a
// branch when it does not, and propagates a sentinel merge-commit so
// other phones clear their queued branches too.
//
// The three scenarios mirror the canonical parent-match cases:
//
//   1. Fast-forward — A creates, B receives, A edits with the right
//      parent pointers; B fast-forwards the edit and never sees a
//      branch.
//   2. Concurrent edit — both phones edit the same row before either
//      sync; each one's local row survives and the other phone's edit
//      lands in `conflict_branches` with `conflict_pending=true`.
//   3. Sentinel close — phone A resolves by writing a merge-commit
//      whose `parentRowHash` is `sentinelHash(sorted([localHash,
//      branchHash]))`; phone B receives it and silently clears its
//      branch.
//
// Two real virtual-phone stacks (each with its own in-memory DB,
// Lamport clock, repositories, ConflictQueueService and SyncEngine)
// participate. Wire traffic is hand-pumped between the two engines
// via `SyncEngine.processDataUpdate` rather than going through the
// `VirtualEsp32Relay`. The relay is a flooding store-and-forward
// that re-delivers every queued message on every sync round and
// performs no receiver-side message-ID dedup (see
// `mobile-app/lib/testing/virtual_esp32_relay.dart`), so repeated
// `syncAll` rounds in this test would deterministically duplicate
// branch rows and make sentinel-set equality between phones flaky.
// Production deployments dedup by message ID on the receiver, so
// pumping each message exactly once here is the more faithful
// reproduction of the on-the-wire behaviour.
@Tags(['simulation'])
library;

import 'package:flutter_test/flutter_test.dart';

import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/row_digest.dart';
import 'package:hms_offline/testing/test_mesh.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

void main() {
  group('Scenario: Parent-match convergence', () {
    late TestMesh mesh;

    setUp(() async {
      // No relay — we drive the data path manually between two
      // engines. The mesh class still gives us the two fully-wired
      // virtual phones (DB, clock, repos, ConflictQueueService,
      // SyncEngine) with one call.
      mesh = TestMesh(virtualPhoneCount: 2, useRelay: false);
      await mesh.setup();
    });

    tearDown(() async {
      await mesh.teardown();
    });

    test(
        'fast-forward: A creates → A edits with correct parent → B applies '
        'silently', () async {
      final a = mesh.phone(0);
      final b = mesh.phone(1);

      // Phone-A creates P1; ship the row to phone-B.
      final created = await a.createPatient(
        firstName: 'Alice',
        lastName: 'Carter',
      );
      final p1Id = created.patientId;
      await _shipPatient(a, b, p1Id);

      final bRow = await b.findPatient(p1Id);
      expect(bRow, isNotNull,
          reason: 'phone-B must have received the row from phone-A');
      expect(bRow!.firstName, 'Alice');
      expect(await b.branchesForPatient(p1Id), isEmpty,
          reason: 'first arrival of a new row is a clean insert, not a branch');

      // Phone-A edits the row with parent metadata pointing at the
      // version phone-B currently has on disk — i.e. the row A just
      // created. The wire payload will carry the same parent
      // pointers, so phone-B fast-forwards silently.
      final parentLamport = (await a.findPatient(p1Id))!.lamportTimestamp;
      final parentRowHash = await a.currentPatientContentHash(p1Id);
      expect(parentRowHash, isNotNull);

      await a.editPatient(
        p1Id,
        firstName: 'Alice Updated',
        parentLamport: parentLamport,
        parentRowHash: parentRowHash,
      );
      await _shipPatient(a, b, p1Id);

      final bAfter = await b.findPatient(p1Id);
      expect(bAfter, isNotNull);
      expect(bAfter!.firstName, 'Alice Updated',
          reason: 'parent-match must fast-forward the edit onto phone-B');
      expect(await b.branchesForPatient(p1Id), isEmpty,
          reason: 'no branches should be raised by a clean fast-forward');
      expect(bAfter.conflictPending, isFalse,
          reason: 'fast-forward never flips conflict_pending');

      // Phone-A's own state is unchanged — the resolver never feeds
      // its own writes back through the detector.
      final aAfter = await a.findPatient(p1Id);
      expect(aAfter!.firstName, 'Alice Updated');
      expect(await a.branchesForPatient(p1Id), isEmpty);
      expect(aAfter.conflictPending, isFalse);
    });

    test('concurrent edits surface as branches on both phones', () async {
      final a = mesh.phone(0);
      final b = mesh.phone(1);

      // Converge on the original row first.
      final created = await a.createPatient(
        firstName: 'Alice',
        lastName: 'Carter',
      );
      final p1Id = created.patientId;
      await _shipPatient(a, b, p1Id);

      // Capture the shared-ancestor view on each phone, then race
      // two edits. The parent pointers stamped on each edit reference
      // that shared ancestor on each phone's local disk; once the
      // edits cross over they fail parent-match against the other
      // phone's freshly-written row and must queue as branches.
      final aBefore = await a.findPatient(p1Id);
      final bBefore = await b.findPatient(p1Id);
      final aParentHash = await a.currentPatientContentHash(p1Id);
      final bParentHash = await b.currentPatientContentHash(p1Id);
      expect(aParentHash, equals(bParentHash),
          reason: 'both phones must hash the shared ancestor identically');

      await a.editPatient(
        p1Id,
        firstName: 'Alice-A',
        parentLamport: aBefore!.lamportTimestamp,
        parentRowHash: aParentHash,
      );
      await b.editPatient(
        p1Id,
        firstName: 'Alice-B',
        parentLamport: bBefore!.lamportTimestamp,
        parentRowHash: bParentHash,
      );

      // Exchange the two concurrent edits, exactly once in each
      // direction. The detector on each receiver runs its parent-
      // match gate against the writer's current local row and
      // decides to queue.
      await _shipPatient(a, b, p1Id);
      await _shipPatient(b, a, p1Id);

      // Each phone keeps its own write on disk — parent-match never
      // silently overwrites the local row.
      final aRow = await a.findPatient(p1Id);
      final bRow = await b.findPatient(p1Id);
      expect(aRow!.firstName, 'Alice-A',
          reason: 'phone-A preserves its own concurrent write');
      expect(bRow!.firstName, 'Alice-B',
          reason: 'phone-B preserves its own concurrent write');
      expect(aRow.conflictPending, isTrue,
          reason: 'inbound concurrent edit flips conflict_pending on A');
      expect(bRow.conflictPending, isTrue,
          reason: 'inbound concurrent edit flips conflict_pending on B');

      // Each phone's branch table has exactly one entry — the OTHER
      // phone's edit — with the payload preserved verbatim. Direct
      // delivery (one message per direction) yields a deterministic
      // single-branch state.
      final aBranches = await a.branchesForPatient(p1Id);
      final bBranches = await b.branchesForPatient(p1Id);
      expect(aBranches, hasLength(1),
          reason: 'A should have exactly one branch (B\'s edit)');
      expect(bBranches, hasLength(1),
          reason: 'B should have exactly one branch (A\'s edit)');
      expect(aBranches.single.payloadJson, contains('"firstName":"Alice-B"'),
          reason: 'A\'s branch holds B\'s edit verbatim');
      expect(bBranches.single.payloadJson, contains('"firstName":"Alice-A"'),
          reason: 'B\'s branch holds A\'s edit verbatim');
      expect(aBranches.single.lastModifiedDeviceId, b.deviceId);
      expect(bBranches.single.lastModifiedDeviceId, a.deviceId);
    });

    test(
        'sentinel close: A resolves → B clears its branch on the merge '
        'commit', () async {
      final a = mesh.phone(0);
      final b = mesh.phone(1);

      // Drive both phones into a one-branch-each state, identical to
      // the previous test's end state.
      final created = await a.createPatient(
        firstName: 'Alice',
        lastName: 'Carter',
      );
      final p1Id = created.patientId;
      await _shipPatient(a, b, p1Id);

      final aBefore = await a.findPatient(p1Id);
      final bBefore = await b.findPatient(p1Id);
      final ancestorHash = await a.currentPatientContentHash(p1Id);

      await a.editPatient(
        p1Id,
        firstName: 'Alice-A',
        parentLamport: aBefore!.lamportTimestamp,
        parentRowHash: ancestorHash,
      );
      await b.editPatient(
        p1Id,
        firstName: 'Alice-B',
        parentLamport: bBefore!.lamportTimestamp,
        parentRowHash: ancestorHash,
      );

      await _shipPatient(a, b, p1Id);
      await _shipPatient(b, a, p1Id);

      // Sanity: both phones now hold exactly one branch (the other's
      // concurrent edit) and flag the row as conflicted.
      expect((await a.branchesForPatient(p1Id)).length, 1);
      expect((await b.branchesForPatient(p1Id)).length, 1);
      expect((await a.findPatient(p1Id))!.conflictPending, isTrue);
      expect((await b.findPatient(p1Id))!.conflictPending, isTrue);

      // Phone-A resolves by writing a merge-commit. The resolution's
      // `parentRowHash` is `sentinelHash(sorted([localHash,
      // branchHash]))` — i.e. it descends from A's local content
      // (currently "Alice-A") plus every branch A has queued
      // ("Alice-B"). Phone-B, which holds the symmetric pair (own
      // local "Alice-B" + branch "Alice-A"), computes the same
      // sentinel after sorting, and that match is what fires the
      // sentinel-close path on the receiver.
      //
      // We pick a brand-new `firstName` ("Alice-Merged") to prove the
      // value travels through the merge — choosing 'Alice-A' would
      // make the assertion ambiguous since that's already on disk on
      // phone-A.
      final aLocalHash = (await a.currentPatientContentHash(p1Id))!;
      final aBranch = (await a.branchesForPatient(p1Id)).single;
      final sentinel = sentinelHash([aLocalHash, aBranch.rowHash]);

      // Sanity-check the sentinel symmetry — without this the test
      // could pass for the wrong reason (e.g. a coincidental hash
      // collision on one side).
      final bLocalHash = (await b.currentPatientContentHash(p1Id))!;
      final bBranch = (await b.branchesForPatient(p1Id)).single;
      expect(
        sentinelHash([bLocalHash, bBranch.rowHash]),
        equals(sentinel),
        reason: 'both phones must agree on the merge sentinel — '
            'sentinelHash sorts its inputs, so the symmetric branch '
            'sets must hash to the same value',
      );

      // Bump A's clock so the merge-commit is causally newer than
      // every branch (matches what the production resolver does).
      a.clock.tick();
      await a.clock.persist();

      await a.editPatient(
        p1Id,
        firstName: 'Alice-Merged',
        parentLamport: aBefore.lamportTimestamp,
        parentRowHash: sentinel,
      );
      // The detector clears the *receiver's* branches when the
      // sentinel matches; the sender never re-runs the detector on
      // its own write, so the local clear is the resolver's job in
      // production. Model that here.
      await a.conflictQueue.clearBranches('patients', p1Id);

      // Ship the merge-commit to phone-B.
      await _shipPatient(a, b, p1Id);

      final aAfter = await a.findPatient(p1Id);
      final bAfter = await b.findPatient(p1Id);
      expect(aAfter!.firstName, 'Alice-Merged');
      expect(bAfter!.firstName, 'Alice-Merged',
          reason: 'sentinel-close must apply A\'s resolved value to B');
      expect(await a.branchesForPatient(p1Id), isEmpty,
          reason: 'A\'s branches were cleared at resolution time');
      expect(await b.branchesForPatient(p1Id), isEmpty,
          reason: 'sentinel-close must clear B\'s branches');
      expect(aAfter.conflictPending, isFalse);
      expect(bAfter.conflictPending, isFalse,
          reason: 'B\'s conflict_pending flag must drop with the branches');
    });
  });
}

/// Hand-pump phone `src`'s current view of `patientId` into phone
/// `dst`'s sync engine as a one-shot `data_update` message. Matches
/// the wire format `SyncEngine._sendLocalDelta` emits — see the
/// `_patientToJson` helper in `lib/features/sync/sync_engine.dart` —
/// so `processDataUpdate` exercises exactly the same parent-match
/// gate that production traffic hits.
Future<void> _shipPatient(
  VirtualPhone src,
  VirtualPhone dst,
  String patientId,
) async {
  final row = await src.findPatient(patientId);
  if (row == null) {
    throw StateError('cannot ship $patientId from ${src.deviceId}: row absent');
  }
  final message = BleMessage(
    messageId: UuidGenerator.generate(),
    messageType: BleConstants.messageTypeDataUpdate,
    senderDeviceId: src.deviceId,
    senderLamportClock: row.lamportTimestamp,
    timestamp: DateTime.now(),
    ttl: 5,
    hopCount: 0,
    payload: {
      'dataType': BleConstants.dataTypePatients,
      'operation': BleConstants.operationUpdate,
      'records': [_patientRowToWireJson(row)],
      'senderStaffName': src.deviceName,
    },
  );
  await dst.syncEngine.processDataUpdate(message, src.deviceId);
}

/// Serialise a [Patient] row to the wire JSON shape that
/// [SyncEngine.processDataUpdate] expects under
/// `payload.records[*]`. Mirrors `SyncEngine._patientToJson` (which
/// is private) so the convergence test can hand-craft each
/// data_update message that the engines exchange.
Map<String, dynamic> _patientRowToWireJson(Patient p) => {
      'patientId': p.patientId,
      'firstName': p.firstName,
      'lastName': p.lastName,
      'dateOfBirth': p.dateOfBirth.toIso8601String(),
      'gender': p.gender,
      'phoneNumber': p.phoneNumber,
      'emergencyContact': p.emergencyContact,
      'bloodType': p.bloodType,
      'allergies': p.allergies,
      'chronicConditions': p.chronicConditions,
      'admissionNotes': p.admissionNotes,
      'registrationDate': p.registrationDate.toIso8601String(),
      'currentWard': p.currentWard,
      'assignedDoctor': p.assignedDoctor,
      'lamportTimestamp': p.lamportTimestamp,
      'originDeviceId': p.originDeviceId,
      'lastModifiedDeviceId': p.lastModifiedDeviceId,
      'lastModifiedAt': p.lastModifiedAt.toIso8601String(),
      'isDeleted': p.isDeleted,
      'parentLamport': p.parentLamport,
      'parentRowHash': p.parentRowHash,
      'version': 1,
    };
