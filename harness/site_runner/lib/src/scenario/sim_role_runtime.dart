// Per-role runtime owned by `SiteRunner`. Wraps the parts of a
// `SimPhoneNode` that the harness action/query handlers actually need
// (the `VirtualPhone` for CRUD and queries, plus a tether-status
// provider for sync orchestration) and implements `RuntimeFacade` so
// `NodeDispatcher` can route requests onto it.
//
// Design split:
//   - CRUD + resolveConflict delegate to a `TestRoleRuntime` constructed
//     from `VirtualPhone`'s already-public repos / DAOs / clock. A
//     `ConflictResolutionService` is built inline from the same
//     components — `VirtualPhone` doesn't construct one itself (its
//     in-memory tests use `ConflictQueueService` directly), so we
//     stand one up here rather than mutating `mobile-app/`.
//   - Sync orchestration (forceFlush / forceDigest /
//     crossRoleWaitForConvergence) talks to `VirtualPhone.syncEngine`
//     directly. `TestRoleRuntime` throws `UnimplementedError` for those
//     by design (they're sim-only); we provide the sim implementation.
//   - Queries read from the `VirtualPhone` DAOs (`PatientsDao`,
//     `ConflictBranchesDao`, `SyncLogsDao`) and `SyncEngine`.
//
// The constructor used in production is `SimRoleRuntime.forNode(node)`,
// which extracts `node.virtualPhone` and wires `tetherStatusProvider`
// to `() => node.tetherStatus`. Tests use `SimRoleRuntime.forParts`,
// which takes the `VirtualPhone` + the provider explicitly so the BLE
// stack can be skipped entirely (the production `BLEManager` constructor
// instantiates `FlutterReactiveBle`, which fails in a test sandbox
// without a real radio).

import 'dart:async';

import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';
import 'package:hms_offline/features/testing/test_role_runtime.dart';
import 'package:hms_offline/testing/virtual_phone.dart';

import '../dispatch/runtime_facade.dart';
import '../sim_phone_node.dart';

/// Per-role runtime; see file header for the design split.
class SimRoleRuntime implements RuntimeFacade {
  SimRoleRuntime.forParts({
    required this.roleId,
    required this.deviceId,
    required VirtualPhone virtualPhone,
    required TetherStatus Function() tetherStatusProvider,
  })  : _virtualPhone = virtualPhone,
        _tetherStatusProvider = tetherStatusProvider,
        _inner = _buildInnerRuntime(virtualPhone);

  /// Production convenience: wire the runtime to a started `SimPhoneNode`.
  /// Reads `node.virtualPhone` (which throws if the node hasn't been
  /// `start()`ed yet) and pins the status provider to the node's live
  /// tether status getter.
  factory SimRoleRuntime.forNode({
    required int roleId,
    required String deviceId,
    required SimPhoneNode node,
  }) {
    return SimRoleRuntime.forParts(
      roleId: roleId,
      deviceId: deviceId,
      virtualPhone: node.virtualPhone,
      tetherStatusProvider: () => node.tetherStatus,
    );
  }

  @override
  final int roleId;

  @override
  final String deviceId;

  final VirtualPhone _virtualPhone;
  final TetherStatus Function() _tetherStatusProvider;
  final TestRoleRuntime _inner;

  /// `VirtualPhone` doesn't build a `ConflictResolutionService` (its
  /// own tests use the lower-level `ConflictQueueService` directly), so
  /// we construct one here from the same DAOs / services it already
  /// exposes. This keeps the dependency on `mobile-app/` read-only and
  /// avoids adding a public getter on `VirtualPhone` just for the
  /// site-runner.
  static TestRoleRuntime _buildInnerRuntime(VirtualPhone phone) {
    final db = phone.db;
    final crs = ConflictResolutionService(
      db: db,
      patientsDao: db.patientsDao,
      medicalRecordsDao: db.medicalRecordsDao,
      branchesDao: db.conflictBranchesDao,
      conflictQueue: phone.conflictQueue,
      clock: phone.clock,
      localDeviceId: phone.deviceId,
    );
    return TestRoleRuntime(
      deviceId: phone.deviceId,
      deviceName: phone.deviceName,
      patientRepo: phone.patientRepo,
      vitalRepo: phone.vitalRepo,
      recordRepo: phone.recordRepo,
      branchesDao: db.conflictBranchesDao,
      conflictResolutionService: crs,
      lamportClock: phone.clock,
    );
  }

