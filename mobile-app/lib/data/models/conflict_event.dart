import 'package:equatable/equatable.dart';

/// What happened to a row when a remote `data_update` was applied.
///
/// - [insert] / [update] / [tombstone] — pre-Phase-A capture kinds
///   used by the LWW UX (toast on every inbound write). Still emitted
///   for the "create no local row" case, where the row is brand new
///   and there is no conflict to surface.
/// - [raised] — Phase A: a genuine parent-mismatch arrived and a
///   branch was queued. Surfaced as the per-row dot; in Phase B the
///   user can tap to open the merge modal.
/// - [resolvedRemotely] — Phase A: a peer's merge-commit closed our
///   local branches. Silent dot-clear in Phase A; Phase B will surface
///   a passive notification.
enum ConflictKind { insert, update, tombstone, raised, resolvedRemotely }

/// A single field-level change captured by [ConflictNotifier]. Used by the
/// UI toast and the diff sheet to show the user what changed.
class FieldDiff extends Equatable {
  final String name;
  final Object? oldValue;
  final Object? newValue;

  const FieldDiff({
    required this.name,
    required this.oldValue,
    required this.newValue,
  });

  Map<String, dynamic> toJson() => {
        'name': name,
        'oldValue': oldValue,
        'newValue': newValue,
      };

  factory FieldDiff.fromJson(Map<String, dynamic> j) => FieldDiff(
        name: j['name'] as String,
        oldValue: j['oldValue'],
        newValue: j['newValue'],
      );

  @override
  List<Object?> get props => [name, oldValue, newValue];
}

/// Captured when a remote `data_update` writes a row locally — surfaced as
/// a UI toast and persisted into `sync_logs.metadata` for history.
class ConflictEvent extends Equatable {
  final String patientId;
  final String patientName;
  final String dataType; // 'patient' | 'vital_signs' | 'medical_records'
  final String sourceDeviceId;
  final String sourceStaffName;
  final int localLamport;
  final int incomingLamport;
  final ConflictKind kind;
  final List<FieldDiff> fields;
  final DateTime timestamp;

  const ConflictEvent({
    required this.patientId,
    required this.patientName,
    required this.dataType,
    required this.sourceDeviceId,
    required this.sourceStaffName,
    required this.localLamport,
    required this.incomingLamport,
    required this.kind,
    required this.fields,
    required this.timestamp,
  });

  Map<String, dynamic> toJson() => {
        'patientId': patientId,
        'patientName': patientName,
        'dataType': dataType,
        'sourceDeviceId': sourceDeviceId,
        'sourceStaffName': sourceStaffName,
        'localLamport': localLamport,
        'incomingLamport': incomingLamport,
        'kind': kind.name,
        'fields': fields.map((f) => f.toJson()).toList(),
        'timestamp': timestamp.toIso8601String(),
      };

  factory ConflictEvent.fromJson(Map<String, dynamic> j) => ConflictEvent(
        patientId: j['patientId'] as String,
        patientName: j['patientName'] as String,
        dataType: j['dataType'] as String,
        sourceDeviceId: j['sourceDeviceId'] as String,
        sourceStaffName: j['sourceStaffName'] as String,
        localLamport: j['localLamport'] as int,
        incomingLamport: j['incomingLamport'] as int,
        kind: ConflictKind.values.byName(j['kind'] as String),
        fields: (j['fields'] as List)
            .map((e) => FieldDiff.fromJson(Map<String, dynamic>.from(e as Map)))
            .toList(),
        timestamp: DateTime.parse(j['timestamp'] as String),
      );

  @override
  List<Object?> get props => [
        patientId,
        patientName,
        dataType,
        sourceDeviceId,
        sourceStaffName,
        localLamport,
        incomingLamport,
        kind,
        fields,
        timestamp,
      ];
}
