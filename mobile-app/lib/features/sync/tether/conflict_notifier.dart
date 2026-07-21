import 'dart:async';

import 'package:hms_offline/data/models/conflict_event.dart';

/// Captures inbound writes from remote peers and surfaces them as
/// [ConflictEvent]s on a broadcast stream. Consumed by the UI toast host
/// (live notifications) and by [SyncEngine] (persistence into
/// `sync_logs.metadata` for the history view).
///
/// One instance per process — wired into the dependency graph in main.dart
/// and shared between the notifier-driven UI and SyncEngine.processDataUpdate.
class ConflictNotifier {
  final _controller = StreamController<ConflictEvent>.broadcast();

  /// Stream of capture events. Toast host listens here; the diff sheet
  /// pulls from `sync_logs.metadata` instead (capture is in-memory only).
  Stream<ConflictEvent> get events => _controller.stream;

  /// Field names to ignore when computing diffs. Bookkeeping fields like
  /// `lastModifiedAt` always change with every write and would create
  /// useless toasts ("nothing visibly changed but something synced").
  static const _ignoredFields = {'lastModifiedAt', 'syncMetadata'};

  /// Emit when an inbound `data_update` adds a row that didn't exist
  /// locally. Empty fields list — UI shows the new record summary instead.
  void captureInsert({
    required String patientId,
    required String patientName,
    required String dataType,
    required String sourceDeviceId,
    required String sourceStaffName,
    required int incomingLamport,
  }) {
    _controller.add(ConflictEvent(
      patientId: patientId,
      patientName: patientName,
      dataType: dataType,
      sourceDeviceId: sourceDeviceId,
      sourceStaffName: sourceStaffName,
      localLamport: 0,
      incomingLamport: incomingLamport,
      kind: ConflictKind.insert,
      fields: const [],
      timestamp: DateTime.now(),
    ));
  }

  /// Emit when an inbound write modifies fields on an existing row.
  /// Computes a diff between [before] and [after] (both serialized maps);
  /// silently drops the event if every diff is in [_ignoredFields].
  void captureUpdate({
    required String patientId,
    required String patientName,
    required String dataType,
    required String sourceDeviceId,
    required String sourceStaffName,
    required int localLamport,
    required int incomingLamport,
    required Map<String, dynamic> before,
    required Map<String, dynamic> after,
  }) {
    final diffs = <FieldDiff>[];
    final keys = {...before.keys, ...after.keys}
      ..removeWhere(_ignoredFields.contains);
    for (final k in keys) {
      if (before[k] != after[k]) {
        diffs.add(FieldDiff(name: k, oldValue: before[k], newValue: after[k]));
      }
    }
    if (diffs.isEmpty) return;
    _controller.add(ConflictEvent(
      patientId: patientId,
      patientName: patientName,
      dataType: dataType,
      sourceDeviceId: sourceDeviceId,
      sourceStaffName: sourceStaffName,
      localLamport: localLamport,
      incomingLamport: incomingLamport,
      kind: ConflictKind.update,
      fields: diffs,
      timestamp: DateTime.now(),
    ));
  }

  /// Emit when an inbound write soft-deletes a row.
  void captureTombstone({
    required String patientId,
    required String patientName,
    required String dataType,
    required String sourceDeviceId,
    required String sourceStaffName,
    required int incomingLamport,
  }) {
    _controller.add(ConflictEvent(
      patientId: patientId,
      patientName: patientName,
      dataType: dataType,
      sourceDeviceId: sourceDeviceId,
      sourceStaffName: sourceStaffName,
      localLamport: 0,
      incomingLamport: incomingLamport,
      kind: ConflictKind.tombstone,
      fields: const [],
      timestamp: DateTime.now(),
    ));
  }

  /// Phase A event: a parent-mismatch arrived from a peer and was
  /// queued as a new branch in `conflict_branches`. Emitted by
  /// `SyncEngine.processDataUpdate` once per inbound write that
  /// genuinely conflicts. The UI's per-row dot listens here; Phase B
  /// wires the inbox + merge modal off the same stream.
  void onConflictRaised({
    required String table,
    required String rowId,
    required String sourceDeviceId,
    required int incomingLamport,
  }) {
    _controller.add(ConflictEvent(
      patientId: rowId,
      patientName: '',
      dataType: table,
      sourceDeviceId: sourceDeviceId,
      sourceStaffName: '',
      localLamport: 0,
      incomingLamport: incomingLamport,
      kind: ConflictKind.raised,
      fields: const [],
      timestamp: DateTime.now(),
    ));
  }

  /// Phase A event: an incoming `data_update` carried the sentinel
  /// `parent_row_hash` of our local branch set — i.e. a peer
  /// already merged the conflict on our behalf — so we just cleared
  /// the local branches. Emitted by `SyncEngine.processDataUpdate`.
  void onRemoteResolution({
    required String table,
    required String rowId,
    required String sourceDeviceId,
    required int incomingLamport,
  }) {
    _controller.add(ConflictEvent(
      patientId: rowId,
      patientName: '',
      dataType: table,
      sourceDeviceId: sourceDeviceId,
      sourceStaffName: '',
      localLamport: 0,
      incomingLamport: incomingLamport,
      kind: ConflictKind.resolvedRemotely,
      fields: const [],
      timestamp: DateTime.now(),
    ));
  }

  Future<void> dispose() => _controller.close();
}
