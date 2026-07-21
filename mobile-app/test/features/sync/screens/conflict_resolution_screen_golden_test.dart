// Golden tests for the canonical `ConflictResolutionScreen` modal states.
//
// Visual-regression coverage for the four canonical modal states:
//
//   1. Two-branch single-field conflict (`current_ward`).
//   2. Two-branch multi-field with one agreed field (collapsed row).
//   3. Three-branch tabbed mode (≥3 branches activates the tab layout).
//   4. Deletion-conflict binary keep/delete.
//
// Goldens are CPU-rendered (no fonts beyond the default Ahem) at a
// fixed 1080×2400 logical size and 1.0 devicePixelRatio for
// determinism. Regenerate with:
//
//   flutter test --update-goldens \
//       test/features/sync/screens/conflict_resolution_screen_golden_test.dart
//
// We DELIBERATELY don't enable a real font loader — the screen uses
// `Theme.of(context).textTheme`, which on goldens degrades to the
// fallback monospace box font. That's fine: we're regression-testing
// layout, spacing, and structural composition, not typography.

import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/screens/conflict_resolution_screen.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

const _localDevice = 'phone-A';

PatientsCompanion _seedPatient(
  String id, {
  int lamport = 1,
  String firstName = 'Alice',
  String lastName = 'Liu',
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

String _patientBranchJson({
  required String patientId,
  required String firstName,
  required String lastName,
  String? currentWard,
  bool isDeleted = false,
  int lamport = 2,
  String originDeviceId = 'phone-B',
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
    'originDeviceId': originDeviceId,
    'lastModifiedDeviceId': originDeviceId,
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
  required String deviceId,
  bool isDeleted = false,
}) async {
  await db.conflictBranchesDao.insertBranch(
    id: id,
    rowId: rowId,
    tableName: 'patients',
    lamport: lamport,
    parentLamport: 1,
    parentRowHash: parentRowHash,
    rowHash: rowHash,
    lastModifiedDeviceId: deviceId,
    lastModifiedAt: DateTime.utc(2026, 5, 14),
    isDeleted: isDeleted,
    payloadJson: payloadJson,
    observedAt: DateTime.utc(2026, 5, 14),
  );
  await db.patientsDao.setConflictPending(rowId, true);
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

  Widget wrapForGolden(Widget child) => MaterialApp(
        // Light theme baseline keeps the golden deterministic across
        // host themes (CI on dark macOS vs. local light Linux would
        // otherwise produce different goldens).
        theme: ThemeData.light(useMaterial3: true),
        home: Scaffold(body: child),
      );

  ConflictResolutionScreen buildScreen({String rowId = 'P1'}) {
    return ConflictResolutionScreen(
      tableName: 'patients',
      rowId: rowId,
      resolutionService: resolutionService,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      conflictQueue: queue,
    );
  }

  // Fixed test viewport for deterministic golden output. 1080×2400 ≈
  // a Pixel-7 phone with the iOS safe-area cropped — large enough to
  // fit the whole modal without a scroll cliff.
  void setGoldenViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('golden: two-branch single-field (current_ward only)',
      (tester) async {
    setGoldenViewport(tester);
    await db.patientsDao.upsert(_seedPatient('P1'));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(
      db,
      id: 'b1',
      rowId: 'P1',
      payloadJson: _patientBranchJson(
        patientId: 'P1',
        firstName: 'Alice',
        lastName: 'Liu',
        currentWard: '3B',
      ),
      lamport: 2,
      rowHash: 'bb' * 16,
      parentRowHash: localHash,
      deviceId: 'phone-B',
    );

    await tester.pumpWidget(wrapForGolden(buildScreen()));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/two_branch_single_field.png'),
    );
  });

  testWidgets('golden: two-branch multi-field with one agreed field collapsed',
      (tester) async {
    setGoldenViewport(tester);
    // Local has firstName=Alice, lastName=Liu, currentWard=3A.
    // Remote disagrees on lastName and currentWard but matches firstName.
    // → firstName lands in the collapsed "agreed" bucket.
    await db.patientsDao.upsert(_seedPatient('P1'));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(
      db,
      id: 'b1',
      rowId: 'P1',
      payloadJson: _patientBranchJson(
        patientId: 'P1',
        firstName: 'Alice',
        lastName: 'Chen',
        currentWard: '3B',
      ),
      lamport: 2,
      rowHash: 'bb' * 16,
      parentRowHash: localHash,
      deviceId: 'phone-B',
    );

    await tester.pumpWidget(wrapForGolden(buildScreen()));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/two_branch_multi_field_with_agreed.png'),
    );
  });

  testWidgets('golden: three-branch tabbed mode', (tester) async {
    setGoldenViewport(tester);
    await db.patientsDao.upsert(_seedPatient('P1'));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(
      db,
      id: 'b1',
      rowId: 'P1',
      payloadJson: _patientBranchJson(
        patientId: 'P1',
        firstName: 'Alice',
        lastName: 'Liu',
        currentWard: '3B',
        originDeviceId: 'phone-B',
      ),
      lamport: 2,
      rowHash: 'bb' * 16,
      parentRowHash: localHash,
      deviceId: 'phone-B',
    );
    await _seedBranch(
      db,
      id: 'b2',
      rowId: 'P1',
      payloadJson: _patientBranchJson(
        patientId: 'P1',
        firstName: 'Alice',
        lastName: 'Liu',
        currentWard: '3C',
        originDeviceId: 'phone-C',
      ),
      lamport: 3,
      rowHash: 'cc' * 16,
      parentRowHash: localHash,
      deviceId: 'phone-C',
    );

    await tester.pumpWidget(wrapForGolden(buildScreen()));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/three_branch_tabbed.png'),
    );
  });

  testWidgets('golden: deletion-conflict binary keep/delete', (tester) async {
    setGoldenViewport(tester);
    // Local row is alive; remote branch is a tombstone.
    await db.patientsDao.upsert(_seedPatient('P1'));
    final localHash = (await db.patientsDao.currentContentHash('P1'))!;
    await _seedBranch(
      db,
      id: 'b1',
      rowId: 'P1',
      payloadJson: _patientBranchJson(
        patientId: 'P1',
        firstName: 'Alice',
        lastName: 'Liu',
        currentWard: '3A',
        isDeleted: true,
      ),
      lamport: 2,
      rowHash: 'bb' * 16,
      parentRowHash: localHash,
      deviceId: 'phone-B',
      isDeleted: true,
    );

    await tester.pumpWidget(wrapForGolden(buildScreen()));
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/deletion_conflict_binary.png'),
    );
  });
}
