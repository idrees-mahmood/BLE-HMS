import 'package:drift/drift.dart';

import 'patients_table.dart';

@DataClassName('MedicalRecord')
class MedicalRecords extends Table {
  TextColumn get recordId => text()();
  TextColumn get patientId => text().references(Patients, #patientId)();
  DateTimeColumn get recordDate => dateTime()();
  TextColumn get recordType => text()();
  TextColumn get recordData => text()();
  TextColumn get recordedBy => text().withLength(max: 100)();
  TextColumn get recordedByRole => text().withLength(max: 50)();
  TextColumn get severity => text().nullable()();
  TextColumn get status => text()();
  IntColumn get lamportTimestamp => integer()();
  TextColumn get originDeviceId => text().withLength(max: 36)();
  TextColumn get lastModifiedDeviceId => text().withLength(max: 36)();
  DateTimeColumn get lastModifiedAt => dateTime()();
  BoolColumn get isDeleted => boolean().withDefault(const Constant(false))();

  // Conflict-resilience metadata. Identical shape to
  // the columns added to `patients` in schema v4 (schema-v4 metadata migration).
  /// Lamport of the version the editor saw at edit time. NULL only
  /// for pre-existing rows migrated from schema v4.
  IntColumn get parentLamport => integer().nullable()();

  /// 128-bit truncated SHA-256 of the row content the editor was
  /// looking at when they pressed save (32 hex chars). NULL only
  /// for pre-existing rows migrated from schema v4.
  TextColumn get parentRowHash =>
      text().withLength(min: 32, max: 32).nullable()();

  /// Cached Merkle leaf hash — `sha128(id:lamport:isDeleted:content_hash)`.
  /// Recomputed transactionally by the DAO on every insert/update/delete.
  /// NULL means "not yet computed" (for example, a migrated schema-v4 row).
  /// `MerkleTreeBuilder` recomputes null hashes inline in memory without
  /// persisting them; non-NULL values must be exactly 32 hex chars.
  TextColumn get rowLeafHash =>
      text().withLength(min: 32, max: 32).nullable()();

  /// Denormalised cache of `EXISTS(SELECT 1 FROM conflict_branches
  /// WHERE table='medical_records' AND row_id=record_id)`.
  BoolColumn get conflictPending =>
      boolean().withDefault(const Constant(false))();

  /// Local wall-clock when THIS device first persisted the row via an
  /// inbound sync (null = the row was created locally here, never received).
  /// Device-LOCAL and immutable after first arrival — stamped only on the
  /// sync clean-insert path, never on local create/edit or conflict merge.
  /// Excluded from every content/leaf hash (it differs per device, so
  /// hashing it would manufacture divergence). Surfaced in the UI as
  /// "synced here" so convergence latency (lastModifiedAt → syncedAt) can be
  /// read off a record by hand. Added in schema v9.
  DateTimeColumn get syncedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {recordId};
}
