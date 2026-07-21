import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/row_digest.dart';

/// medical-record leaf hashing: `row_leaf_hash` must be recomputed on every
/// medical_records write so the Merkle build (Phase C) reads a coherent
/// cached value with no rebuild. These tests exercise the full Drift
/// query path against an in-memory SQLite, not just the helpers.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    // medical_records has a FK to patients; insert a parent row once so
    // the upsert path can succeed without distracting from the hash
    // assertions.
    await db.patientsDao.upsert(PatientsCompanion(
      patientId: const Value('PAT-1'),
      firstName: const Value('Ada'),
      lastName: const Value('Lovelace'),
      dateOfBirth: Value(DateTime.utc(1815, 12, 10)),
      gender: const Value('Female'),
      registrationDate: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
      lamportTimestamp: const Value(1),
      originDeviceId: const Value('dev-A'),
      lastModifiedDeviceId: const Value('dev-A'),
      lastModifiedAt: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
      isDeleted: const Value(false),
    ));
  });
  tearDown(() async => db.close());

  MedicalRecordsCompanion sample(
    String id, {
    required int lamport,
    String patientId = 'PAT-1',
    DateTime? recordDate,
    String recordType = 'observation',
    String recordData = '{"bp":"120/80"}',
    String recordedBy = 'Dr. Turing',
    String recordedByRole = 'doctor',
    String? severity = 'low',
    String status = 'active',
    bool isDeleted = false,
  }) =>
      MedicalRecordsCompanion(
        recordId: Value(id),
        patientId: Value(patientId),
        recordDate: Value(recordDate ?? DateTime.utc(2026, 5, 1, 9, 0, 0)),
        recordType: Value(recordType),
        recordData: Value(recordData),
        recordedBy: Value(recordedBy),
        recordedByRole: Value(recordedByRole),
        severity: Value(severity),
        status: Value(status),
        lamportTimestamp: Value(lamport),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        isDeleted: Value(isDeleted),
      );

  group('row_leaf_hash population', () {
    test('upsert stores a 32-hex-char row_leaf_hash', () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final row = await db.medicalRecordsDao.findById('R1');
      expect(row, isNotNull);
      expect(row!.rowLeafHash, isNotNull);
      expect(row.rowLeafHash!.length, 32);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(row.rowLeafHash!), isTrue);
    });

    test('same content, different lamport → different leaf hashes', () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final h1 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 2));
      final h2 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('different content, same lamport → different leaf hashes', () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final h1 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      await db.medicalRecordsDao
          .upsert(sample('R1', lamport: 1, recordData: '{"bp":"130/90"}'));
      final h2 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('softDelete produces a leaf hash distinct from the live row',
        () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final h1 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      await db.medicalRecordsDao.softDelete(
        'R1',
        lastModifiedAt: DateTime.utc(2026, 5, 2),
        lamportTimestamp: 2,
        lastModifiedDeviceId: 'dev-A',
      );
      final h2 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('idempotent rewrite of the same companion yields the same hash',
        () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final h1 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final h2 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      expect(h2, equals(h1));
    });

    test('updateFields recomputes the leaf hash from the merged row', () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final h1 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      await db.medicalRecordsDao.updateFields(MedicalRecordsCompanion(
        recordId: const Value('R1'),
        status: const Value('resolved'),
        lamportTimestamp: const Value(2),
      ));
      final h2 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
      // Confirm the recomputation actually pulled the unchanged columns
      // off disk rather than hashing only the partial companion: it must
      // match a full-companion upsert with the same final state.
      await db.medicalRecordsDao
          .upsert(sample('R1', lamport: 2, status: 'resolved'));
      final h3 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      expect(h3, equals(h2));
    });

    test('setConflictPending leaves row_leaf_hash unchanged', () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 1));
      final h1 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      await db.medicalRecordsDao.setConflictPending('R1', true);
      final h2 = (await db.medicalRecordsDao.findById('R1'))!.rowLeafHash;
      expect(h2, equals(h1));
    });

    test('currentContentHash returns null for missing rows', () async {
      expect(await db.medicalRecordsDao.currentContentHash('nope'), isNull);
    });

    test('currentContentHash matches the content portion of the leaf',
        () async {
      await db.medicalRecordsDao.upsert(sample('R1', lamport: 7));
      final row = (await db.medicalRecordsDao.findById('R1'))!;
      final ch = (await db.medicalRecordsDao.currentContentHash('R1'))!;
      // Reconstruct the leaf hash from the live row + helper-derived
      // content hash; this proves currentContentHash uses the same
      // serialisation as the DAO's internal leaf computation.
      final expected = leafHash(
        rowId: row.recordId,
        lamport: row.lamportTimestamp,
        isDeleted: row.isDeleted,
        contentHash: ch,
      );
      expect(row.rowLeafHash, equals(expected));
    });
  });

  group('regression pin', () {
    // Pinned vector: any change to the field set, the serialisation,
    // or the hash composition will break this assertion.
    // Update the literal only after deliberately changing the algorithm.
    test('known medical record → known leaf hash', () async {
      final companion = MedicalRecordsCompanion(
        recordId: const Value('PIN-1'),
        patientId: const Value('PAT-1'),
        recordDate: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        recordType: const Value('observation'),
        recordData: const Value('{"bp":"120/80"}'),
        recordedBy: const Value('Dr. Turing'),
        recordedByRole: const Value('doctor'),
        severity: const Value('low'),
        status: const Value('active'),
        lamportTimestamp: const Value(42),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        isDeleted: const Value(false),
      );
      await db.medicalRecordsDao.upsert(companion);
      final row = (await db.medicalRecordsDao.findById('PIN-1'))!;
      // Generated 2026-05-10 from the hash algorithm above:
      //   leaf = trunc128(sha256("PIN-1:42:0:" + content_hash))
      //   content_hash = trunc128(sha256(
      //     "patient_id=PAT-1"
      //     "\x1frecord_data={\"bp\":\"120/80\"}"
      //     "\x1frecord_date=2026-05-01T09:00:00.000Z"
      //     "\x1frecord_type=observation"
      //     "\x1frecorded_by=Dr. Turing"
      //     "\x1frecorded_by_role=doctor"
      //     "\x1fseverity=low"
      //     "\x1fstatus=active"
      //   ))
      expect(row.rowLeafHash, equals('51504e64737ba8b26c2784e702e39fa6'));
    });
  });
}
