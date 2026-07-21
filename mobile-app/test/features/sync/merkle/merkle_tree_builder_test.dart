import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/row_digest.dart' as row_digest;

/// Seed a patient with an explicit `row_leaf_hash`. The DAO's normal
/// upsert path overwrites the hash, so we bypass it here and insert via
/// the table builder directly — matches how Phase A's seeders work.
Future<void> _seedPatient(
  AppDatabase db, {
  required String id,
  required int lamport,
  required bool isDeleted,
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
          isDeleted: Value(isDeleted),
          rowLeafHash: Value(leafHash),
        ),
      );
}

Future<void> _seedRecord(
  AppDatabase db, {
  required String id,
  required String patientId,
  required int lamport,
  String? leafHash,
}) async {
  await db.into(db.medicalRecords).insert(
        MedicalRecordsCompanion.insert(
          recordId: id,
          patientId: patientId,
          recordDate: DateTime.utc(2026, 5, 1),
          recordType: 'note',
          recordData: 'data-$id',
          recordedBy: 'staff-1',
          recordedByRole: 'doctor',
          status: 'active',
          lamportTimestamp: lamport,
          originDeviceId: 'phA',
          lastModifiedDeviceId: 'phA',
          lastModifiedAt: DateTime.utc(2026, 5, 1),
          rowLeafHash: Value(leafHash),
        ),
      );
}

Future<void> _seedVital(
  AppDatabase db, {
  required String id,
  required String patientId,
  required int lamport,
  String? leafHash,
}) async {
  await db.into(db.vitalSigns).insert(
        VitalSignsCompanion.insert(
          vitalId: id,
          patientId: patientId,
          measurementTime: DateTime.utc(2026, 5, 1),
          measuredBy: 'staff-1',
          lamportTimestamp: lamport,
          originDeviceId: 'phA',
          lastModifiedDeviceId: 'phA',
          lastModifiedAt: DateTime.utc(2026, 5, 1),
          rowLeafHash: Value(leafHash),
        ),
      );
}