  // ── Patient CRUD ─────────────────────────────────────────────────────

  @override
  Future<void> createPatient({
    String? patientId,
    String? firstName,
    String? lastName,
    String? gender,
    String? ward,
  }) =>
      _inner.createPatient(
        patientId: patientId,
        firstName: firstName,
        lastName: lastName,
        gender: gender,
        ward: ward,
      );

  @override
  Future<void> editPatient(
    String patientId, {
    String? firstName,
    String? lastName,
  }) =>
      _inner.editPatient(
        patientId,
        firstName: firstName,
        lastName: lastName,
      );

  @override
  Future<void> deletePatient(String patientId) =>
      _inner.deletePatient(patientId);

  // ── Vital-signs CRUD ─────────────────────────────────────────────────

  @override
  Future<void> createVital({
    required String patientId,
    String? vitalId,
    double? temperature,
    int? heartRate,
    int? systolicBp,
    int? diastolicBp,
  }) =>
      _inner.createVital(
        patientId: patientId,
        vitalId: vitalId,
        temperature: temperature,
        heartRate: heartRate,
        systolicBp: systolicBp,
        diastolicBp: diastolicBp,
      );

  // ── Medical-records CRUD ─────────────────────────────────────────────

  @override
  Future<void> createRecord({
    required String patientId,
    required String recordType,
    String? recordId,
    String? recordData,
    String? severity,
    String? status,
  }) =>
      _inner.createRecord(
        patientId: patientId,
        recordType: recordType,
        recordId: recordId,
        recordData: recordData,
        severity: severity,
        status: status,
      );

  @override
  Future<void> editRecord(
    String recordId, {
    String? recordType,
    String? recordData,
    String? severity,
    String? status,
  }) =>
      _inner.editRecord(
        recordId,
        recordType: recordType,
        recordData: recordData,
        severity: severity,
        status: status,
      );

  // ── Conflict resolution ──────────────────────────────────────────────

  @override
  Future<void> resolveConflict({
    required String tableName,
    required String rowId,
    required String winningBranchId,
  }) =>
      // `TestRoleRuntime.resolveConflict` uses positional args; the
      // facade exposes them as named for clarity at the call site.
      _inner.resolveConflict(tableName, rowId, winningBranchId);

  // ── Sync orchestration ───────────────────────────────────────────────
  //
  // When the node is not `Tethered` there's no peer to flush to or to
  // announce a digest at — both ops silently no-op. This matches the
  // operator-facing semantics of "the harness asked us to push our
  // state; we have no link, so there's nothing to push" rather than
  // surfacing an error the scenario would have to filter out at every
  // call site.

  @override
  Future<void> forceFlush({Duration? maxWait}) async {
    final status = _tetherStatusProvider();
    if (status is Tethered) {
      // `maxWait` is not honoured by `performSync` directly; it's a
      // best-effort knob inherited from the `RoleRuntime` contract.
      // The handler in `v1_action_handlers.dart` does not pass one
      // today, and `performSync` already returns when the round
      // completes, so ignoring it preserves the contract behaviour.
      await _virtualPhone.syncEngine.performSync(status.deviceId);
    }
  }

  @override
  Future<void> forceDigest({Duration? maxWait}) async {
    final status = _tetherStatusProvider();
    if (status is Tethered) {
      await _virtualPhone.syncEngine.announceDigest(status.deviceId);
    }
  }

