// Tests for `ConflictResolutionScreen` — resolution modal.
//
// The screen composes the conflict-resolution widgets against a live
// `ConflictResolutionService`. We use an in-memory `AppDatabase` and
// the real service rather than mocks: the screen's contract is "build
// a correct merged row and hand it to the service", and a mock that
// agreed to whatever the screen passed would not pin that contract.
// The end-to-end shape (correct merged firstName / currentWard / etc.
// landing on disk) is what we care about.

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/screens/conflict_resolution_screen.dart';
import 'package:hms_offline/features/sync/widgets/conflict_field_card.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

const _localDevice = 'phone-A';

PatientsCompanion _seedPatient(
  String id, {
  int lamport = 1,
  String firstName = 'Local',
  String lastName = 'L',
  String? currentWard = '3A',
  bool isDeleted = false,
}) {
  return PatientsCompanion.insert(
    patientId: id,
    firstName: firstName,
    lastName: lastName,
    dateOfBirth: DateTime.utc(1990, 1, 1),
    gender: 'F',
    registrationDate: DateTime.utc(2026, 1, 1),
    lastModifiedAt: DateTime.utc(2026, 1, 1),
    lamportTimestamp: lamport,
    originDeviceId: _localDevice,
    lastModifiedDeviceId: _localDevice,
    isDeleted: Value(isDeleted),
    currentWard: Value(currentWard),
  );
}

Future<void> _seedDevice(AppDatabase db, String deviceId) async {
  await db.deviceMetadataDao.upsert(
    DeviceMetadataTableCompanion.insert(
      deviceId: deviceId,
      deviceName: 'phone',
      deviceType: 'phone',
      firstSeenAt: DateTime.utc(2026, 5, 1),
    ),
  );
}

/// Build a minimal but well-formed `payloadJson` for a patient branch.
String _patientBranchJson({
  required String patientId,
  required String firstName,
  required String lastName,
  String? currentWard,
  bool isDeleted = false,
  int lamport = 2,
}) {
  return jsonEncode({
    'patientId': patientId,
    'firstName': firstName,
    'lastName': lastName,
    'dateOfBirth': DateTime.utc(1990, 1, 1).toIso8601String(),
    'gender': 'F',
    'phoneNumber': null,
    'emergencyContact': null,
    'bloodType': null,
    'allergies': null,
    'chronicConditions': null,
    'admissionNotes': null,
    'registrationDate': DateTime.utc(2026, 1, 1).toIso8601String(),
    'currentWard': currentWard,
    'assignedDoctor': null,
    'lamportTimestamp': lamport,
    'originDeviceId': 'phone-B',
    'lastModifiedDeviceId': 'phone-B',
    'lastModifiedAt': DateTime.utc(2026, 5, 14).toIso8601String(),
    'isDeleted': isDeleted,
    'parentLamport': 1,
    'parentRowHash': '0' * 32,
  });
}

Future<void> _seedBranch(
  AppDatabase db, {
  required String id,
  required String rowId,
  required String payloadJson,
  required int lamport,
  required String rowHash,
  required String parentRowHash,
  bool isDeleted = false,
  String table = 'patients',
}) async {
  await db.conflictBranchesDao.insertBranch(
    id: id,
    rowId: rowId,
    tableName: table,
    lamport: lamport,
    parentLamport: 1,
    parentRowHash: parentRowHash,
    rowHash: rowHash,
    lastModifiedDeviceId: 'phone-B',
    lastModifiedAt: DateTime.utc(2026, 5, 14),
    isDeleted: isDeleted,
    payloadJson: payloadJson,
    observedAt: DateTime.utc(2026, 5, 14),
  );
  if (table == 'patients') {
    await db.patientsDao.setConflictPending(rowId, true);
  } else {
    await db.medicalRecordsDao.setConflictPending(rowId, true);
  }
}

