import 'package:drift/drift.dart';
import 'package:hms_offline/features/sync/row_digest.dart';

import '../app_database.dart';
import '../tables/vital_signs_table.dart';

part 'vital_signs_dao.g.dart';

/// Result of an attempted vital-signs insert via [VitalSignsDao.insertIfAbsent].
///
/// Vital signs are a G-Set: each `vital_id` may be written
/// exactly once. Any incoming sync write that targets an existing
/// `vital_id` is silently rejected — the existing row is the authoritative
/// version, and "edits" must be modelled as a brand-new row whose
/// [VitalSigns.correctsVitalId] points at the superseded measurement.
///
/// [VitalSignInserted] carries the row as persisted (with `row_leaf_hash`
/// populated). [VitalSignRejected] carries the existing on-disk row so
/// callers can decide whether to surface a diagnostic — the data itself
/// is not modified.
sealed class VitalSignWriteResult {
  const VitalSignWriteResult();

  /// Named constructor for a successful insert.
  const factory VitalSignWriteResult.inserted(VitalSign row) =
      VitalSignInserted;

  /// Named constructor for a rejected duplicate.
  const factory VitalSignWriteResult.rejected(VitalSign existing) =
      VitalSignRejected;
}

class VitalSignInserted extends VitalSignWriteResult {
  final VitalSign row;
  const VitalSignInserted(this.row);
}

class VitalSignRejected extends VitalSignWriteResult {
  final VitalSign existingRow;
  const VitalSignRejected(this.existingRow);
}

