import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/row_digest.dart' as row_digest;

import 'merkle_tree.dart';

/// Bookkeeping for a single [MerkleTreeBuilder] call. Used by tests to
/// verify the cache-hit invariant (Phase A leaves `row_leaf_hash`
/// populated on every write, so a steady-state build must read
/// zero values from the recompute path); Phase D telemetry will sample
/// these stats.
class MerkleBuildStats {
  /// Leaves whose cached `row_leaf_hash` was non-null and used as-is.
  final int leavesFromCache;

  /// Leaves whose cached `row_leaf_hash` was null and had to be
  /// recomputed inline via the DAO's `currentContentHash` plus the
  /// row's `(lamport, is_deleted)`. Should always be zero outside of
  /// migration windows — a non-zero value at build time is a bug in
  /// the leaf-hash invariant and the builder logs a warning per call.
  final int leavesRecomputed;

  const MerkleBuildStats({
    required this.leavesFromCache,
    required this.leavesRecomputed,
  });

  int get totalLeaves => leavesFromCache + leavesRecomputed;

  @override
  String toString() =>
      'MerkleBuildStats(fromCache: $leavesFromCache, recomputed: $leavesRecomputed)';
}

/// Builds a [MerkleTree] for one of the three synced tables by reading
/// PK-sorted rows from the corresponding DAO and consuming the cached
/// `row_leaf_hash` column populated by Phase A's leaf-hash discipline.
///
/// The builder is stateless and cheap to allocate. Live manifest
/// reconciliation and the dormant legacy `MerkleWalkCoordinator` rebuild
/// fresh trees as needed because cached hashes make each build
/// effectively O(N) memory copy + O(N) hash composition, no row-level
/// re-hashing. A single Drift read transaction gives each build a
/// consistent database snapshot.
///
/// Constructor takes only the [AppDatabase] — the DAOs hang off the
/// database so the builder grabs `db.patientsDao` etc. internally.
class MerkleTreeBuilder {
  final AppDatabase _db;
  MerkleBuildStats? _lastStats;

  MerkleTreeBuilder(this._db);

  /// Stats from the most recent build, or null if no build has run on
  /// this instance yet. Useful for verifying the cache-hit invariant
  /// in tests; not part of the production API surface.
  MerkleBuildStats? get lastStats => _lastStats;

  /// Build a tree from any of the three tracked tables by canonical
  /// name. Returns an empty [MerkleTree] for an empty table.
  Future<MerkleTree> buildFromTable(String tableName) {
    switch (tableName) {
      case 'patients':
        return buildForPatients();
      case 'medical_records':
        return buildForMedicalRecords();
      case 'vital_signs':
        return buildForVitalSigns();
      default:
        throw ArgumentError.value(tableName, 'tableName',
            'unknown Merkle table — expected patients / medical_records / vital_signs');
    }
  }

  Future<MerkleTree> buildForPatients() async {
    return _db.transaction(() async {
      final dao = _db.patientsDao;
      final rows = await (_db.select(_db.patients)
            ..orderBy([(t) => OrderingTerm.asc(t.patientId)]))
          .get();
      var fromCache = 0;
      var recomputed = 0;
      final leaves = <MerkleLeaf>[];
      for (final r in rows) {
        final cached = r.rowLeafHash;
        if (cached != null && cached.length == 32) {
          fromCache += 1;
          leaves.add(MerkleLeaf(rowId: r.patientId, leafHash: cached));
        } else {
          final content = await dao.currentContentHash(r.patientId);
          if (content == null) continue; // row vanished mid-build
          recomputed += 1;
          final leaf = row_digest.leafHash(
            rowId: r.patientId,
            lamport: r.lamportTimestamp,
            isDeleted: r.isDeleted,
            contentHash: content,
          );
          leaves.add(MerkleLeaf(rowId: r.patientId, leafHash: leaf));
        }
      }
      _emitRecomputeWarning('patients', recomputed);
      _lastStats = MerkleBuildStats(
        leavesFromCache: fromCache,
        leavesRecomputed: recomputed,
      );
      return MerkleTree.fromLeaves(leaves);
    });
  }

  Future<MerkleTree> buildForMedicalRecords() async {
    return _db.transaction(() async {
      final dao = _db.medicalRecordsDao;
      final rows = await (_db.select(_db.medicalRecords)
            ..orderBy([(t) => OrderingTerm.asc(t.recordId)]))
          .get();
      var fromCache = 0;
      var recomputed = 0;
      final leaves = <MerkleLeaf>[];
      for (final r in rows) {
        final cached = r.rowLeafHash;
        if (cached != null && cached.length == 32) {
          fromCache += 1;
          leaves.add(MerkleLeaf(rowId: r.recordId, leafHash: cached));
        } else {
          final content = await dao.currentContentHash(r.recordId);
          if (content == null) continue;
          recomputed += 1;
          final leaf = row_digest.leafHash(
            rowId: r.recordId,
            lamport: r.lamportTimestamp,
            isDeleted: r.isDeleted,
            contentHash: content,
          );
          leaves.add(MerkleLeaf(rowId: r.recordId, leafHash: leaf));
        }
      }
      _emitRecomputeWarning('medical_records', recomputed);
      _lastStats = MerkleBuildStats(
        leavesFromCache: fromCache,
        leavesRecomputed: recomputed,
      );
      return MerkleTree.fromLeaves(leaves);
    });
  }

  Future<MerkleTree> buildForVitalSigns() async {
    return _db.transaction(() async {
      final dao = _db.vitalSignsDao;
      final rows = await (_db.select(_db.vitalSigns)
            ..orderBy([(t) => OrderingTerm.asc(t.vitalId)]))
          .get();
      var fromCache = 0;
      var recomputed = 0;
      final leaves = <MerkleLeaf>[];
      for (final r in rows) {
        final cached = r.rowLeafHash;
        if (cached != null && cached.length == 32) {
          fromCache += 1;
          leaves.add(MerkleLeaf(rowId: r.vitalId, leafHash: cached));
        } else {
          final content = await dao.currentContentHash(r.vitalId);
          if (content == null) continue;
          recomputed += 1;
          final leaf = row_digest.leafHash(
            rowId: r.vitalId,
            lamport: r.lamportTimestamp,
            isDeleted: r.isDeleted,
            contentHash: content,
          );
          leaves.add(MerkleLeaf(rowId: r.vitalId, leafHash: leaf));
        }
      }
      _emitRecomputeWarning('vital_signs', recomputed);
      _lastStats = MerkleBuildStats(
        leavesFromCache: fromCache,
        leavesRecomputed: recomputed,
      );
      return MerkleTree.fromLeaves(leaves);
    });
  }

  void _emitRecomputeWarning(String table, int recomputed) {
    if (recomputed > 0) {
      debugPrint(
        '[MerkleTreeBuilder] $table: $recomputed row(s) had null '
        'row_leaf_hash — recomputed inline without persisting. '
        'Investigate the write or migration path.',
      );
    }
  }
}
