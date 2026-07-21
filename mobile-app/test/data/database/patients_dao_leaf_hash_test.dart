import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/row_digest.dart';

/// patient leaf hashing: `row_leaf_hash` must be recomputed on every patients
/// write so the Merkle build (Phase C) reads a coherent cached value
/// with no rebuild. These tests exercise the full Drift query path
/// against an in-memory SQLite, not just the helpers.
void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  PatientsCompanion sample(
    String id, {
    required int lamport,
    String firstName = 'Ada',
    String lastName = 'Lovelace',
    DateTime? dob,
    String gender = 'Female',
    String? phoneNumber,
    String? emergencyContact,
    String? bloodType,
    String? allergies,
    String? chronicConditions,
    String? admissionNotes,
    DateTime? registrationDate,
    String? currentWard,
    String? assignedDoctor,
    bool isDeleted = false,
  }) =>
      PatientsCompanion(
        patientId: Value(id),
        firstName: Value(firstName),
        lastName: Value(lastName),
        dateOfBirth: Value(dob ?? DateTime.utc(1815, 12, 10)),
        gender: Value(gender),
        phoneNumber: Value(phoneNumber),
        emergencyContact: Value(emergencyContact),
        bloodType: Value(bloodType),
        allergies: Value(allergies),
        chronicConditions: Value(chronicConditions),
        admissionNotes: Value(admissionNotes),
        registrationDate:
            Value(registrationDate ?? DateTime.utc(2026, 5, 1, 9, 0, 0)),
        currentWard: Value(currentWard),
        assignedDoctor: Value(assignedDoctor),
        lamportTimestamp: Value(lamport),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        isDeleted: Value(isDeleted),
      );

  group('row_leaf_hash population', () {
    test('upsert stores a 32-hex-char row_leaf_hash', () async {
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final row = await db.patientsDao.findById('P1');
      expect(row, isNotNull);
      expect(row!.rowLeafHash, isNotNull);
      expect(row.rowLeafHash!.length, 32);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(row.rowLeafHash!), isTrue);
    });

    test('same content, different lamport → different leaf hashes', () async {
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final h1 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      await db.patientsDao.upsert(sample('P1', lamport: 2));
      final h2 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('different content, same lamport → different leaf hashes', () async {
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final h1 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      await db.patientsDao.upsert(sample('P1', lamport: 1, firstName: 'Grace'));
      final h2 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('softDelete produces a leaf hash distinct from the live row',
        () async {
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final h1 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      await db.patientsDao.softDelete(
        'P1',
        lastModifiedAt: DateTime.utc(2026, 5, 2),
        lamportTimestamp: 2,
        lastModifiedDeviceId: 'dev-A',
      );
      final h2 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('idempotent rewrite of the same companion yields the same hash',
        () async {
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final h1 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final h2 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      expect(h2, equals(h1));
    });

    test('updateFields recomputes the leaf hash from the merged row', () async {
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final h1 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      await db.patientsDao.updateFields(PatientsCompanion(
        patientId: const Value('P1'),
        firstName: const Value('Renamed'),
        lamportTimestamp: const Value(2),
      ));
      final h2 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
      // Confirm the recomputation actually pulled the unchanged columns
      // off disk rather than hashing only the partial companion: it must
      // match a full-companion upsert with the same final state.
      await db.patientsDao.upsert(
          sample('P1', lamport: 2, firstName: 'Renamed', lastName: 'Lovelace'));
      final h3 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      expect(h3, equals(h2));
    });

    test('setConflictPending leaves row_leaf_hash unchanged', () async {
      await db.patientsDao.upsert(sample('P1', lamport: 1));
      final h1 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      await db.patientsDao.setConflictPending('P1', true);
      final h2 = (await db.patientsDao.findById('P1'))!.rowLeafHash;
      expect(h2, equals(h1));
    });

    test('currentContentHash returns null for missing rows', () async {
      expect(await db.patientsDao.currentContentHash('nope'), isNull);
    });

    test('currentContentHash matches the content portion of the leaf',
        () async {
      await db.patientsDao.upsert(sample('P1', lamport: 7));
      final row = (await db.patientsDao.findById('P1'))!;
      final ch = (await db.patientsDao.currentContentHash('P1'))!;
      // Reconstruct the leaf hash from the live row + helper-derived
      // content hash; this proves currentContentHash uses the same
      // serialisation as the DAO's internal leaf computation.
      final expected = leafHash(
        rowId: row.patientId,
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
    test('known patient → known leaf hash', () async {
      final companion = PatientsCompanion(
        patientId: const Value('PIN-1'),
        firstName: const Value('Ada'),
        lastName: const Value('Lovelace'),
        dateOfBirth: Value(DateTime.utc(1815, 12, 10)),
        gender: const Value('Female'),
        phoneNumber: const Value('+44-0000'),
        emergencyContact: const Value('Babbage'),
        bloodType: const Value('O+'),
        allergies: const Value('none'),
        chronicConditions: const Value(null),
        admissionNotes: const Value(null),
        registrationDate: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        currentWard: const Value('Ward-A'),
        assignedDoctor: const Value('Dr. Turing'),
        lamportTimestamp: const Value(42),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        isDeleted: const Value(false),
      );
      await db.patientsDao.upsert(companion);
      final row = (await db.patientsDao.findById('PIN-1'))!;
      // Generated 2026-05-10 from the hash algorithm above:
      //   leaf = trunc128(sha256("PIN-1:42:0:" + content_hash))
      //   content_hash = trunc128(sha256(
      //     "admission_notes=\x1fallergies=none\x1fassigned_doctor=Dr. Turing"
      //     "\x1fblood_type=O+\x1fchronic_conditions=\x1fcurrent_ward=Ward-A"
      //     "\x1fdate_of_birth=1815-12-10T00:00:00.000Z"
      //     "\x1femergency_contact=Babbage\x1ffirst_name=Ada"
      //     "\x1fgender=Female\x1flast_name=Lovelace"
      //     "\x1fphone_number=+44-0000"
      //     "\x1fregistration_date=2026-05-01T09:00:00.000Z"
      //   ))
      expect(row.rowLeafHash, equals('ca63064d23d738046d58e350962ec9c1'));
    });
  });
}
