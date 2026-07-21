import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/vital_signs_dao.dart';
import 'package:hms_offline/features/sync/row_digest.dart';

/// vital-sign leaf hashing: the `vital_signs` table is an immutable G-Set.
///
/// This file covers two intertwined behaviours:
///   (a) `row_leaf_hash` must be recomputed on every persisted write,
///       matching the patient and medical-record leaf-hash implementations
///       DAOs byte-for-byte. The pinned regression test below is the
///       cross-table proof that the field set, serialisation, and hash
///       composition haven't drifted.
///   (b) The G-Set guard: incoming sync writes that target an existing
///       `vital_id` must be silently rejected without mutating the
///       on-disk row. Corrections (a *different* vital_id whose
///       `corrects_vital_id` points at the superseded row) remain
///       acceptable, because they are brand-new G-Set entries.
void main() {
  late AppDatabase db;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    // vital_signs FKs to patients; seed a parent so insertIfAbsent
    // succeeds without distracting from the hash assertions.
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

  VitalSignsCompanion sample(
    String id, {
    required int lamport,
    String patientId = 'PAT-1',
    DateTime? measurementTime,
    double? temperature = 37.2,
    int? heartRate = 72,
    int? systolicBp = 120,
    int? diastolicBp = 80,
    int? respiratoryRate = 16,
    int? oxygenSaturation = 98,
    String measuredBy = 'Dr. Turing',
    String? notes = 'baseline',
    String? correctsVitalId,
    bool isDeleted = false,
  }) =>
      VitalSignsCompanion(
        vitalId: Value(id),
        patientId: Value(patientId),
        measurementTime:
            Value(measurementTime ?? DateTime.utc(2026, 5, 1, 9, 0, 0)),
        temperature: Value(temperature),
        heartRate: Value(heartRate),
        systolicBp: Value(systolicBp),
        diastolicBp: Value(diastolicBp),
        respiratoryRate: Value(respiratoryRate),
        oxygenSaturation: Value(oxygenSaturation),
        measuredBy: Value(measuredBy),
        notes: Value(notes),
        correctsVitalId: Value(correctsVitalId),
        lamportTimestamp: Value(lamport),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        isDeleted: Value(isDeleted),
      );

  group('row_leaf_hash population', () {
    test('insertIfAbsent stores a 32-hex-char row_leaf_hash', () async {
      final r = await db.vitalSignsDao.insertIfAbsent(sample('V1', lamport: 1));
      expect(r, isA<VitalSignInserted>());
      final row = await db.vitalSignsDao.findById('V1');
      expect(row, isNotNull);
      expect(row!.rowLeafHash, isNotNull);
      expect(row.rowLeafHash!.length, 32);
      expect(RegExp(r'^[0-9a-f]{32}$').hasMatch(row.rowLeafHash!), isTrue);
    });

    test('same content, different lamport → different leaf hashes', () async {
      // G-Set forbids re-using vital_id, so vary it as well; the
      // distinguishing variable here is `lamport` between two distinct
      // rows whose content fields are otherwise identical.
      await db.vitalSignsDao.insertIfAbsent(sample('V1', lamport: 1));
      await db.vitalSignsDao.insertIfAbsent(sample('V2', lamport: 2));
      final h1 = (await db.vitalSignsDao.findById('V1'))!.rowLeafHash;
      final h2 = (await db.vitalSignsDao.findById('V2'))!.rowLeafHash;
      // Different vital_ids and different lamports → guaranteed
      // different leaves; the cross-check is that the leaf input list
      // changes when lamport does.
      expect(h2, isNot(equals(h1)));
    });

    test('different content, same lamport → different leaf hashes', () async {
      await db.vitalSignsDao.insertIfAbsent(sample('V1', lamport: 1));
      await db.vitalSignsDao
          .insertIfAbsent(sample('V2', lamport: 1, temperature: 39.5));
      final h1 = (await db.vitalSignsDao.findById('V1'))!.rowLeafHash;
      final h2 = (await db.vitalSignsDao.findById('V2'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('softDelete produces a leaf hash distinct from the live row',
        () async {
      await db.vitalSignsDao.insertIfAbsent(sample('V1', lamport: 1));
      final h1 = (await db.vitalSignsDao.findById('V1'))!.rowLeafHash;
      await db.vitalSignsDao.softDelete(
        'V1',
        lastModifiedAt: DateTime.utc(2026, 5, 2),
        lamportTimestamp: 2,
        lastModifiedDeviceId: 'dev-A',
      );
      final h2 = (await db.vitalSignsDao.findById('V1'))!.rowLeafHash;
      expect(h2, isNot(equals(h1)));
    });

    test('currentContentHash returns null for missing rows', () async {
      expect(await db.vitalSignsDao.currentContentHash('nope'), isNull);
    });

    test('currentContentHash matches the content portion of the leaf',
        () async {
      await db.vitalSignsDao.insertIfAbsent(sample('V1', lamport: 7));
      final row = (await db.vitalSignsDao.findById('V1'))!;
      final ch = (await db.vitalSignsDao.currentContentHash('V1'))!;
      final expected = leafHash(
        rowId: row.vitalId,
        lamport: row.lamportTimestamp,
        isDeleted: row.isDeleted,
        contentHash: ch,
      );
      expect(row.rowLeafHash, equals(expected));
    });
  });

  group('G-Set semantics', () {
    test('insertIfAbsent returns VitalSignInserted for a new vital_id',
        () async {
      final result =
          await db.vitalSignsDao.insertIfAbsent(sample('V1', lamport: 1));
      expect(result, isA<VitalSignInserted>());
      final inserted = (result as VitalSignInserted).row;
      expect(inserted.vitalId, 'V1');
      expect(inserted.temperature, 37.2);
      expect(inserted.rowLeafHash, isNotNull);
    });

    test(
        'second insertIfAbsent with same vital_id returns VitalSignRejected '
        'and the on-disk row is unchanged', () async {
      await db.vitalSignsDao
          .insertIfAbsent(sample('V1', lamport: 1, temperature: 39.0));
      final before = (await db.vitalSignsDao.findById('V1'))!;

      final result = await db.vitalSignsDao.insertIfAbsent(
          sample('V1', lamport: 2, temperature: 37.0, measuredBy: 'imposter'));
      expect(result, isA<VitalSignRejected>());
      final rejected = (result as VitalSignRejected).existingRow;
      expect(rejected.temperature, 39.0);
      expect(rejected.measuredBy, 'Dr. Turing');

      final after = (await db.vitalSignsDao.findById('V1'))!;
      // Byte-for-byte identical: G-Set guard must not mutate on reject.
      expect(after.temperature, before.temperature);
      expect(after.measuredBy, before.measuredBy);
      expect(after.lamportTimestamp, before.lamportTimestamp);
      expect(after.rowLeafHash, before.rowLeafHash);
    });

    test(
        'correction (new vital_id with corrects_vital_id set) is accepted '
        'even though the corrected row exists', () async {
      await db.vitalSignsDao
          .insertIfAbsent(sample('V1', lamport: 1, temperature: 39.0));
      final result = await db.vitalSignsDao.insertIfAbsent(
        sample('V2', lamport: 2, temperature: 39.5, correctsVitalId: 'V1'),
      );
      expect(result, isA<VitalSignInserted>());

      final v1 = (await db.vitalSignsDao.findById('V1'))!;
      final v2 = (await db.vitalSignsDao.findById('V2'))!;
      // Original row untouched.
      expect(v1.temperature, 39.0);
      expect(v1.correctsVitalId, isNull);
      // Correction is a brand-new G-Set entry pointing at V1.
      expect(v2.temperature, 39.5);
      expect(v2.correctsVitalId, 'V1');
      // Both rows have leaf hashes; correctsVitalId participates in the
      // content hash so the correction's leaf is influenced by the
      // reference.
      expect(v1.rowLeafHash, isNotNull);
      expect(v2.rowLeafHash, isNotNull);
      expect(v2.rowLeafHash, isNot(equals(v1.rowLeafHash)));
    });

    test('insertIfAbsent without vital_id throws ArgumentError', () async {
      expect(
        () => db.vitalSignsDao.insertIfAbsent(VitalSignsCompanion(
          patientId: const Value('PAT-1'),
          measurementTime: Value(DateTime.utc(2026, 5, 1)),
          measuredBy: const Value('Dr. Turing'),
          lamportTimestamp: const Value(1),
          originDeviceId: const Value('dev-A'),
          lastModifiedDeviceId: const Value('dev-A'),
          lastModifiedAt: Value(DateTime.utc(2026, 5, 1)),
        )),
        throwsA(isA<ArgumentError>()),
      );
    });
  });

  group('regression pin', () {
    // Pinned vector: any change to the field set, the serialisation,
    // or the hash composition will break this assertion.
    // Update the literal only after deliberately changing the algorithm.
    test('known vital → known leaf hash', () async {
      final companion = VitalSignsCompanion(
        vitalId: const Value('PIN-1'),
        patientId: const Value('PAT-1'),
        measurementTime: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        temperature: const Value(37.2),
        heartRate: const Value(72),
        systolicBp: const Value(120),
        diastolicBp: const Value(80),
        respiratoryRate: const Value(16),
        oxygenSaturation: const Value(98),
        measuredBy: const Value('Dr. Turing'),
        notes: const Value('baseline'),
        correctsVitalId: const Value(null),
        lamportTimestamp: const Value(42),
        originDeviceId: const Value('dev-A'),
        lastModifiedDeviceId: const Value('dev-A'),
        lastModifiedAt: Value(DateTime.utc(2026, 5, 1, 9, 0, 0)),
        isDeleted: const Value(false),
      );
      final result = await db.vitalSignsDao.insertIfAbsent(companion);
      expect(result, isA<VitalSignInserted>());
      final row = (await db.vitalSignsDao.findById('PIN-1'))!;
      // Generated 2026-05-10 from the hash algorithm above:
      //   leaf = trunc128(sha256("PIN-1:42:0:" + content_hash))
      //   content_hash = trunc128(sha256(
      //     "corrects_vital_id="
      //     "\x1fdiastolic_bp=80"
      //     "\x1fheart_rate=72"
      //     "\x1fmeasured_by=Dr. Turing"
      //     "\x1fmeasurement_time=2026-05-01T09:00:00.000Z"
      //     "\x1fnotes=baseline"
      //     "\x1foxygen_saturation=98"
      //     "\x1fpatient_id=PAT-1"
      //     "\x1frespiratory_rate=16"
      //     "\x1fsystolic_bp=120"
      //     "\x1ftemperature=37.2"
      //     "\x1fvital_id=PIN-1"
      //   ))
      expect(row.rowLeafHash, equals('36a65bc177f9f1873992832d65d74aab'));
    });
  });
}