  @override
  Future<void> crossRoleWaitForConvergence(Duration timeout) async {
    // Poll-based: subscribe to the SyncEngine's local-write +
    // data-update side-channels; consider the role "converged" once
    // 2s have elapsed without either firing. Throw `TimeoutException`
    // if the full [timeout] window elapses without ever opening that
    // idle gap.
    const idleWindow = Duration(seconds: 2);
    final overall = Stopwatch()..start();
    var lastEvent = DateTime.now();

    final localSub = _virtualPhone.syncEngine.localWrites
        .listen((_) => lastEvent = DateTime.now());
    final remoteSub = _virtualPhone.syncEngine.dataUpdatesApplied
        .listen((_) => lastEvent = DateTime.now());

    try {
      while (overall.elapsed < timeout) {
        if (DateTime.now().difference(lastEvent) >= idleWindow) {
          return;
        }
        await Future<void>.delayed(const Duration(milliseconds: 200));
      }
      throw TimeoutException(
        'crossRoleWaitForConvergence',
        timeout,
      );
    } finally {
      await localSub.cancel();
      await remoteSub.cancel();
    }
  }

  // ── Queries ──────────────────────────────────────────────────────────

  @override
  Future<List<Map<String, Object?>>> listPatients() async {
    final rows = await _virtualPhone.db.patientsDao.watchAll().first;
    return rows.map(_patientToMap).toList();
  }

  @override
  Future<Map<String, Object?>?> getPatient(String patientId) async {
    final row = await _virtualPhone.db.patientsDao.findById(patientId);
    return row == null ? null : _patientToMap(row);
  }

  Map<String, Object?> _patientToMap(Patient r) => <String, Object?>{
        'patient_id': r.patientId,
        'first_name': r.firstName,
        'last_name': r.lastName,
        'gender': r.gender,
        'ward': r.currentWard,
        'is_deleted': r.isDeleted,
        'lamport': r.lamportTimestamp,
      };

  @override
  Future<List<Map<String, Object?>>> listBranches({
    String? tableName,
    String? rowId,
  }) async {
    final dao = _virtualPhone.db.conflictBranchesDao;
    if (tableName != null && rowId != null) {
      final rows = await dao.branchesFor(tableName, rowId);
      return rows
          .map((b) => <String, Object?>{
                'branch_id': b.id,
                'table_name': b.sourceTable,
                'row_id': b.rowId,
                'lamport': b.lamport,
                'parent_lamport': b.parentLamport,
                'parent_row_hash': b.parentRowHash,
                'row_hash': b.rowHash,
                'last_modified_device_id': b.lastModifiedDeviceId,
                'is_deleted': b.isDeleted,
              })
          .toList();
    }
    // No `(table, row)` filter — fall back to the inbox-style summary,
    // which is the only "list all" surface `ConflictBranchesDao`
    // exposes today.
    final summaries =
        await dao.listAllSummaries(table: tableName);
    return summaries
        .map((s) => <String, Object?>{
              'table_name': s.tableName,
              'row_id': s.rowId,
              'branch_count': s.branchCount,
              'latest_observed_at': s.latestObservedAt.toIso8601String(),
            })
        .toList();
  }

  @override
  Future<Map<String, Object?>> getDigest() async {
    final digests = await _virtualPhone.syncEngine.computeLocalDigests();
    // computeLocalDigests returns Map<tableName, sha256-hex>; pass-through.
    return Map<String, Object?>.from(digests);
  }

  @override
  Future<List<Map<String, Object?>>> getEventLog({int? sinceLamport}) async {
    final rows =
        await _virtualPhone.db.syncLogsDao.watchRecent(limit: 1000).first;
    // `SyncLog` has no per-row lamport; the watermark filter is a
    // pass-through that returns an empty list when [sinceLamport] is
    // provided (no rows carry a lamport to compare). Without a
    // watermark, surface the rows we have.
    if (sinceLamport != null) {
      return const <Map<String, Object?>>[];
    }
    return rows
        .map((r) => <String, Object?>{
              'id': r.id,
              'peer_device_id': r.peerDeviceId,
              'sync_timestamp': r.syncTimestamp.toIso8601String(),
              'sync_direction': r.syncDirection,
              'records_sent': r.recordsSent,
              'records_received': r.recordsReceived,
              'conflicts_resolved': r.conflictsResolved,
              'sync_status': r.syncStatus,
              if (r.errorDetails != null) 'error_details': r.errorDetails,
            })
        .toList();
  }
}
