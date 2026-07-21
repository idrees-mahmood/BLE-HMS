import 'package:drift/drift.dart';

import 'patients_table.dart';

@DataClassName('VitalSign')
class VitalSigns extends Table {
  TextColumn get vitalId => text()();
  TextColumn get patientId => text().references(Patients, #patientId)();
  DateTimeColumn get measurementTime => dateTime()();
  RealColumn get temperature => real().nullable()();
  IntColumn get heartRate => integer().nullable()();
  IntColumn get systolicBp => integer().nullable()();
  IntColumn get diastolicBp => integer().nullable()();
  IntColumn get respiratoryRate => integer().nullable()();
  IntColumn get oxygenSaturation => integer().nullable()();
  TextColumn get measuredBy => text()();
  TextColumn get notes => text().nullable()();
  IntColumn get lamportTimestamp => integer()();
  TextColumn get originDeviceId => text()();
  TextColumn get lastModifiedDeviceId => text()();
  DateTimeColumn get lastModifiedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  // Conflict-resilience additions. Vital signs are a G-Set: rows are
  // immutable once written, so there is no `parent_*`
  // pair and no `conflict_pending` flag. Corrections are modelled as
  // *new* rows that reference the superseded row via [correctsVitalId].
  /// Cached Merkle leaf hash — `sha128(id:lamport:isDeleted:content_hash)`.
  /// Recomputed transactionally by the DAO on every insert. NULL means
  /// "not yet computed" (for example, a migrated schema-v5 row).
  /// `MerkleTreeBuilder` recomputes null hashes inline in memory without
  /// persisting them; non-NULL values must be exactly 32 hex chars.
  TextColumn get rowLeafHash =>
      text().withLength(min: 32, max: 32).nullable()();

  /// G-Set correction reference. NULL for original measurements; set
  /// to an existing `vital_id` when this row supersedes that earlier
  /// (presumed-erroneous) measurement. Self-referential FK. G-Set write
  /// rejection (incoming write on existing
  /// vitalId) is enforced by the DAO insert path; this column is data
  /// infrastructure only.
  TextColumn get correctsVitalId =>
      text().nullable().references(VitalSigns, #vitalId)();

  /// Local wall-clock when THIS device first persisted the row via an
  /// inbound sync (null = the row was created locally here, never received).
  /// Device-LOCAL and immutable after first arrival — stamped only on the
  /// sync G-Set insert path, never on local create. Excluded from every
  /// content/leaf hash (it differs per device, so hashing it would
  /// manufacture divergence). Surfaced in the UI as "synced here" so
  /// convergence latency (lastModifiedAt → syncedAt) can be read off a
  /// record by hand. Added in schema v9.
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {vitalId};
}
