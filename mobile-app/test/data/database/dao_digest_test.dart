import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/row_digest.dart';

/// End-to-end tests for the per-table `digest()` accessors. These run
/// against a real in-memory SQLite, so they verify the full Drift
/// query path, not just the helper.
void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
  });

  tearDown(() async => db.close());

  PatientsCompanion patient(String id, int lamport, {bool deleted = false}) =>
      PatientsCompanion(
        patientId: Value(id),
        firstName: const Value('Test'),
        lastName: const Value('Patient'),
        dateOfBirth: Value(DateTime.utc(2000, 1, 1)),
        gender: const Value('Other'),
        registrationDate: Value(DateTime.utc(2026, 5, 1)),
        lamportTimestamp: Value(lamport),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1)),
        // patients.version was dropped in schema v4.
        isDeleted: Value(deleted),
      );

  VitalSignsCompanion vital(String id, int lamport, {bool deleted = false}) =>
      VitalSignsCompanion(
        vitalId: Value(id),
        patientId: const Value('p1'),
        measurementTime: Value(DateTime.utc(2026, 5, 1)),
        measuredBy: const Value('staff'),
        lamportTimestamp: Value(lamport),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1)),
        // vital_signs.version was dropped in schema v6 (Phase A
        // Vital signs are immutable G-Set entries.
        isDeleted: Value(deleted),
      );

  MedicalRecordsCompanion record(String id, int lamport,
          {bool deleted = false}) =>
      MedicalRecordsCompanion(
        recordId: Value(id),
        patientId: const Value('p1'),
        recordDate: Value(DateTime.utc(2026, 5, 1)),
        recordType: const Value('note'),
        recordData: const Value('{}'),
        recordedBy: const Value('staff'),
        recordedByRole: const Value('Doctor'),
        status: const Value('active'),
        lamportTimestamp: Value(lamport),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1)),
        // medical_records.version was dropped in schema v5 as part of
        // Medical records use parent-match conflict detection.
        isDeleted: Value(deleted),
      );

  group('PatientsDao.digest', () {
    test('empty table → SHA-256 of empty input', () async {
      const empty =
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
      expect(await db.patientsDao.digest(), empty);
    });

    test('matches the helper applied to the same logical rows', () async {
      await db.patientsDao.upsert(patient('p2', 200));
      await db.patientsDao.upsert(patient('p1', 100));
      final expected = computeRowDigest([
        const DigestRow(id: 'p1', lamport: 100, isDeleted: false),
        const DigestRow(id: 'p2', lamport: 200, isDeleted: false),
      ]);
      expect(await db.patientsDao.digest(), expected);
    });

    test('insertion order does not change the digest', () async {
      await db.patientsDao.upsert(patient('p3', 300));
      await db.patientsDao.upsert(patient('p1', 100));
      await db.patientsDao.upsert(patient('p2', 200));
      final d1 = await db.patientsDao.digest();

      // Wipe and re-insert in a different order.
      await db.delete(db.patients).go();
      await db.patientsDao.upsert(patient('p2', 200));
      await db.patientsDao.upsert(patient('p3', 300));
      await db.patientsDao.upsert(patient('p1', 100));
      final d2 = await db.patientsDao.digest();

      expect(d1, d2);
    });

    test('a tombstone row contributes a different digest from its live form',
        () async {
      await db.patientsDao.upsert(patient('p1', 100));
      final live = await db.patientsDao.digest();

      await db.patientsDao.softDelete(
        'p1',
        lastModifiedAt: DateTime.utc(2026, 5, 1),
        lamportTimestamp: 100,
        lastModifiedDeviceId: 'dev-A',
      );
      final tombstoned = await db.patientsDao.digest();

      expect(tombstoned, isNot(live));
    });

    test('changing one row\'s lamport changes the digest', () async {
      await db.patientsDao.upsert(patient('p1', 100));
      final before = await db.patientsDao.digest();
      await db.patientsDao.upsert(patient('p1', 101));
      final after = await db.patientsDao.digest();
      expect(after, isNot(before));
    });

    test('two databases holding the same logical state agree', () async {
      final dbB = AppDatabase.forTesting(NativeDatabase.memory());
      await db.patientsDao.upsert(patient('p1', 100));
      await db.patientsDao.upsert(patient('p2', 200));
      await dbB.patientsDao.upsert(patient('p2', 200));
      await dbB.patientsDao.upsert(patient('p1', 100));
      expect(await db.patientsDao.digest(), await dbB.patientsDao.digest());
      await dbB.close();
    });
  });

  group('VitalSignsDao.digest', () {
    test('empty table → SHA-256 of empty input', () async {
      const empty =
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
      expect(await db.vitalSignsDao.digest(), empty);
    });

    test('matches the helper applied to the same logical rows', () async {
      await db.vitalSignsDao.upsert(vital('v1', 50));
      await db.vitalSignsDao.upsert(vital('v2', 60, deleted: true));
      final expected = computeRowDigest([
        const DigestRow(id: 'v1', lamport: 50, isDeleted: false),
        const DigestRow(id: 'v2', lamport: 60, isDeleted: true),
      ]);
      expect(await db.vitalSignsDao.digest(), expected);
    });
  });

  group('MedicalRecordsDao.digest', () {
    test('empty table → SHA-256 of empty input', () async {
      const empty =
          'e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855';
      expect(await db.medicalRecordsDao.digest(), empty);
    });

    test('matches the helper applied to the same logical rows', () async {
      await db.medicalRecordsDao.upsert(record('r1', 10));
      await db.medicalRecordsDao.upsert(record('r2', 20));
      await db.medicalRecordsDao.upsert(record('r3', 30, deleted: true));
      final expected = computeRowDigest([
        const DigestRow(id: 'r1', lamport: 10, isDeleted: false),
        const DigestRow(id: 'r2', lamport: 20, isDeleted: false),
        const DigestRow(id: 'r3', lamport: 30, isDeleted: true),
      ]);
      expect(await db.medicalRecordsDao.digest(), expected);
    });
  });

  group('cross-table independence', () {
    test('per-table digests are independent (mutations leak nowhere)',
        () async {
      await db.patientsDao.upsert(patient('p1', 100));
      final pBefore = await db.patientsDao.digest();
      final vBefore = await db.vitalSignsDao.digest();
      final rBefore = await db.medicalRecordsDao.digest();

      // Add a vital — should change only the vitals digest.
      await db.vitalSignsDao.upsert(vital('v1', 50));

      expect(await db.patientsDao.digest(), pBefore);
      expect(await db.vitalSignsDao.digest(), isNot(vBefore));
      expect(await db.medicalRecordsDao.digest(), rBefore);
    });
  });
}