@DriftAccessor(tables: [VitalSigns])
class VitalSignsDao extends DatabaseAccessor<AppDatabase>
    with _$VitalSignsDaoMixin {
  VitalSignsDao(super.db);

  Stream<List<VitalSign>> watchByPatient(String patientId) =>
      (select(vitalSigns)
            ..where((t) =>
                t.patientId.equals(patientId) & t.isDeleted.equals(false))
            ..orderBy([(t) => OrderingTerm.desc(t.measurementTime)]))
          .watch();

  Future<List<VitalSign>> getLastN(String patientId, int n) =>
      (select(vitalSigns)
            ..where((t) =>
                t.patientId.equals(patientId) & t.isDeleted.equals(false))
            ..orderBy([(t) => OrderingTerm.desc(t.measurementTime)])
            ..limit(n))
          .get();

  Future<VitalSign?> findById(String id) =>
      (select(vitalSigns)..where((t) => t.vitalId.equals(id)))
          .getSingleOrNull();

  // ---------------------------------------------------------------------------
  // row_leaf_hash recomputation for vital-sign Merkle leaves.
  //
  // Mirrors the patient and medical-record DAOs: every
  // mutation funnels through one of the methods below and recomputes
  // `row_leaf_hash` inside the same transaction that performs the write,
  // so the Merkle build in Phase C reads a coherent cached value with no
  // rebuild.
  //
  // What goes INTO the content hash:
  //   vital_id, patient_id, measurement_time, temperature, heart_rate,
  //   systolic_bp, diastolic_bp, respiratory_rate, oxygen_saturation,
  //   measured_by, notes, corrects_vital_id.
  //
  // What is EXCLUDED (sync metadata or computed columns):
  //   lamport_timestamp,
  //   is_deleted           — included separately in the leaf hash so the
  //                          tombstone flip changes the leaf without
  //                          re-hashing content.
  //   origin_device_id,
  //   last_modified_device_id,
  //   last_modified_at     — sync metadata.
  //   row_leaf_hash        — circular.
  // Note: vital_signs has no `parent_*` or `conflict_pending` columns
  // because it is a G-Set — rows are immutable, so parent
  // pointers and the pending-conflict flag don't apply.
  //
  // Serialisation rules (same as patients / medical_records — must match
  // `row_digest.dart` byte-for-byte):
  //   - DateTime → UTC via [DateTime.toUtc] then [DateTime.toIso8601String].
  //   - Bools render as `true`/`false`.
  //   - Numbers use Dart's `toString()`.
  //   - SQL NULL passes through as Dart `null`; [contentHash] renders it
  //     as the empty string.
  //
  // Soft-delete: vitals are immutable as *content*
  // (G-Set forbids edits), but the `is_deleted` column survived from the
  // pre-conflict-resilience schema and we keep it as a one-way tombstone
  // for clinical-correction workflows (e.g. a clinician realises a
  // measurement was recorded under the wrong patient and retracts it).
  // The transition is one-way, doesn't violate G-Set semantics, and
  // recomputes the leaf hash because `is_deleted` is part of the leaf
  // (not the content) hash. Corrections via [correctsVitalId] are the
  // *preferred* path; soft-delete remains for outright retraction.
  // ---------------------------------------------------------------------------

  /// Build the `{column_name: serialised_value}` map for the content hash.
  /// Pulls each field from the companion when present, otherwise from the
  /// existing row, so partial-update callers (e.g. `softDelete`) still
  /// produce a hash over the row's current content. `vital_id` is included
  /// in the content hash (every column the DAO chose to hash is
  /// in the content map) *and* separately as the leaf's `row_id`; this
  /// double-counting is deliberate and part of the cross-device hash contract.
  Map<String, String?> _contentFields(
      VitalSignsCompanion c, VitalSign? existing) {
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

    String? numOrNull<T extends num>(Value<T?> v, T? fallback) {
      final resolved = v.present ? v.value : fallback;
      return resolved?.toString();
    }

    return <String, String?>{
      'vital_id': strNonNull(c.vitalId, existing?.vitalId ?? ''),
      'patient_id': strNonNull(c.patientId, existing?.patientId ?? ''),
      'measurement_time': date(
          c.measurementTime, existing?.measurementTime ?? DateTime.utc(1970)),
      'temperature': numOrNull<double>(c.temperature, existing?.temperature),
      'heart_rate': numOrNull<int>(c.heartRate, existing?.heartRate),
      'systolic_bp': numOrNull<int>(c.systolicBp, existing?.systolicBp),
      'diastolic_bp': numOrNull<int>(c.diastolicBp, existing?.diastolicBp),
      'respiratory_rate':
          numOrNull<int>(c.respiratoryRate, existing?.respiratoryRate),
      'oxygen_saturation':
          numOrNull<int>(c.oxygenSaturation, existing?.oxygenSaturation),
      'measured_by': strNonNull(c.measuredBy, existing?.measuredBy ?? ''),
      'notes': str(c.notes, existing?.notes),
      'corrects_vital_id': str(c.correctsVitalId, existing?.correctsVitalId),
    };
  }

  /// Resolve the row id, lamport and is_deleted that will live on disk
  /// after the write, then compute leaf hash from those plus the content
  /// hash. Callers must invoke this inside the same transaction that
  /// performs the actual mutation so the cached value cannot drift.
  String _leafFor(VitalSignsCompanion c, VitalSign? existing) {
    final rowId =
        c.vitalId.present ? c.vitalId.value : (existing?.vitalId ?? '');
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
  /// serialisation the leaf hash uses. Returns null when no row exists.
  Future<String?> currentContentHash(String id) async {
    final row = await findById(id);
    if (row == null) return null;
    return contentHash(_contentFields(const VitalSignsCompanion(), row));
  }

  /// G-Set insert primitive.
  ///
  /// Vital signs are append-only: an incoming sync write whose
  /// `vital_id` is already in the local store must be rejected without
  /// modifying anything. Returns a [VitalSignInserted] (carrying the
  /// freshly persisted row) on success, or a [VitalSignRejected]
  /// (carrying the on-disk row, unchanged) when the id is already known.
  ///
  /// Corrections — a *different* vital_id whose `corrects_vital_id`
  /// points at an existing row — are accepted as brand-new G-Set
  /// entries; the superseded row is not touched. The G-Set guard only
  /// fires on a direct collision of `vital_id`.
  ///
  /// Computes `row_leaf_hash` transactionally inside the same
  /// transaction that checks for existence and performs the insert, so
  /// a concurrent writer cannot observe a half-written row.
  Future<VitalSignWriteResult> insertIfAbsent(
      VitalSignsCompanion companion) async {
    if (!companion.vitalId.present) {
      throw ArgumentError('vitalId is required for insertIfAbsent');
    }
    return transaction(() async {
      final id = companion.vitalId.value;
      final existing = await (select(vitalSigns)
            ..where((t) => t.vitalId.equals(id)))
          .getSingleOrNull();
      if (existing != null) {
        return VitalSignWriteResult.rejected(existing);
      }
      final withHash = companion.copyWith(
        rowLeafHash: Value(_leafFor(companion, null)),
      );
      await into(vitalSigns).insert(withHash);
      final inserted = (await (select(vitalSigns)
            ..where((t) => t.vitalId.equals(id)))
          .getSingle());
      return VitalSignWriteResult.inserted(inserted);
    });
  }

  /// LEGACY: insert-or-update by primary key.
  ///
  /// Do not use from the sync path — vitals are G-Set, use
  /// [insertIfAbsent]. Retained because (a) the existing local-write
  /// path on this device goes through [VitalSignRepositoryImpl.create]
  /// which still calls `upsert`, and (b) some test fixtures rely on it
  /// to seed rows. The sync path uses `insertIfAbsent` instead.
  ///
  /// Still recomputes `row_leaf_hash` so any consumer of the legacy
  /// method continues to keep the cached Merkle leaf hash current.
  @Deprecated(
      'Vitals are G-Set; use insertIfAbsent for sync writes. This method '
      'stays available only for local-write path / migration backfill.')
  Future<void> upsert(VitalSignsCompanion companion) async {
    if (!companion.vitalId.present) {
      throw ArgumentError('vitalId is required for upsert');
    }
    await transaction(() async {
      final id = companion.vitalId.value;
      final existing = await (select(vitalSigns)
            ..where((t) => t.vitalId.equals(id)))
          .getSingleOrNull();
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await into(vitalSigns).insertOnConflictUpdate(withHash);
    });
  }

  /// Soft-delete a vital. One-way G-Set-compatible tombstone — see the
  /// module-level comment for the rationale. Recomputes the leaf hash
  /// because `is_deleted` participates in it.
  Future<void> softDelete(
    String id, {
    required DateTime lastModifiedAt,
    required int lamportTimestamp,
    required String lastModifiedDeviceId,
  }) async {
    await transaction(() async {
      final existing = await (select(vitalSigns)
            ..where((t) => t.vitalId.equals(id)))
          .getSingleOrNull();
      final companion = VitalSignsCompanion(
        vitalId: Value(id),
        isDeleted: const Value(true),
        lastModifiedAt: Value(lastModifiedAt),
        lamportTimestamp: Value(lamportTimestamp),
        lastModifiedDeviceId: Value(lastModifiedDeviceId),
      );
      final withHash =
          companion.copyWith(rowLeafHash: Value(_leafFor(companion, existing)));
      await (update(vitalSigns)..where((t) => t.vitalId.equals(id)))
          .write(withHash);
    });
  }

  Future<List<VitalSign>> getModifiedAfter(DateTime since) =>
      (select(vitalSigns)
            ..where((t) => t.lastModifiedAt.isBiggerOrEqualValue(since)))
          .get();

  Future<List<VitalSign>> getModifiedAfterLamport(int lamport) =>
      (select(vitalSigns)
            ..where((t) => t.lamportTimestamp.isBiggerThanValue(lamport)))
          .get();

  /// Highest `lamportTimestamp` across all rows (tombstones included), or 0
  /// when empty. Seeds the device Lamport clock on boot so it can never
  /// restart below a value already durable on a row.
  Future<int> maxLamport() async {
    final m = vitalSigns.lamportTimestamp.max();
    final row =
        await (selectOnly(vitalSigns)..addColumns([m])).getSingleOrNull();
    return row?.read(m) ?? 0;
  }

  /// SHA-256 digest of the convergence-relevant state of every row.
  /// See [PatientsDao.digest] for semantics and rationale.
  Future<String> digest() async {
    return transaction(() async {
      final rows = await (selectOnly(vitalSigns)
            ..addColumns([
              vitalSigns.vitalId,
              vitalSigns.lamportTimestamp,
              vitalSigns.isDeleted,
            ]))
          .get();
      final digestRows = rows.map((row) => DigestRow(
            id: row.read(vitalSigns.vitalId)!,
            lamport: row.read(vitalSigns.lamportTimestamp)!,
            isDeleted: row.read(vitalSigns.isDeleted)!,
          ));
      return computeRowDigest(digestRows);
    });
  }
}
