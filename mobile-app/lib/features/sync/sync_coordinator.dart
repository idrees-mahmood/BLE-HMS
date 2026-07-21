import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';

/// Long-lived service that owns the BLE event subscription for everything
/// the sync subsystem needs to react to *regardless of which screen is
/// mounted*: inbound `data_update` application, ack-driven watermark
/// updates, and connection-lifecycle hooks.
///
/// Previously this logic lived inside [SyncBloc], which meant a lazy
/// `BlocProvider` would silently drop every BLE event until the user
/// happened to open a screen that referenced the bloc. That class of bug
/// is what this service exists to prevent — it is constructed eagerly in
/// `main.dart` and `start()`'d before the first BLE event can fire.
///
/// Scope kept deliberately narrow:
/// - inbound `data_update`       → [SyncEngine.processDataUpdate]
/// - inbound `digest_announce`   → [SyncEngine.handleDigestAnnounce]
/// - inbound `digest_request`    → [SyncEngine.handleDigestRequest]
/// - inbound `ack`               → log only (the watermark is now
///   advanced exclusively from rows this phone transmitted, inside
///   `SyncEngine._sendLocalDelta` — the ack carries no
///   correctness-relevant signal under the post-Step-7 protocol).
///
/// Connection-lifecycle (set active peer + trigger initial sync) is still
/// driven by the [TetherSession.statusStream] listener wired in
/// `main.dart` — that path is independent of this service and continues
/// to work whether or not any UI is mounted.
class SyncCoordinator {
  final BLEManager _ble;
  final SyncEngine _syncEngine;

  StreamSubscription<BleEvent>? _sub;

  SyncCoordinator({
    required BLEManager bleManager,
    required SyncEngine syncEngine,
  })  : _ble = bleManager,
        _syncEngine = syncEngine;

  void start() {
    _sub?.cancel();
    _sub = _ble.events.listen(_onBleEvent);
    debugPrint('[SYNC_COORD] started — subscribed to BLE events');
  }

  Future<void> _onBleEvent(BleEvent event) async {
    if (event.type != BleEventType.messageReceived) return;
    final msg = event.message;
    final peerId = event.deviceId;
    if (msg == null || peerId == null) return;

    switch (msg.messageType) {
      case BleConstants.messageTypeDataUpdate:
        try {
          await _syncEngine.processDataUpdate(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] processDataUpdate failed: $e\n$st');
        }
      case BleConstants.messageTypeDigestAnnounce:
        try {
          await _syncEngine.handleDigestAnnounce(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleDigestAnnounce failed: $e\n$st');
        }
      case BleConstants.messageTypeDigestRequest:
        try {
          await _syncEngine.handleDigestRequest(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleDigestRequest failed: $e\n$st');
        }
      case BleConstants.messageTypeMerkleWalkRequest:
        try {
          await _syncEngine.handleMerkleWalkRequest(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleMerkleWalkRequest failed: $e\n$st');
        }
      case BleConstants.messageTypeMerkleWalkResponse:
        try {
          await _syncEngine.handleMerkleWalkResponse(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleMerkleWalkResponse failed: $e\n$st');
        }
      case BleConstants.messageTypeRowRequest:
        try {
          await _syncEngine.handleRowRequest(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleRowRequest failed: $e\n$st');
        }
      case BleConstants.messageTypeBulkSubtreeRequest:
        try {
          await _syncEngine.handleBulkSubtreeRequest(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleBulkSubtreeRequest failed: $e\n$st');
        }
      case BleConstants.messageTypeManifestRequest:
        try {
          await _syncEngine.handleManifestRequest(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleManifestRequest failed: $e\n$st');
        }
      case BleConstants.messageTypeManifestPage:
        try {
          await _syncEngine.handleManifestPage(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleManifestPage failed: $e\n$st');
        }
      case BleConstants.messageTypeBatchRowRequest:
        try {
          await _syncEngine.handleBatchRowRequest(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleBatchRowRequest failed: $e\n$st');
        }
      case BleConstants.messageTypeBatchRowDone:
        try {
          await _syncEngine.handleBatchRowDone(msg, peerId);
        } catch (e, st) {
          debugPrint('[SYNC_COORD] handleBatchRowDone failed: $e\n$st');
        }
      case BleConstants.messageTypeAck:
        // The ack carries an `ackedMessageId` (handshake confirmation)
        // and historically a `highestLamportSeen` field. We deliberately
        // ignore `highestLamportSeen` here — see
        // `docs/sync-design-evolution.md` §2.3 for the trap that
        // motivated this change. The watermark is now advanced
        // exclusively by `SyncEngine._sendLocalDelta` from rows
        // *this phone* actually transmitted, so it can never overshoot
        // beyond what the phone has shipped. Anti-entropy (digest
        // round) handles correctness if any of those transmissions
        // were lost en route.
        debugPrint(
          '[SYNC_COORD] ack from $peerId acked='
          '${msg.payload['ackedMessageId'] ?? '?'}',
        );
      default:
        // ping and unknown types: not the coordinator's concern.
        break;
    }
  }

  Future<void> dispose() async {
    await _sub?.cancel();
    _sub = null;
  }
}
