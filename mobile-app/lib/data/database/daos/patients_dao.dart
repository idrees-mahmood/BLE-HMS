import 'package:drift/drift.dart';
import 'package:hms_offline/features/sync/row_digest.dart';

import '../app_database.dart';
import '../tables/patients_table.dart';

part 'patients_dao.g.dart';

@DriftAccessor(tables: [Patients])
class PatientsDao extends DatabaseAccessor<AppDatabase>
    with _$PatientsDaoMixin {
  PatientsDao(super.db);

  Stream<List<Patient>> watchAll() => (select(patients)
        ..where((t) => t.isDeleted.equals(false))
        ..orderBy([(t) => OrderingTerm.desc(t.registrationDate)]))
      .watch();

  Stream<List<Patient>> watchByWard(String ward) => (select(patients)
        ..where((t) => t.isDeleted.equals(false) & t.currentWard.equals(ward)))
      .watch();

  Future<Patient?> findById(String id) =>
      (select(patients)..where((t) => t.patientId.equals(id)))
          .getSingleOrNull();

  Future<List<Patient>> search(String query) {
    final q = '%${query.toLowerCase()}%';
    return (select(patients)
          ..where((t) =>
              t.isDeleted.equals(false) &
              (t.firstName.lower().like(q) |
                  t.lastName.lower().like(q) |
                  t.patientId.lower().like(q))))
        .get();
  }

  // ---------------------------------------------------------------------------
  // row_leaf_hash recomputation for patient Merkle leaves.
  //
  // Every mutation funnels through one of the methods below, and each one
  // recomputes `row_leaf_hash` transactionally before persisting. The Merkle
  // build in Phase C can therefore read the column directly without
  // re-hashing rows that haven't changed since the last write.
  //
  // What goes INTO the content hash (alphabetical, by the column names the
  // required so the wire form is portable across phones):
  //   admission_notes, allergies, assigned_doctor, blood_type,
  //   chronic_conditions, current_ward, date_of_birth, emergency_contact,
  //   first_name, gender, last_name, phone_number, registration_date.
  //
  // What is EXCLUDED (sync metadata or computed columns):
  //   patient_id           — included separately in the leaf hash, not the
  //                          content hash, so a row id change is observable
  //                          but not confused with a content edit.
  //   lamport_timestamp,
  //   is_deleted           — included separately in the leaf hash so the
  //                          tombstone flip changes the leaf without
  //                          re-hashing content.
  //   origin_device_id,
  //   last_modified_device_id,
  //   last_modified_at     — sync metadata; identical content authored on
  //                          two devices must agree on `content_hash`.
  //   parent_lamport,
  //   parent_row_hash      — write-time pointers to the editor's parent
  //                          version; not part of the row's
  //                          current state.
  //   row_leaf_hash        — the field we're computing; including itself
  //                          would be circular.
  //   conflict_pending     — denormalised cache indicating whether unresolved
  //                          conflict_branches exist for this row; excluded so
  //                          cache reconciliation cannot change the leaf hash or
  //                          create spurious peer mismatches.
  //
  // Serialisation rules (must match the sync layer's `parent_row_hash`
  // computation byte-for-byte — see `lib/features/sync/row_digest.dart`):
  //   - DateTime values are normalised to UTC via [DateTime.toUtc] and
  //     then rendered with [DateTime.toIso8601String]. Drift's default
  //     storage mode round-trips DateTimes through Unix seconds, which
  //     drops the `isUtc` flag — so a write companion built in UTC and
  //     a row read back from disk would otherwise serialise to different
  //     strings (with vs without the trailing `Z`) and produce different
  //     hashes for the same logical instant. Forcing UTC makes the hash
  //     invariant under that round-trip.
  //   - Booleans render as `true` / `false`.
  //   - Numbers use Dart's default `toString()`.
  //   - SQL NULL is passed through as a Dart `null` and the helper
  //     [contentHash] renders it as the empty string — `null` and `""` are
  //     therefore indistinguishable in the digest. That is acceptable for
  //     the patients table because none of the nullable columns have a
  //     meaningful difference between "absent" and "empty" in clinical use,
  //     and it keeps the wire format trivially identical across SQLite,
  //     PostgreSQL and any future backend that flattens empty strings.
  // ---------------------------------------------------------------------------

  /// Build the `{column_name: serialised_value}` map for the content hash.
  /// Pulls each field from the companion when present, otherwise from the
  /// existing row, so partial-update callers (e.g. `softDelete`) still
  /// produce a hash over the row's current content.
  Map<String, String?> _contentFields(PatientsCompanion c, Patient? existing) {
    String? str(Value<String?> v, String? fallback) =>
        v.present ? v.value : fallback;
    String? strNonNull(Value<String> v, String fallback) =>
        v.present ? v.value : fallback;
    // Drift's default storage codec for DateTime is integer **seconds**
    // since epoch, so a row round-tripped through storage loses both
    // milliseconds and microseconds. Normalise to second precision here
    // so the leaf hash computed pre-write matches the value derived
    // from a fetched row (and from a peer's wire copy reconstituted via
    // `DateTime.parse`).
    String date(Value<DateTime> v, DateTime fallback) {
      final raw = v.present ? v.value : fallback;
      final seconds = DateTime.fromMillisecondsSinceEpoch(
        (raw.millisecondsSinceEpoch ~/ 1000) * 1000,
        isUtc: true,
      );
      return seconds.toIso8601String();
    }

    return <String, String?>{
      'first_name': strNonNull(c.firstName, existing?.firstName ?? ''),
      'last_name': strNonNull(c.lastName, existing?.lastName ?? ''),
      'date_of_birth':
          date(c.dateOfBirth, existing?.dateOfBirth ?? DateTime.utc(1970)),
      'gender': strNonNull(c.gender, existing?.gender ?? ''),
      'phone_number': str(c.phoneNumber, existing?.phoneNumber),
      'emergency_contact': str(c.emergencyContact, existing?.emergencyContact),
      'blood_type': str(c.bloodType, existing?.bloodType),
      'allergies': str(c.allergies, existing?.allergies),
      'chronic_conditions':
          str(c.chronicConditions, existing?.chronicConditions),
      'admission_notes': str(c.admissionNotes, existing?.admissionNotes),
      'registration_date': date(
          c.registrationDate, existing?.registrationDate ?? DateTime.utc(1970)),
      'current_ward': str(c.currentWard, existing?.currentWard),
      'assigned_doctor': str(c.assignedDoctor, existing?.assignedDoctor),
    };
  }

  /// Resolve the row id, lamport and is_deleted that will live on disk
  /// after the write, then compute leaf hash from those plus the content
  /// hash. Callers must invoke this inside the same transaction that
  /// performs the actual mutation so the cached value cannot drift.
  String _leafFor(PatientsCompanion c, Patient? existing) {
    final rowId =
        c.patientId.present ? c.patientId.value : (existing?.patientId ?? '');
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
    return contentHash(_contentFields(const PatientsCompanion(), row));
  }

  Future<void> upsert(PatientsCompanion companion) async {
    if (!companion.patientId.present) {
      throw ArgumentError('patientId is required for upsert');
    }
    await transaction(() async {
      final id = companion.patientId.value;
      final existing = await (select(patients)
            ..where((t) => t.patientId.equals(id)))
          .getSingleOrNull();
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await into(patients).insertOnConflictUpdate(withHash);
    });
  }

  Future<void> updateFields(PatientsCompanion companion) async {
    if (!companion.patientId.present) {
      throw ArgumentError('patientId is required for updateFields');
    }
    await transaction(() async {
      final id = companion.patientId.value;
      final existing = await (select(patients)
            ..where((t) => t.patientId.equals(id)))
          .getSingleOrNull();
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await (update(patients)..where((t) => t.patientId.equals(id)))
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
      final existing = await (select(patients)
            ..where((t) => t.patientId.equals(id)))
          .getSingleOrNull();
      final companion = PatientsCompanion(
        patientId: Value(id),
        isDeleted: const Value(true),
        lastModifiedAt: Value(lastModifiedAt),
        lamportTimestamp: Value(lamportTimestamp),
        lastModifiedDeviceId: Value(lastModifiedDeviceId),
      );
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await (update(patients)..where((t) => t.patientId.equals(id)))
          .write(withHash);
    });
  }

  /// Toggle the denormalised `conflict_pending` flag for a single
  /// patient row. Called by `ConflictQueueService` inside the same
  /// transaction that inserts/clears `conflict_branches` rows so the
  /// flag never drifts from the actual branch state. No-op if the
  /// row doesn't exist (resolution path handles deletes elsewhere).
  ///
  /// Does NOT recompute `row_leaf_hash`: `conflict_pending` is
  /// excluded from the content hash because it is cached sync metadata, and
  /// no leaf-hash input changes here, so the cached value stays valid.
  Future<void> setConflictPending(String id, bool value) async {
    await (update(patients)..where((t) => t.patientId.equals(id))).write(
      PatientsCompanion(conflictPending: Value(value)),
    );
  }

  Future<List<Patient>> getModifiedAfter(DateTime since) => (select(patients)
        ..where((t) => t.lastModifiedAt.isBiggerOrEqualValue(since)))
      .get();

  Future<List<Patient>> getModifiedAfterLamport(int lamport) =>
      (select(patients)
            ..where((t) => t.lamportTimestamp.isBiggerThanValue(lamport)))
          .get();

  /// Highest `lamportTimestamp` across all rows (tombstones included), or 0
  /// when empty. Seeds the device Lamport clock on boot so it can never
  /// restart below a value already durable on a row.
  Future<int> maxLamport() async {
    final m = patients.lamportTimestamp.max();
    final row = await (selectOnly(patients)..addColumns([m])).getSingleOrNull();
    return row?.read(m) ?? 0;
  }

  /// SHA-256 digest of the convergence-relevant state of every row.
  ///
  /// Reads `(patientId, lamportTimestamp, isDeleted)` for every row
  /// in a single transaction so the snapshot is internally
  /// consistent. See `lib/features/sync/row_digest.dart` for the
  /// serialisation format and the rationale for which fields
  /// participate in the hash.
  Future<String> digest() async {
    return transaction(() async {
      final rows = await (selectOnly(patients)
            ..addColumns([
              patients.patientId,
              patients.lamportTimestamp,
              patients.isDeleted,
            ]))
          .get();
      final digestRows = rows.map((row) => DigestRow(
            id: row.read(patients.patientId)!,
            lamport: row.read(patients.lamportTimestamp)!,
            isDeleted: row.read(patients.isDeleted)!,
          ));
      return computeRowDigest(digestRows);
    });
  }
}
