import 'package:equatable/equatable.dart';

/// Per-row sync metadata exposed by every replicated table.
///
/// Phase A note: this used to carry a `version` integer (monotonic
/// LWW counter). Phase A migrated all three replicated tables
/// (patients v4, medical_records v5, vital_signs v6) off LWW onto
/// parent-match (patients / medical_records) or G-Set (vital_signs).
/// With no remaining consumer of `.version` anywhere in lib/ or
/// test/, the unused field was dropped. Wire payloads no longer
/// emit `'version': 1` either; v3–v5 peer compatibility was a
/// transitional concession during the schema migration and is no
/// longer supported.
class SyncMeta extends Equatable {
  final String id;
  final int lamportTimestamp;
  final String lastModifiedDeviceId;
  final DateTime lastModifiedAt;
  final bool isDeleted;

  const SyncMeta({
    required this.id,
    required this.lamportTimestamp,
    required this.lastModifiedDeviceId,
    required this.lastModifiedAt,
    required this.isDeleted,
  });

  @override
  List<Object> get props => [
        id,
        lamportTimestamp,
        lastModifiedDeviceId,
        lastModifiedAt,
        isDeleted,
      ];
}
