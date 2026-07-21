import 'package:drift/drift.dart';
import 'package:hms_offline/features/sync/row_digest.dart';

import '../app_database.dart';
import '../tables/medical_records_table.dart';

part 'medical_records_dao.g.dart';

@DriftAccessor(tables: [MedicalRecords])
class MedicalRecordsDao extends DatabaseAccessor<AppDatabase>
    with _$MedicalRecordsDaoMixin {
  MedicalRecordsDao(super.db);

  Stream<List<MedicalRecord>> watchByPatient(String patientId) =>
      (select(medicalRecords)
            ..where((t) =>
                t.patientId.equals(patientId) & t.isDeleted.equals(false))
            ..orderBy([(t) => OrderingTerm.desc(t.recordDate)]))
          .watch();

  Stream<List<MedicalRecord>> watchActiveByType(
          String patientId, String type) =>
      (select(medicalRecords)
            ..where((t) =>
                t.patientId.equals(patientId) &
                t.recordType.equals(type) &
                t.isDeleted.equals(false) &
                t.status.equals('active')))
          .watch();

  Future<MedicalRecord?> findById(String id) =>
      (select(medicalRecords)..where((t) => t.recordId.equals(id)))
          .getSingleOrNull();

  // ---------------------------------------------------------------------------
  // row_leaf_hash recomputation for medical-record Merkle leaves.
  //
  // Mirrors the patients DAO: every mutation funnels through one of
  // the methods below and recomputes `row_leaf_hash` inside the same
  // transaction that performs the write, so the Merkle build in Phase C can
  // read the column directly without re-hashing.
  //
  // What goes INTO the content hash:
  //   patient_id, record_date, record_type, record_data, recorded_by,
  //   recorded_by_role, severity, status.
  //
  // What is EXCLUDED (sync metadata or computed columns):
  //   record_id            — included separately in the leaf hash, not the
  //                          content hash.
  //   lamport_timestamp,
  //   is_deleted           — included separately in the leaf hash so the
  //                          tombstone flip changes the leaf without
  //                          re-hashing content.
  //   origin_device_id,
  //   last_modified_device_id,
  //   last_modified_at     — sync metadata.
  //   parent_lamport,
  //   parent_row_hash      — write-time pointers to the editor's parent
  //                          version; not part of current state.
  //   row_leaf_hash        — circular.
  //   conflict_pending     — denormalised cache indicating whether unresolved
  //                          conflict_branches exist for this row; excluded so
  //                          cache reconciliation cannot change the leaf hash.
  //
  // Serialisation rules (same as patients DAO — must match `row_digest.dart`
  // byte-for-byte):
  //   - DateTime → UTC via [DateTime.toUtc] then [DateTime.toIso8601String]
  //     (Drift's int-seconds round-trip would otherwise drop `isUtc`).
  //   - Bools render as `true`/`false`.
  //   - Numbers use Dart's `toString()`.
  //   - SQL NULL passes through as Dart `null`; [contentHash] renders it as
  //     the empty string.
  // ---------------------------------------------------------------------------

  /// Build the `{column_name: serialised_value}` map for the content hash.
  /// Pulls each field from the companion when present, otherwise from the
  /// existing row, so partial-update callers (e.g. `softDelete`) still
  /// produce a hash over the row's current content.
  Map<String, String?> _contentFields(
      MedicalRecordsCompanion c, MedicalRecord? existing) {
    String? str(Value<String?> v, String? fallback) =>
        v.present ? v.value : fallback;
    String strNonNull(Value<String> v, String fallback) =>
        v.present ? v.value : fallback;
    // Drift's default storage codec for DateTime is integer **seconds**
    // since epoch, so a row round-tripped through storage loses both
    // milliseconds and microseconds. Normalise to second precision here
    // so the leaf hash computed pre-write matches the value derived
    // from a fetched row.
    String date(Value<DateTime> v, DateTime fallback) {
      final raw = v.present ? v.value : fallback;
      final seconds = DateTime.fromMillisecondsSinceEpoch(
        (raw.millisecondsSinceEpoch ~/ 1000) * 1000,
        isUtc: true,
      );
      return seconds.toIso8601String();
    }

    return <String, String?>{
      'patient_id': strNonNull(c.patientId, existing?.patientId ?? ''),
      'record_date':
          date(c.recordDate, existing?.recordDate ?? DateTime.utc(1970)),
      'record_type': strNonNull(c.recordType, existing?.recordType ?? ''),
      'record_data': strNonNull(c.recordData, existing?.recordData ?? ''),
      'recorded_by': strNonNull(c.recordedBy, existing?.recordedBy ?? ''),
      'recorded_by_role':
          strNonNull(c.recordedByRole, existing?.recordedByRole ?? ''),
      'severity': str(c.severity, existing?.severity),
      'status': strNonNull(c.status, existing?.status ?? ''),
    };
  }

  /// Resolve the row id, lamport and is_deleted that will live on disk
  /// after the write, then compute leaf hash from those plus the content
  /// hash. Callers must invoke this inside the same transaction that
  /// performs the actual mutation so the cached value cannot drift.
  String _leafFor(MedicalRecordsCompanion c, MedicalRecord? existing) {
    final rowId =
        c.recordId.present ? c.recordId.value : (existing?.recordId ?? '');
    final lamport = c.lamportTimestamp.present
        ? c.lamportTimestamp.value
        : (existing?.lamportTimestamp ?? 0);
    final isDeleted = c.isDeleted.present
        ? c.isDeleted.value
        : (existing?.isDeleted ?? false);
    final ch = contentHash(_contentFields(c, existing));
    return leafHash(
      rowId: rowId,
      lamport: lamport,
      isDeleted: isDeleted,
      contentHash: ch,
    );
  }

  /// Content-only hash of the row currently on disk, in the same
  /// serialisation the leaf hash uses. The next write of this row must
  /// carry this string in its `parent_row_hash` column so the conflict
  /// detector can reason about lineage. Returns null when no row exists.
  Future<String?> currentContentHash(String id) async {
    final row = await findById(id);
    if (row == null) return null;
    return contentHash(_contentFields(const MedicalRecordsCompanion(), row));
  }

  Future<void> upsert(MedicalRecordsCompanion companion) async {
    if (!companion.recordId.present) {
      throw ArgumentError('recordId is required for upsert');
    }
    await transaction(() async {
      final id = companion.recordId.value;
      final existing = await (select(medicalRecords)
            ..where((t) => t.recordId.equals(id)))
          .getSingleOrNull();
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await into(medicalRecords).insertOnConflictUpdate(withHash);
    });
  }

  Future<void> updateFields(MedicalRecordsCompanion companion) async {
    if (!companion.recordId.present) {
      throw ArgumentError('recordId is required for updateFields');
    }
    await transaction(() async {
      final id = companion.recordId.value;
      final existing = await (select(medicalRecords)
            ..where((t) => t.recordId.equals(id)))
          .getSingleOrNull();
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await (update(medicalRecords)..where((t) => t.recordId.equals(id)))
          .write(withHash);
    });
  }

  Future<void> softDelete(
    String id, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  }) async {
    await transaction(() async {
      final existing = await (select(medicalRecords)
            ..where((t) => t.recordId.equals(id)))
          .getSingleOrNull();
      final companion = MedicalRecordsCompanion(
        recordId: Value(id),
        isDeleted: const Value(true),
        lastModifiedAt: Value(lastModifiedAt),
        lamportTimestamp: Value(lamportTimestamp),
        lastModifiedDeviceId: Value(lastModifiedDeviceId),
      );
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await (update(medicalRecords)..where((t) => t.recordId.equals(id)))
          .write(withHash);
    });
  }

  /// Toggle the denormalised `conflict_pending` flag for a single
  /// medical-record row. See [PatientsDao.setConflictPending] for
  /// the rationale; this is the matching helper for the
  /// `medical_records` table.
  ///
  /// Does NOT recompute `row_leaf_hash`: `conflict_pending` is
  /// excluded from the content hash because it is cached sync metadata, and
  /// no leaf-hash input changes here, so the cached value stays valid.
  Future<void> setConflictPending(String id, bool value) async {
    await (update(medicalRecords)..where((t) => t.recordId.equals(id))).write(
      MedicalRecordsCompanion(conflictPending: Value(value)),
    );
  }

  Future<List<MedicalRecord>> getModifiedAfter(DateTime since) =>
      (select(medicalRecords)
            ..where((t) => t.lastModifiedAt.isBiggerOrEqualValue(since)))
          .get();

  Future<List<MedicalRecord>> getModifiedAfterLamport(int lamport) =>
      (select(medicalRecords)
            ..where((t) => t.lamportTimestamp.isBiggerThanValue(lamport)))
          .get();

  /// Highest `lamportTimestamp` across all rows (tombstones included), or 0
  /// when empty. Seeds the device Lamport clock on boot so it can never
  /// restart below a value already durable on a row.
  Future<int> maxLamport() async {
    final m = medicalRecords.lamportTimestamp.max();
    final row =
        await (selectOnly(medicalRecords)..addColumns([m])).getSingleOrNull();
    return row?.read(m) ?? 0;
  }

  /// SHA-256 digest of the convergence-relevant state of every row.
  /// See [PatientsDao.digest] for semantics and rationale.
  Future<String> digest() async {
    return transaction(() async {
      final rows = await (selectOnly(medicalRecords)
            ..addColumns([
              medicalRecords.recordId,
              medicalRecords.lamportTimestamp,
              medicalRecords.isDeleted,
            ]))
          .get();
      final digestRows = rows.map((row) => DigestRow(
            id: row.read(medicalRecords.recordId)!,
            lamport: row.read(medicalRecords.lamportTimestamp)!,
            isDeleted: row.read(medicalRecords.isDeleted)!,
          ));
      return computeRowDigest(digestRows);
    });
  }
}
