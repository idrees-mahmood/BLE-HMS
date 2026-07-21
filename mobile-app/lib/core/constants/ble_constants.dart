import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

class BleConstants {
  BleConstants._();

  static final Uuid serviceUuid =
      Uuid.parse('a1b2c3d4-e5f6-7890-abcd-ef1234567890');

  static final Uuid deviceInfoCharUuid =
      Uuid.parse('a1b2c3d4-e5f6-7890-abcd-ef1234567891');

  static final Uuid dataTransferCharUuid =
      Uuid.parse('a1b2c3d4-e5f6-7890-abcd-ef1234567892');

  static final Uuid syncControlCharUuid =
      Uuid.parse('a1b2c3d4-e5f6-7890-abcd-ef1234567893');

  static const String deviceTypeMobile = 'mobile';
  static const String deviceTypeEsp32Relay = 'esp32_relay';

  static const String syncCommandRequest = 'SYNC_REQUEST';
  static const String syncCommandAck = 'SYNC_ACK';
  static const String syncCommandComplete = 'SYNC_COMPLETE';

  static const String messageTypeSyncRequest = 'sync_request';
  static const String messageTypeDataUpdate = 'data_update';
  static const String messageTypeAck = 'ack';
  static const String messageTypePing = 'ping';

  /// Anti-entropy digest announcement (see docs/sync-design-evolution.md
  /// §3.3). Phone broadcasts a per-table SHA-256 digest of its local
  /// `(rowId, lamport, isDeleted)` summary. Receivers compare against
  /// their own digests and reply with [messageTypeDigestRequest] for
  /// any mismatched tables. Does not carry row data; ESP32 relays it
  /// without touching `_highestLamportSeen`.
  static const String messageTypeDigestAnnounce = 'digest_announce';

  /// Reply to a [messageTypeDigestAnnounce] when the local digest of
  /// at least one table disagrees. Carries the list of mismatched
  /// table names so the announcer knows which tables to fully
  /// re-broadcast on the next flush.
  static const String messageTypeDigestRequest = 'digest_request';

  /// Merkle message support — Merkle anti-entropy walk envelopes.
  ///
  /// `merkle_walk_request`: initiator → responder. Asks "what's your
  /// hash at this path?" Payload:
  ///   { table, path: [0,1,…], expected_node_hash }
  static const String messageTypeMerkleWalkRequest = 'merkle_walk_request';

  /// `merkle_walk_response`: responder → initiator. One of three
  /// variants distinguished by which keys are present:
  ///   - internal node: { table, path, left_hash, right_hash }
  ///   - leaf:           { table, path, leaf: {row_id, leaf_hash} }
  ///   - empty subtree:  { table, path, leaf: null }
  static const String messageTypeMerkleWalkResponse = 'merkle_walk_response';

  /// `row_request`: initiator → responder. After the walk lands on a
  /// divergent leaf, fetch that row by primary key. Payload:
  ///   { table, row_id }
  static const String messageTypeRowRequest = 'row_request';

  /// `bulk_subtree_request`: initiator → responder. When a divergent
  /// subtree is large and the initiator holds none of it, fetch every row
  /// under the subtree in one shot (shipped back as batched `data_update`s)
  /// instead of bisecting into O(leafCount) walk round-trips. Payload:
  ///   { table, path }
  ///
  /// Superseded by the manifest-exchange messages below (the rank-balanced
  /// tree makes leafCount-at-path heuristics unreliable); kept as a routed
  /// constant for one compatibility window.
  static const String messageTypeBulkSubtreeRequest = 'bulk_subtree_request';

  // ── Manifest-exchange reconciliation (2026-06-03) ─────────────────────
  // Replaces the Merkle walk for divergent tables: peers swap paginated
  // (rowId, leafHash) manifests, set-diff them, and pull exactly the rows
  // that differ. See features/sync/merkle/leaf_manifest.dart.

  /// `manifest_request`: initiator → responder. Cursor-paginated request
  /// for a table's leaf manifest. Payload: ManifestRequest.toJson().
  static const String messageTypeManifestRequest = 'manifest_request';

  /// `manifest_page`: responder → initiator. One page of (rowId, leafHash)
  /// entries + cursor + baseRoot. Payload: ManifestPage.toJson().
  static const String messageTypeManifestPage = 'manifest_page';

  /// `batch_row_request`: initiator → responder. Fetch an explicit set of
  /// rowIds (≤40). Payload: BatchRowRequest.toJson().
  static const String messageTypeBatchRowRequest = 'batch_row_request';

  /// `batch_row_done`: responder → initiator. Completion signal for a
  /// batch_row_request so the initiator can retry losses. Payload:
  /// BatchRowDone.toJson().
  static const String messageTypeBatchRowDone = 'batch_row_done';

  static const String dataTypePatients = 'patients';
  static const String dataTypeMedicalRecords = 'medical_records';
  static const String dataTypeVitalSigns = 'vital_signs';

  static const String operationCreate = 'create';
  static const String operationUpdate = 'update';
  static const String operationDelete = 'delete';
}