void main() {
  late AppDatabase db;

  setUp(() => db = AppDatabase.forTesting(NativeDatabase.memory()));
  tearDown(() async => db.close());

  group('MerkleTreeBuilder.buildForPatients', () {
    test('empty table → empty tree', () async {
      final tree = await MerkleTreeBuilder(db).buildForPatients();
      expect(tree.leafCount, 0);
      expect(tree.root, '');
    });

    test('single row → single-leaf tree from cached hash', () async {
      final h = 'aa' * 16;
      await _seedPatient(db, id: 'P1', lamport: 1, isDeleted: false, leafHash: h);
      final builder = MerkleTreeBuilder(db);
      final tree = await builder.buildForPatients();
      expect(tree.leafCount, 1);
      expect(tree.root, h);
      expect(builder.lastStats?.leavesFromCache, 1);
      expect(builder.lastStats?.leavesRecomputed, 0);
    });

    test('rows are sorted by primary key (insertion order does not matter)',
        () async {
      final ha = 'aa' * 16;
      final hb = 'bb' * 16;
      final hc = 'cc' * 16;
      await _seedPatient(db, id: 'P3', lamport: 3, isDeleted: false, leafHash: hc);
      await _seedPatient(db, id: 'P1', lamport: 1, isDeleted: false, leafHash: ha);
      await _seedPatient(db, id: 'P2', lamport: 2, isDeleted: false, leafHash: hb);
      final tree = await MerkleTreeBuilder(db).buildForPatients();
      expect(tree.leaves.map((l) => l.rowId).toList(), ['P1', 'P2', 'P3']);
      expect(tree.leaves.map((l) => l.leafHash).toList(), [ha, hb, hc]);
    });

    test('build is deterministic — repeated builds give identical trees',
        () async {
      final ha = 'aa' * 16;
      final hb = 'bb' * 16;
      await _seedPatient(db, id: 'P1', lamport: 1, isDeleted: false, leafHash: ha);
      await _seedPatient(db, id: 'P2', lamport: 2, isDeleted: false, leafHash: hb);
      final builder = MerkleTreeBuilder(db);
      final t1 = await builder.buildForPatients();
      final t2 = await builder.buildForPatients();
      expect(t1.root, t2.root);
      expect(t1.leaves.map((l) => l.leafHash).toList(),
          t2.leaves.map((l) => l.leafHash).toList());
    });

    test('10 rows → height = ceil(log2(10)) = 4, all from cache', () async {
      for (var i = 0; i < 10; i++) {
        await _seedPatient(
          db,
          id: 'P${i.toString().padLeft(2, "0")}',
          lamport: i,
          isDeleted: false,
          leafHash: i.toRadixString(16).padLeft(2, '0') * 16,
        );
      }
      final builder = MerkleTreeBuilder(db);
      final tree = await builder.buildForPatients();
      expect(tree.leafCount, 10);
      expect(tree.height, 4);
      expect(builder.lastStats?.leavesFromCache, 10);
      expect(builder.lastStats?.leavesRecomputed, 0);
    });

    test('null row_leaf_hash → recomputed inline, warning emitted', () async {
      // Seed with leafHash=null; the builder must recompute via the DAO.
      await _seedPatient(db,
          id: 'P1', lamport: 7, isDeleted: false, leafHash: null);
      final warnings = <String>[];
      final prev = debugPrint;
      debugPrint = (String? msg, {int? wrapWidth}) {
        if (msg != null) warnings.add(msg);
      };
      try {
        final builder = MerkleTreeBuilder(db);
        final tree = await builder.buildForPatients();
        expect(tree.leafCount, 1);
        expect(builder.lastStats?.leavesFromCache, 0);
        expect(builder.lastStats?.leavesRecomputed, 1);
        // Recomputed hash should match what `row_digest.leafHash` would
        // compute against the seeded content. The DAO sees a row with
        // firstName='FP1', lastName='LP1' etc. We don't pin the exact
        // value here — it's an implementation detail of the DAO's
        // content-hash field set. We do check it's a 32-char hex
        // string (the wire-format invariant).
        expect(tree.leaves.first.leafHash.length, 32);
        expect(
          warnings.any((w) =>
              w.contains('patients') && w.contains('row_leaf_hash')),
          isTrue,
        );
      } finally {
        debugPrint = prev;
      }
    });
  });

  group('MerkleTreeBuilder.buildForMedicalRecords / buildForVitalSigns', () {
    test('medical_records empty → empty tree', () async {
      final tree = await MerkleTreeBuilder(db).buildForMedicalRecords();
      expect(tree.leafCount, 0);
      expect(tree.root, '');
    });

    test('vital_signs empty → empty tree', () async {
      final tree = await MerkleTreeBuilder(db).buildForVitalSigns();
      expect(tree.leafCount, 0);
      expect(tree.root, '');
    });

    test('cross-table: each table builds independently', () async {
      final hp = 'aa' * 16;
      final hr = 'bb' * 16;
      final hv = 'cc' * 16;
      await _seedPatient(db,
          id: 'P1', lamport: 1, isDeleted: false, leafHash: hp);
      await _seedRecord(db,
          id: 'R1', patientId: 'P1', lamport: 1, leafHash: hr);
      await _seedVital(db,
          id: 'V1', patientId: 'P1', lamport: 1, leafHash: hv);

      final builder = MerkleTreeBuilder(db);
      final pt = await builder.buildForPatients();
      final mr = await builder.buildForMedicalRecords();
      final vs = await builder.buildForVitalSigns();
      expect(pt.root, hp);
      expect(mr.root, hr);
      expect(vs.root, hv);
    });

    test('buildFromTable dispatches by canonical table name', () async {
      await _seedPatient(db,
          id: 'P1', lamport: 1, isDeleted: false, leafHash: 'aa' * 16);
      final builder = MerkleTreeBuilder(db);
      final t = await builder.buildFromTable('patients');
      expect(t.leafCount, 1);
      expect(() => builder.buildFromTable('unknown'), throwsArgumentError);
    });
  });

  // Sanity: the recompute path produces *exactly* the hash that
  // `row_digest.leafHash` would for the same row content. Locks in the
  // invariant that a builder-recomputed leaf matches a DAO-cached leaf
  // byte-for-byte, so a partial migration produces a coherent tree.
  test(
      'recompute path matches what row_digest.leafHash would produce '
      'against the same row',
      () async {
    // Seed two patients with identical content: one with the DAO-style
    // leaf cached, one with a null cache that forces recompute.
    final builder = MerkleTreeBuilder(db);
    // Compute the expected leaf using the DAO content map (which is
    // private), so we do it through the DAO's `currentContentHash`:
    // seed once with null, build, capture the leaf, compare.
    await _seedPatient(db,
        id: 'P1', lamport: 5, isDeleted: false, leafHash: null);
    final tree = await builder.buildForPatients();
    final recomputed = tree.leaves.single.leafHash;
    // Now compute it a second time via the same code path — must match.
    final p1content = await db.patientsDao.currentContentHash('P1');
    final expected = row_digest.leafHash(
      rowId: 'P1',
      lamport: 5,
      isDeleted: false,
      contentHash: p1content!,
    );
    expect(recomputed, expected);
  });
}