void main() {
  late AppDatabase db;
  late LamportClockService clock;
  late ConflictQueueService queue;
  late ConflictResolutionService resolutionService;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await _seedDevice(db, _localDevice);
    clock = LamportClockService(db.deviceMetadataDao, _localDevice);
    await clock.init();
    queue = ConflictQueueService(
      branchesDao: db.conflictBranchesDao,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
    );
    resolutionService = ConflictResolutionService(
      db: db,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      branchesDao: db.conflictBranchesDao,
      conflictQueue: queue,
      clock: clock,
      localDeviceId: _localDevice,
      wallClock: () => DateTime.utc(2026, 5, 20, 12),
    );
  });

  tearDown(() async => db.close());

  Widget wrap(Widget child) => MaterialApp(
        home: Scaffold(body: child),
      );

  ConflictResolutionScreen buildScreen({
    String tableName = 'patients',
    String rowId = 'P1',
  }) {
    return ConflictResolutionScreen(
      tableName: tableName,
      rowId: rowId,
      resolutionService: resolutionService,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      conflictQueue: queue,
    );
  }

  group('rendering', () {
    testWidgets('renders provenance row + per-branch cards for conflicted '
        'fields and an agreed row for matching ones', (tester) async {
      await db.patientsDao.upsert(_seedPatient('P1', firstName: 'Alice'));
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await _seedBranch(
        db,
        id: 'b1',
        rowId: 'P1',
        payloadJson: _patientBranchJson(
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'L',
          currentWard: '3B',
        ),
        lamport: 2,
        rowHash: 'bb' * 16,
        parentRowHash: localHash,
      );

      // Tall test viewport so both the conflicted Wrap *and* the agreed
      // section fit on screen without scrolling.
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(wrap(buildScreen()));
      await tester.pumpAndSettle();

      // The header announces the version count.
      expect(find.textContaining('versions'), findsWidgets);
      // currentWard differs → cards rendered (one per branch).
      expect(find.byType(ConflictFieldCard), findsWidgets);
      // firstName is the same on both → goes into the agreed bucket.
      expect(find.byType(ConflictAgreedFieldRow), findsWidgets);
    });
  });

  group('selection', () {
    testWidgets('tapping a branch card flips selection to that branch',
        (tester) async {
      await db.patientsDao.upsert(_seedPatient('P1', firstName: 'Alice'));
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await _seedBranch(
        db,
        id: 'b1',
        rowId: 'P1',
        payloadJson: _patientBranchJson(
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'L',
          currentWard: '3B',
        ),
        lamport: 2,
        rowHash: 'bb' * 16,
        parentRowHash: localHash,
      );

      await tester.pumpWidget(wrap(buildScreen()));
      await tester.pumpAndSettle();

      // Find the 3B card (remote) and tap it.
      final remoteCard = find.widgetWithText(ConflictFieldCard, '3B');
      expect(remoteCard, findsOneWidget);
      // Initially "mine" is selected → remote card is not selected.
      ConflictFieldCard widget =
          tester.widget<ConflictFieldCard>(remoteCard);
      expect(widget.isSelected, isFalse);

      await tester.tap(remoteCard);
      await tester.pumpAndSettle();

      widget = tester.widget<ConflictFieldCard>(remoteCard);
      expect(widget.isSelected, isTrue);
    });
  });

  group('save', () {
    testWidgets('Save merge calls resolvePatient with the selected branch '
        'values', (tester) async {
      await db.patientsDao.upsert(_seedPatient('P1', firstName: 'Alice'));
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await _seedBranch(
        db,
        id: 'b1',
        rowId: 'P1',
        payloadJson: _patientBranchJson(
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'L',
          currentWard: '3B',
        ),
        lamport: 2,
        rowHash: 'bb' * 16,
        parentRowHash: localHash,
      );

      await tester.pumpWidget(wrap(buildScreen()));
      await tester.pumpAndSettle();

      // Tap the remote currentWard card to flip selection to '3B'.
      await tester.tap(find.widgetWithText(ConflictFieldCard, '3B'));
      await tester.pumpAndSettle();

      // Tap Save merge.
      await tester.tap(find.text('Save merge'));
      await tester.pumpAndSettle();

      final merged = await db.patientsDao.findById('P1');
      expect(merged, isNotNull);
      expect(merged!.currentWard, '3B');
      expect(merged.firstName, 'Alice'); // agreed
      expect(merged.conflictPending, isFalse);
      expect(
        await db.conflictBranchesDao.branchesFor('patients', 'P1'),
        isEmpty,
      );
    });
  });

  group('review later', () {
    testWidgets('Review later closes the screen without resolving',
        (tester) async {
      await db.patientsDao.upsert(_seedPatient('P1', firstName: 'Alice'));
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await _seedBranch(
        db,
        id: 'b1',
        rowId: 'P1',
        payloadJson: _patientBranchJson(
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'L',
          currentWard: '3B',
        ),
        lamport: 2,
        rowHash: 'bb' * 16,
        parentRowHash: localHash,
      );

      // Push the screen onto a navigator so pop() has somewhere to go.
      bool closed = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                await Navigator.of(ctx).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) => Scaffold(body: buildScreen()),
                  ),
                );
                closed = true;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Save merge'), findsOneWidget);

      await tester.tap(find.text('Review later'));
      await tester.pumpAndSettle();

      expect(closed, isTrue);
      // The branches must still be there — nothing was written.
      expect(
        await db.conflictBranchesDao.branchesFor('patients', 'P1'),
        hasLength(1),
      );
      final row = await db.patientsDao.findById('P1');
      expect(row!.conflictPending, isTrue);
    });
  });

  group('bulk actions', () {
    testWidgets(
        '"Keep all mine" resets every conflicted-field selection to local',
        (tester) async {
      await db.patientsDao.upsert(_seedPatient('P1', firstName: 'Alice'));
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await _seedBranch(
        db,
        id: 'b1',
        rowId: 'P1',
        payloadJson: _patientBranchJson(
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'L',
          currentWard: '3B',
        ),
        lamport: 2,
        rowHash: 'bb' * 16,
        parentRowHash: localHash,
      );

      await tester.pumpWidget(wrap(buildScreen()));
      await tester.pumpAndSettle();

      // Flip the currentWard selection to the remote branch first.
      await tester.tap(find.widgetWithText(ConflictFieldCard, '3B'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ConflictFieldCard>(
              find.widgetWithText(ConflictFieldCard, '3B'),
            )
            .isSelected,
        isTrue,
      );

      // Tap "Keep all mine" — selection should snap back to local.
      await tester.tap(find.text('Keep all mine'));
      await tester.pumpAndSettle();

      final mineCard = find.widgetWithText(ConflictFieldCard, '3A');
      expect(
        tester.widget<ConflictFieldCard>(mineCard).isSelected,
        isTrue,
      );
      final remoteCard = find.widgetWithText(ConflictFieldCard, '3B');
      expect(
        tester.widget<ConflictFieldCard>(remoteCard).isSelected,
        isFalse,
      );
    });
  });

  group('deletion conflict', () {
    testWidgets(
        'is_deleted differs across branches → renders binary keep/delete '
        'choice instead of the field grid', (tester) async {
      // Local is alive; branch is a tombstone.
      await db.patientsDao.upsert(_seedPatient('P1', firstName: 'Alice'));
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await _seedBranch(
        db,
        id: 'b1',
        rowId: 'P1',
        payloadJson: _patientBranchJson(
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'L',
          currentWard: '3A',
          isDeleted: true,
        ),
        lamport: 2,
        rowHash: 'bb' * 16,
        parentRowHash: localHash,
        isDeleted: true,
      );

      await tester.pumpWidget(wrap(buildScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Keep this record (with edits)'), findsOneWidget);
      expect(find.text('Confirm deletion'), findsOneWidget);
      // Field cards are hidden in deletion mode.
      expect(find.byType(ConflictFieldCard), findsNothing);
    });

    testWidgets('Confirm deletion → save writes is_deleted=true',
        (tester) async {
      await db.patientsDao.upsert(_seedPatient('P1', firstName: 'Alice'));
      final localHash = (await db.patientsDao.currentContentHash('P1'))!;
      await _seedBranch(
        db,
        id: 'b1',
        rowId: 'P1',
        payloadJson: _patientBranchJson(
          patientId: 'P1',
          firstName: 'Alice',
          lastName: 'L',
          currentWard: '3A',
          isDeleted: true,
        ),
        lamport: 2,
        rowHash: 'bb' * 16,
        parentRowHash: localHash,
        isDeleted: true,
      );

      await tester.pumpWidget(wrap(buildScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Confirm deletion'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save merge'));
      await tester.pumpAndSettle();

      final row = await db.patientsDao.findById('P1');
      expect(row!.isDeleted, isTrue);
      expect(row.conflictPending, isFalse);
      expect(
        await db.conflictBranchesDao.branchesFor('patients', 'P1'),
        isEmpty,
      );
    });
  });

  group('computeFieldSet (unit)', () {
    test('agreed fields land in agreed; differing fields land in conflicted',
        () {
      final local = BranchEntry(
        key: kLocalBranchKey,
        label: 'mine',
        isLocal: true,
        deviceId: 'phone-A',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: false,
        fields: {
          'firstName': 'Alice',
          'lastName': 'L',
          'currentWard': '3A',
        },
      );
      final remote = BranchEntry(
        key: 'b1',
        label: 'phone-B',
        isLocal: false,
        deviceId: 'phone-B',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: false,
        fields: {
          'firstName': 'Alice',
          'lastName': 'L',
          'currentWard': '3B',
        },
      );
      final fs = computeFieldSet([local, remote]);
      expect(fs.agreed.keys, containsAll(['firstName', 'lastName']));
      expect(fs.conflicted.keys, contains('currentWard'));
      expect(fs.conflicted['currentWard'], hasLength(2));
    });

    // Bug-C regression (hardware retest 2026-05-19): primary-key fields
    // (`patientId`, `recordId`) must not appear in the field grid. The
    // local entry builder omits the PK from its fields map; the remote
    // branch payload includes it. Without filtering, the union flagged
    // the PK as "conflicting" with local rendered as "(empty)".
    test('primary-key fields are never surfaced as conflicts', () {
      final local = BranchEntry(
        key: kLocalBranchKey,
        label: 'mine',
        isLocal: true,
        deviceId: 'phone-A',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: false,
        // Local entry intentionally omits the primary key — that's the
        // shape `_patientToEntry` produces today.
        fields: const {'firstName': 'Alice'},
      );
      final remote = BranchEntry(
        key: 'b1',
        label: 'phone-B',
        isLocal: false,
        deviceId: 'phone-B',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: false,
        // Remote branch decoded from payload_json carries the PK.
        fields: const {'patientId': 'P1', 'firstName': 'Alice'},
      );
      final fs = computeFieldSet([local, remote]);
      expect(fs.conflicted.keys, isNot(contains('patientId')),
          reason:
              'patientId is the primary key — it must never be rendered as a '
              'conflict field; missing from local map should not pollute the '
              'grid');
      expect(fs.agreed.keys, isNot(contains('patientId')),
          reason:
              'Bug C: patientId is hidden, not agreed/conflicted — should be '
              'omitted from both buckets');

      // Same rule for medical_records primary key.
      final localR = BranchEntry(
        key: kLocalBranchKey,
        label: 'mine',
        isLocal: true,
        deviceId: 'phone-A',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: false,
        fields: const {'recordType': 'note'},
      );
      final remoteR = BranchEntry(
        key: 'b2',
        label: 'phone-B',
        isLocal: false,
        deviceId: 'phone-B',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: false,
        fields: const {'recordId': 'R1', 'recordType': 'note'},
      );
      final fsR = computeFieldSet([localR, remoteR]);
      expect(fsR.conflicted.keys, isNot(contains('recordId')));
      expect(fsR.agreed.keys, isNot(contains('recordId')));
    });

    test('isDeletionConflict picks up mismatched is_deleted', () {
      final alive = BranchEntry(
        key: kLocalBranchKey,
        label: 'mine',
        isLocal: true,
        deviceId: 'phone-A',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: false,
        fields: const {},
      );
      final tombstone = BranchEntry(
        key: 'b1',
        label: 'phone-B',
        isLocal: false,
        deviceId: 'phone-B',
        modifiedAt: DateTime.utc(2026, 1, 1),
        isDeleted: true,
        fields: const {},
      );
      expect(isDeletionConflict([alive, tombstone]), isTrue);
      expect(isDeletionConflict([alive, alive]), isFalse);
    });
  });

  group('defensive', () {
    testWidgets('row with no branches → renders error state instead of grid',
        (tester) async {
      // Seed the row but no branches: the screen should refuse to load.
      await db.patientsDao.upsert(_seedPatient('P1'));

      await tester.pumpWidget(wrap(buildScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Could not load conflict'), findsOneWidget);
      expect(find.byType(ConflictFieldCard), findsNothing);
    });
  });

}
