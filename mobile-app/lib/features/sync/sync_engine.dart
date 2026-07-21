import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/constants/ble_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/data/database/daos/conflict_branches_dao.dart';
import 'package:hms_offline/data/database/daos/medical_records_dao.dart';
import 'package:hms_offline/data/database/daos/patients_dao.dart';
import 'package:hms_offline/data/database/daos/vital_signs_dao.dart';
import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/merkle/leaf_manifest.dart';
import 'package:hms_offline/features/sync/merkle/merkle_message.dart';
import 'package:hms_offline/features/sync/merkle/merkle_tree_builder.dart';
import 'package:hms_offline/features/sync/merkle/manifest_sync_coordinator.dart';
import 'package:hms_offline/features/sync/merkle/merkle_walk_coordinator.dart';
import 'package:hms_offline/features/sync/repository/message_queue_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/sync/row_digest.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

import 'package:hms_offline/features/testing/debug_event_emitter.dart';

import 'ble_manager.dart' show PeerDeviceInfo;
import 'message_handler.dart';
import 'transport/row_batcher.dart';
import 'transport/sync_transport.dart';

class SyncSummary {
  final String peerDeviceId;
  final int recordsSent;
  final int recordsReceived;
  final int conflictsResolved;

  const SyncSummary({
    required this.peerDeviceId,
    required this.recordsSent,
    required this.recordsReceived,
    required this.conflictsResolved,
  });
}

/// Fired once per row that the local engine ships out of
/// `_sendLocalDelta` — i.e. the row has been written locally (its
/// own Lamport stamp is final) and is about to leave on the wire.
/// `lamport` is the row's own `lamportTimestamp`, not the per-message
/// envelope tick: the receiver will index against this value when it
/// reconciles, so it's the meaningful value for any scenario
/// assertion that wants to chase causality across phones.
///
/// Side-channel only. The harness's `ScenarioEventEmitter` consumes
/// this stream; no production code path observes it.
class LocalWriteEvent {
  final String table;
  final String rowId;
  final int lamport;
  final int wallTimeMs;
  const LocalWriteEvent({
    required this.table,
    required this.rowId,
    required this.lamport,
    required this.wallTimeMs,
  });
}

/// Fired when an inbound `data_update` row has been successfully
/// upserted into the local DB (clean-insert + fast-forward paths in
/// `_processPatients` / `_processMedicalRecords` / `_processVitalSigns`).
///
/// Does **not** fire when the row goes to the conflict-branch queue —
/// forks are surfaced separately via `ConflictNotifier` /
/// `DebugEventEmitter`, and the scenario runtime treats them as a
/// distinct telemetry class. Sentinel merge-commit closes do fire,
/// since the row content is being replaced in-place.
class DataUpdateEvent {
  final String table;
  final String rowId;
  final int lamport;
  final int wallTimeMs;
  final String fromDeviceId;
  const DataUpdateEvent({
    required this.table,
    required this.rowId,
    required this.lamport,
    required this.wallTimeMs,
    required this.fromDeviceId,
  });
}

/// Fired once per table whenever this engine sends a `digest_announce`
/// (see [SyncEngine.announceDigest]). Carries the per-table digest hash
/// the engine just published — the harness's `ConvergesWithin` assertion
/// joins these across devices to detect when every device's hash for a
/// table matches and pin a convergence wall-time. One [announceDigest]
/// call produces one event per entry in [DigestTable.all] (empty-hash
/// tables included; empty == empty across devices is still agreement).
///
/// Side-channel only — no production code path observes this stream.
class DigestAnnouncedEvent {
  final String table;
  final String hash;
  final int lamport;
  final int wallTimeMs;
  const DigestAnnouncedEvent({
    required this.table,
    required this.hash,
    required this.lamport,
    required this.wallTimeMs,
  });
}

/// Table-name keys used in `digest_announce` and the Merkle-walk
/// envelopes. Stable wire identifiers — do not rename without a
/// coordinated firmware/protocol-version bump.
class DigestTable {
  static const patients = 'patients';
  static const vitalSigns = 'vital_signs';
  static const medicalRecords = 'medical_records';

  static const all = <String>{patients, vitalSigns, medicalRecords};
}

class SyncEngine {
  final SyncTransport _transport;
  final LamportClockService _clock;
  final PatientRepository _patientRepo;
  final VitalSignRepository _vitalRepo;
  final MedicalRecordRepository _recordRepo;
  final SyncRepository _syncRepo;
  final MessageQueueRepository _queueRepo;
  final ConflictQueueService _conflictQueue;

  // Direct DAO handles for `currentContentHash` — the parent-match
  // detector needs the content hash of the on-disk row to
  // compare against `incoming.parent_row_hash`. Each repository's
  // interface intentionally doesn't expose hashing (it's a sync-layer
  // concern), so we hold the DAOs directly. Nullable because pre-Phase-A
  // call sites (e.g. unit tests that only exercise digest paths) don't
  // need them; the parent-match branches assert non-null at use.
  final PatientsDao? _patientsDao;
  final MedicalRecordsDao? _medicalRecordsDao;
  // Held for symmetry with the other DAOs and a future hook (Phase B
  // surfaces local-vs-remote vital corrections via the same engine).
  // Phase A doesn't read it because vitals are G-Set: collisions go
  // through `VitalSignsDao.insertIfAbsent`'s own transaction.
  // ignore: unused_field
  final VitalSignsDao? _vitalSignsDao;

  final Future<String> Function() _staffNameProvider;
  final ConflictNotifier? _conflictNotifier;
  final Duration _digestRequestCooldown;

  /// Builds per-table roots for `digest_announce` and local leaf maps for
  /// live manifest set-diff reconciliation. It also serves dormant legacy
  /// `merkle_walk_request` compatibility handlers; this engine no longer
  /// initiates positional Merkle walks.
  final MerkleTreeBuilder _merkleBuilder;

  /// Optional debug-only event emitter wired in by `main.dart` when
  /// `kDebugMode == true`. Null in production builds and unit tests
  /// that don't opt in. Sync telemetry is emitted at the local-delta,
  /// inbound-update, conflict, and queue boundaries.
  DebugEventEmitter? _debugEmitter;
  void setDebugEmitter(DebugEventEmitter? emitter) {
    _debugEmitter = emitter;
    // Propagate to any already-created walk coordinators so a late
    // wire-up (e.g. enabling test mode mid-run) still gets telemetry.
    for (final c in _walkCoordinators.values) {
      c.setDebugEmitter(emitter);
    }
  }

  /// Broadcast side-channels consumed by the laptop-side scenario
  /// runtime's `ScenarioEventEmitter`. Broadcast streams cost
  /// nothing when no listener is attached, so production builds pay
  /// nothing for these. Emit calls are unconditional: the controllers
  /// are always created with the engine and torn down in [dispose].
  final StreamController<LocalWriteEvent> _localWritesCtrl =
      StreamController<LocalWriteEvent>.broadcast();
  final StreamController<DataUpdateEvent> _dataUpdatesCtrl =
      StreamController<DataUpdateEvent>.broadcast();
  final StreamController<DigestAnnouncedEvent> _digestAnnouncedCtrl =
      StreamController<DigestAnnouncedEvent>.broadcast();

  /// Per-row local-write side-channel — see [LocalWriteEvent].
  Stream<LocalWriteEvent> get localWrites => _localWritesCtrl.stream;

  /// Per-row remote-apply side-channel — see [DataUpdateEvent].
  Stream<DataUpdateEvent> get dataUpdatesApplied => _dataUpdatesCtrl.stream;

  /// Per-table digest-publish side-channel — see [DigestAnnouncedEvent].
  Stream<DigestAnnouncedEvent> get digestAnnounced =>
      _digestAnnouncedCtrl.stream;

  /// Per-peer timestamp of the last `digest_request` we issued.
  /// Drives the cooldown guard that bounds reconciliation work to one
  /// round per peer per cooldown window — the oscillation prevention
  /// described in `docs/sync-design-evolution.md` §3.6.3.
  final Map<String, DateTime> _lastDigestRequestSent = {};

  /// Dormant positional-Merkle compatibility state. Coordinators are created
  /// only when legacy walk messages arrive; live reconciliation uses
  /// [ManifestSyncCoordinator].
  final Map<String, MerkleWalkCoordinator> _walkCoordinators = {};

  /// Phase G (2026-06-03): one [ManifestSyncCoordinator] per peer driving
  /// manifest-exchange reconciliation (replaces the Merkle walk for
  /// divergent tables). Same lazy-per-peer lifecycle as [_walkCoordinators].
  final Map<String, ManifestSyncCoordinator> _manifestCoordinators = {};

  SyncEngine({
    required SyncTransport transport,
    required LamportClockService clock,
    required PatientRepository patientRepo,
    required VitalSignRepository vitalRepo,
    required MedicalRecordRepository recordRepo,
    required SyncRepository syncRepo,
    required MessageQueueRepository queueRepo,
    ConflictQueueService? conflictQueue,
    PatientsDao? patientsDao,
    MedicalRecordsDao? medicalRecordsDao,
    VitalSignsDao? vitalSignsDao,
    Future<String> Function()? staffNameProvider,
    ConflictNotifier? conflictNotifier,
    Duration digestRequestCooldown = const Duration(minutes: 2),
    required MerkleTreeBuilder merkleBuilder,
  })  : _transport = transport,
        _clock = clock,
        _patientRepo = patientRepo,
        _vitalRepo = vitalRepo,
        _recordRepo = recordRepo,
        _conflictQueue = conflictQueue ?? _NoopConflictQueueService(),
        _patientsDao = patientsDao,
        _medicalRecordsDao = medicalRecordsDao,
        _vitalSignsDao = vitalSignsDao,
        _staffNameProvider =
            staffNameProvider ?? (() async => 'an unidentified device'),
        _conflictNotifier = conflictNotifier,
        _syncRepo = syncRepo,
        _queueRepo = queueRepo,
        _digestRequestCooldown = digestRequestCooldown,
        _merkleBuilder = merkleBuilder;

  Future<SyncSummary> performSync(String peerDeviceId) async {
    debugPrint(
        '[SYNC_ENGINE] ============ performSync($peerDeviceId) START ============');
    var totalSent = 0;
    var totalReceived = 0;
    var totalConflicts = 0;

    try {
      // ── Relay mode: peer is an ESP32 store-and-forward node ──────────────
      // We previously read the device-info characteristic to dispatch
      // between the relay path and a (now defunct) phone-to-phone
      // direct path. The read consistently returns 4 bytes of cached
      // platform-default data on both iOS and Android (see the
      // diagnostic at `BLEManager.readDeviceInfo`), so the three retry attempts
      // burn ~300–600 ms per sync round and always fall back. Phone-
      // to-phone direct mode is not implemented, so we always assume the
      // peer is an ESP32 relay, which has been
      // true for every deployment since the always-on tether shipped.
      const peerInfo = PeerDeviceInfo(
        deviceId: '',
        deviceName: 'ESP32 (assumed)',
        deviceType: BleConstants.deviceTypeEsp32Relay,
        lamportClock: 0,
      );
      if (peerInfo.deviceType == BleConstants.deviceTypeEsp32Relay) {
        final lastSync = await _syncRepo.getLastSyncTime(peerDeviceId);
        final localDeviceId = await _requireLocalDeviceId();
        final clockValue = _clock.tick();
        await _clock.persist();

        // Send sync_request so the ESP32 knows our deviceId and flushes its queue.
        final syncRequest = BleMessage(
          messageId: UuidGenerator.generate(),
          messageType: BleConstants.messageTypeSyncRequest,
          senderDeviceId: localDeviceId,
          senderLamportClock: clockValue,
          timestamp: DateTime.now(),
          ttl: AppConstants.messageTtlDefault,
          hopCount: 0,
          payload: {
            'lastSyncTime': lastSync?.toIso8601String(),
            'knownDevices': <String>[],
            'dataTypes': const [
              BleConstants.dataTypePatients,
              BleConstants.dataTypeMedicalRecords,
              BleConstants.dataTypeVitalSigns,
            ],
          },
        );
        await _transport.sendMessage(peerDeviceId, syncRequest);

        // Push local delta. Incoming queued messages arrive as notifications
        // handled by SyncBloc → processDataUpdate() automatically.
        try {
          totalSent = await _sendLocalDelta(peerDeviceId, localDeviceId);

          await _syncRepo.logSync(
            peerDeviceId: peerDeviceId,
            direction: 'outbound',
            recordsSent: totalSent,
            recordsReceived: 0,
            conflictsResolved: 0,
            status: 'success',
          );
          await _syncRepo.updateLastSyncTime(DateTime.now());

          return SyncSummary(
            peerDeviceId: peerDeviceId,
            recordsSent: totalSent,
            recordsReceived: 0,
            conflictsResolved: 0,
          );
        } catch (e) {
          await _syncRepo.logSync(
            peerDeviceId: peerDeviceId,
            direction: 'outbound',
            recordsSent: totalSent,
            recordsReceived: 0,
            conflictsResolved: 0,
            status: 'failed',
            errorDetails: e.toString(),
          );
          rethrow;
        }
      }
      // ── End relay mode ────────────────────────────────────────────────────

      final lastSync = await _syncRepo.getLastSyncTime(peerDeviceId);
      final localDeviceId = await _requireLocalDeviceId();
      final clockValue = _clock.tick();
      await _clock.persist();

      final syncRequest = BleMessage(
        messageId: UuidGenerator.generate(),
        messageType: BleConstants.messageTypeSyncRequest,
        senderDeviceId: localDeviceId,
        senderLamportClock: clockValue,
        timestamp: DateTime.now(),
        ttl: AppConstants.messageTtlDefault,
        hopCount: 0,
        payload: {
          'lastSyncTime': lastSync?.toIso8601String(),
          'knownDevices': <String>[],
          'dataTypes': const [
            BleConstants.dataTypePatients,
            BleConstants.dataTypeMedicalRecords,
            BleConstants.dataTypeVitalSigns,
          ],
        },
      );
      await _transport.sendMessage(peerDeviceId, syncRequest);

      totalSent = await _sendLocalDelta(peerDeviceId, localDeviceId);

      await _syncRepo.logSync(
        peerDeviceId: peerDeviceId,
        direction: 'bidirectional',
        recordsSent: totalSent,
        recordsReceived: totalReceived,
        conflictsResolved: totalConflicts,
        status: 'success',
      );
      await _syncRepo.updateLastSyncTime(DateTime.now());
    } catch (e) {
      await _queueRepo.enqueue(
        messageType: BleConstants.messageTypeSyncRequest,
        targetDeviceId: peerDeviceId,
        payload: jsonEncode({
          'peerDeviceId': peerDeviceId,
          'error': e.toString(),
          'queuedAt': DateTime.now().toIso8601String(),
        }),
        priority: 10,
      );

      await _syncRepo.logSync(
        peerDeviceId: peerDeviceId,
        direction: 'bidirectional',
        recordsSent: totalSent,
        recordsReceived: totalReceived,
        conflictsResolved: totalConflicts,
        status: 'failed',
        errorDetails: e.toString(),
      );
      rethrow;
    }

    return SyncSummary(
      peerDeviceId: peerDeviceId,
      recordsSent: totalSent,
      recordsReceived: totalReceived,
      conflictsResolved: totalConflicts,
    );
  }

  Future<int> processDataUpdate(BleMessage message, String peerDeviceId) async {
    // Bug A (hardware retest 2026-05-17): the ESP32 re-flushes its queue
    // on every sync_request, so the same data_update arrives repeatedly
    // with the same messageId. Without dedup, each replay was advancing
    // the Lamport clock and raising a fresh conflict branch — observed
    // live as 36/37 duplicate "versions" of one row. Filter at the door.
    if (!_rememberInboundMessageId(message.messageId)) {
      debugPrint(
        '[SYNC_ENGINE] processDataUpdate duplicate '
        'msgId=${message.messageId} from $peerDeviceId — skipping',
      );
      return 0;
    }

    final clockBefore = _clock.current;
    _clock.update(message.senderLamportClock);
    debugPrint(
      '[SYNC_ENGINE] processDataUpdate inbound senderLamport='
      '${message.senderLamportClock} clock $clockBefore → ${_clock.current} '
      '(from $peerDeviceId, msgId=${message.messageId})',
    );
    await _clock.persist();

    final rawDataType = message.payload['dataType'];
    final rawRecords = message.payload['records'];
    if (rawDataType is! String || rawRecords is! List) {
      debugPrint(
        '[SyncEngine] processDataUpdate: malformed payload — dropping ${message.messageId}',
      );
      return 0;
    }
    final dataType = rawDataType;
    final records = rawRecords
        .whereType<Map>()
        .map((e) => Map<String, dynamic>.from(e))
        .toList();
    var conflicts = 0;

    // Buffer ConflictEvents emitted during this batch so we can persist them
    // into sync_logs.metadata after processing. The notifier's stream is
    // also being read live by the UI toast host.
    final batchEvents = <ConflictEvent>[];
    StreamSubscription<ConflictEvent>? notifierSub;
    if (_conflictNotifier != null) {
      notifierSub = _conflictNotifier!.events.listen(batchEvents.add);
    }

    try {
      switch (dataType) {
        case BleConstants.dataTypePatients:
          conflicts = await _processPatients(records, message);
          break;
        case BleConstants.dataTypeMedicalRecords:
          conflicts = await _processMedicalRecords(records, message);
          break;
        case BleConstants.dataTypeVitalSigns:
          conflicts = await _processVitalSigns(records, message);
          break;
        default:
          break;
      }
    } finally {
      // Allow microtasks queued by the notifier to flush before we cancel.
      await Future<void>.delayed(Duration.zero);
      await notifierSub?.cancel();
    }

    // Persist captured events into sync_logs.metadata for the diff sheet.
    if (batchEvents.isNotEmpty) {
      await _syncRepo.logSync(
        peerDeviceId: peerDeviceId,
        direction: 'inbound',
        recordsSent: 0,
        recordsReceived: records.length,
        conflictsResolved: conflicts,
        status: 'success',
        metadata: jsonEncode(batchEvents.map((e) => e.toJson()).toList()),
      );
    }

    final localDeviceId = await _requireLocalDeviceId();
    final ack = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeAck,
      senderDeviceId: localDeviceId,
      senderLamportClock: _clock.tick(),
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: {
        'acknowledgedMessageId': message.messageId,
        'status': 'success',
        'recordsProcessed': records.length,
        'conflictsDetected': conflicts,
      },
    );
    // Persist the tick BEFORE the ack leaves the device, so a crash can only
    // leave the durable clock ahead of (never behind) an emitted Lamport.
    // (Persist-before-send on fresh control ticks.)
    await _clock.persist();
    await _transport.sendMessage(peerDeviceId, ack);

    return conflicts;
  }

  // ── Anti-entropy: digest exchange ─────────────────────────────────────────

  /// Compute a per-table Merkle root (32-hex-char truncated SHA-256)
  /// of the local convergence state. Returns a map keyed by
  /// [DigestTable] table name.
  ///
  /// [MerkleTreeBuilder] supplies the roots used as the cheap equality check
  /// before live manifest set-diff reconciliation.
  Future<Map<String, String>> computeLocalDigests() async {
    final trees = await Future.wait([
      _merkleBuilder.buildForPatients(),
      _merkleBuilder.buildForVitalSigns(),
      _merkleBuilder.buildForMedicalRecords(),
    ]);
    return {
      DigestTable.patients: trees[0].rootHash,
      DigestTable.vitalSigns: trees[1].rootHash,
      DigestTable.medicalRecords: trees[2].rootHash,
    };
  }

  /// Build and transmit a `digest_announce` for [peerId]. Each value in the
  /// payload's `roots` map is a per-table Merkle root used as a cheap equality
  /// check. A receiver that finds a mismatch starts live manifest set-diff
  /// reconciliation for that table.
  ///
  /// Auto-sync calls this on `Tethered` transitions and periodically; tests
  /// can call it directly.
  ///
  /// `handleDigestAnnounce` also accepts the older top-level table-key shape
  /// for receive-side compatibility.
  Future<void> announceDigest(String peerId) async {
    final localDeviceId = await _requireLocalDeviceId();
    final digests = await computeLocalDigests();
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeDigestAnnounce,
      senderDeviceId: localDeviceId,
      senderLamportClock: _clock.tick(),
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: {'roots': digests},
    );
    String shortHash(String h) => h.length <= 8 ? h : '${h.substring(0, 8)}…';
    debugPrint('[SYNC_ENGINE] announceDigest peer=$peerId '
        'roots=${digests.map((k, v) => MapEntry(k, shortHash(v)))}');
    // Side-channel: emit one event per table so the harness's
    // ConvergesWithin assertion can compute per-device per-table
    // agreement timestamps. Empty hashes are emitted too — empty ==
    // empty across devices is still agreement.
    final emitWallTimeMs = DateTime.now().millisecondsSinceEpoch;
    final emitLamport = _clock.current;
    for (final entry in digests.entries) {
      _digestAnnouncedCtrl.add(DigestAnnouncedEvent(
        table: entry.key,
        hash: entry.value,
        lamport: emitLamport,
        wallTimeMs: emitWallTimeMs,
      ));
    }
    // Persist the tick BEFORE the digest leaves (see ack / _sendLocalDelta).
    await _clock.persist();
    await _transport.sendMessage(peerId, msg);
  }

  /// Handle an inbound `digest_announce`. Compares the announced Merkle root
  /// with this phone's local root for each table. Divergent tables start a
  /// manifest set-diff that pulls rows through `batch_row_request`, subject
  /// to a per-peer cooldown (§3.6.3 of sync-design-evolution.md).
  ///
  /// Defensive: missing or non-string root fields are treated as
  /// "no announcement for that table" — they cannot trigger reconciliation,
  /// since a missing announcement cannot be compared against. A
  /// future protocol upgrade that omits a table simply degrades to
  /// "no anti-entropy on that table" rather than crashing.
  Future<void> handleDigestAnnounce(BleMessage message, String peerId) async {
    // Wire format detection (digest-announcement roots): the new shape carries
    // `payload['roots']` as a Map; the old shape inlines each table
    // hash at the top of the payload. Honour both for one release
    // window so a mixed-version fleet still anti-entropies.
    final remoteDigests = <String, String>{};
    final rootsField = message.payload['roots'];
    if (rootsField is Map) {
      for (final table in DigestTable.all) {
        final v = rootsField[table];
        // Bug B (hardware retest 2026-05-17): a fresh-DB peer reports
        // empty-string roots ('') for tables with no rows. Treat the
        // empty string as a legitimate "peer has nothing" signal — the
        // mismatch check below ('' != localRoot) will then correctly
        // kick off a walk that pushes our rows. The pre-fix
        // `v.isNotEmpty` guard caused fresh-DB peers to be silently
        // ignored, leaving them unable to discover anything from us.
        if (v is String) remoteDigests[table] = v;
      }
    } else {
      // Legacy: top-level table → hash. Pre-Phase-C peers.
      for (final table in DigestTable.all) {
        final v = message.payload[table];
        if (v is String) remoteDigests[table] = v;
      }
    }
    if (remoteDigests.isEmpty) {
      debugPrint('[SYNC_ENGINE] digest_announce from $peerId carried no '
          'recognised tables — ignoring');
      return;
    }

    final localDigests = await computeLocalDigests();
    final mismatched = <String>[];
    for (final entry in remoteDigests.entries) {
      final localValue = localDigests[entry.key];
      if (localValue != null && localValue != entry.value) {
        mismatched.add(entry.key);
      }
    }

    if (mismatched.isEmpty) {
      debugPrint(
          '[SYNC_ENGINE] digest_announce from $peerId — all tables agree');
      return;
    }

    // Phase G (2026-06-03): divergent tables are reconciled by a MANIFEST
    // exchange (cursor-paginated leaf-hash set-diff), not the Merkle walk.
    // The rank-balanced tree's path-vs-key mismatch made walk/bulk
    // divergence heuristics unreliable, and the walk floods the single BLE
    // relay under large divergence. The Merkle root (digest) above stays as
    // the cheap equality check; the walk handlers remain only to serve
    // inbound requests from legacy peers — we no longer initiate walks.
    final coord = await _manifestCoordinatorFor(peerId);

    // Don't start a duplicate session while one is in flight or queued.
    if (coord.isActive) {
      debugPrint('[SYNC_ENGINE] digest_announce from $peerId mismatch on '
          '$mismatched but a manifest sync is already in flight — '
          'not duplicating');
      return;
    }

    // Cooldown guard — stamped when a sync SETTLES (via onSettled wired in
    // [_manifestCoordinatorFor]), not at start, so a stalled sync can't
    // block its own recovery.
    final now = DateTime.now();
    final last = _lastDigestRequestSent[peerId];
    if (last != null && now.difference(last) < _digestRequestCooldown) {
      debugPrint('[SYNC_ENGINE] digest_announce from $peerId mismatch on '
          '$mismatched but cooldown still active '
          '(${now.difference(last).inSeconds}s < '
          '${_digestRequestCooldown.inSeconds}s) — skipping request');
      return;
    }

    debugPrint('[SYNC_ENGINE] digest_announce from $peerId mismatch on '
        '$mismatched — starting manifest sync');
    // `senderDeviceId` is the peer's app device id; the manifest requests
    // target it so the relay's fan-out reaches the right responder.
    await coord.startTables(mismatched, message.senderDeviceId);
    await _clock.persist();
  }

  /// Routing for inbound `merkle_walk_request`. Builds
  /// the requested node from our local tree and replies. Stateless —
  /// rebuilds the tree on every request so partial walks survive
  /// process restarts and arrival reordering on the wire.
  Future<void> handleMerkleWalkRequest(
      BleMessage message, String peerId) async {
    final MerkleWalkRequest req;
    try {
      req = MerkleWalkRequest.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] merkle_walk_request from $peerId malformed '
          '($e) — dropping');
      return;
    }
    final coord = await _coordinatorFor(peerId);
    final resp = await coord.onWalkRequest(req);
    final localDeviceId = await _requireLocalDeviceId();
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeMerkleWalkResponse,
      senderDeviceId: localDeviceId,
      senderLamportClock: _clock.tick(),
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: resp.toJson(),
    );
    // Persist the tick BEFORE the walk response leaves (see ack).
    await _clock.persist();
    await _transport.sendMessage(peerId, msg);
  }

  /// Routing for inbound `merkle_walk_response`. Hands
  /// off to the coordinator, which decides whether to recurse, emit a
  /// `row_request`, or terminate.
  Future<void> handleMerkleWalkResponse(
    BleMessage message,
    String peerId,
  ) async {
    final MerkleWalkResponse resp;
    try {
      resp = MerkleWalkResponse.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] merkle_walk_response from $peerId malformed '
          '($e) — dropping');
      return;
    }
    final coord = await _coordinatorFor(peerId);
    await coord.onWalkResponse(resp);
  }

  /// Routing for inbound `row_request`. Looks up the
  /// requested row in the matching repository and ships it back as a
  /// one-row `data_update`. The peer's existing
  /// [processDataUpdate] gate (parent-match / sentinel / branch) does
  /// the integration work — `row_request` adds no new merge surface.
  ///
  /// Tombstones are sent through: a soft-deleted row still serialises
  /// with `isDeleted=true` so the peer can fast-forward to a deletion
  /// it was missing. Missing rows (e.g. peer asked for a PK we've
  /// never had) are silently dropped — the next anti-entropy round
  /// will reconcile, or the peer has the canonical copy and the
  /// asymmetric-subtree handling already covered that case.
  Future<void> handleRowRequest(BleMessage message, String peerId) async {
    final RowRequest req;
    try {
      req = RowRequest.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] row_request from $peerId malformed ($e) '
          '— dropping');
      return;
    }
    final localDeviceId = await _requireLocalDeviceId();
    final staffName = await _staffNameProvider();

    Map<String, dynamic>? rowJson;
    String? dataType;
    switch (req.table) {
      case DigestTable.patients:
        final row = await _patientRepo.findById(req.rowId);
        if (row != null) {
          rowJson = _patientToJson(row);
          dataType = BleConstants.dataTypePatients;
        }
        break;
      case DigestTable.vitalSigns:
        final row = await _vitalRepo.findById(req.rowId);
        if (row != null) {
          rowJson = _vitalToJson(row);
          dataType = BleConstants.dataTypeVitalSigns;
        }
        break;
      case DigestTable.medicalRecords:
        final row = await _recordRepo.findById(req.rowId);
        if (row != null) {
          rowJson = _medicalRecordToJson(row);
          dataType = BleConstants.dataTypeMedicalRecords;
        }
        break;
      default:
        debugPrint('[SYNC_ENGINE] row_request from $peerId for unknown table '
            '${req.table} — dropping');
        return;
    }
    if (rowJson == null || dataType == null) {
      debugPrint('[SYNC_ENGINE] row_request from $peerId for missing row '
          '${req.table}/${req.rowId} — nothing to send');
      return;
    }
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeDataUpdate,
      senderDeviceId: localDeviceId,
      senderLamportClock: _clock.current,
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: {
        'dataType': dataType,
        'operation': BleConstants.operationUpdate,
        'records': [rowJson],
        'senderStaffName': staffName,
      },
    );
    // Phase D telemetry: a row_request from a peer has been honoured —
    // we just shipped the requested row back as a one-row data_update.
    // `byte_size` is the JSON-encoded wire size of the outbound frame.
    final sentBytes = utf8.encode(jsonEncode(msg.toJson())).length;
    _debugEmitter?.emit(
      eventType: 'row_request_fulfilled',
      lamport: _clock.current,
      payload: {
        'table': req.table,
        'row_id': req.rowId,
        'byte_size': sentBytes,
      },
    );
    await _transport.sendMessage(peerId, msg);
    await _clock.persist();
  }

  /// Divergence-adaptive bulk pull (2026-06-03): the responder side. The
  /// initiator detected a divergent subtree it holds none of and asked for
  /// the whole thing at once. Enumerate the leaves under the requested
  /// path and ship their rows as batched `data_update`s — the same codec
  /// and conflict gates as any other inbound row, just amortised over far
  /// fewer messages than a leaf-by-leaf walk. The writes are serialized by
  /// [BLEManager], so a large subtree paces itself instead of flooding.
  Future<void> handleBulkSubtreeRequest(
      BleMessage message, String peerId) async {
    final BulkSubtreeRequest req;
    try {
      req = BulkSubtreeRequest.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] bulk_subtree_request from $peerId malformed '
          '($e) — dropping');
      return;
    }
    final localDeviceId = await _requireLocalDeviceId();
    final staffName = await _staffNameProvider();
    final coord = await _coordinatorFor(peerId);
    final rowIds = await coord.leafRowIdsUnder(req.table, req.path);

    String? dataType;
    final rows = <Map<String, dynamic>>[];
    switch (req.table) {
      case DigestTable.patients:
        dataType = BleConstants.dataTypePatients;
        for (final id in rowIds) {
          final row = await _patientRepo.findById(id);
          if (row != null) rows.add(_patientToJson(row));
        }
        break;
      case DigestTable.vitalSigns:
        dataType = BleConstants.dataTypeVitalSigns;
        for (final id in rowIds) {
          final row = await _vitalRepo.findById(id);
          if (row != null) rows.add(_vitalToJson(row));
        }
        break;
      case DigestTable.medicalRecords:
        dataType = BleConstants.dataTypeMedicalRecords;
        for (final id in rowIds) {
          final row = await _recordRepo.findById(id);
          if (row != null) rows.add(_medicalRecordToJson(row));
        }
        break;
      default:
        debugPrint('[SYNC_ENGINE] bulk_subtree_request from $peerId for '
            'unknown table ${req.table} — dropping');
        return;
    }

    debugPrint('[SYNC_ENGINE] bulk_subtree_request from $peerId for '
        '${req.table}/${req.path} — shipping ${rows.length} row(s)');

    // Byte-bounded so no single data_update overruns the ESP relay's 4 KB
    // reassembly buffer (which silently discards oversized messages). See
    // byteBoundedBatches / row_batcher.dart.
    for (final batch in byteBoundedBatches(rows)) {
      final msg = BleMessage(
        messageId: UuidGenerator.generate(),
        messageType: BleConstants.messageTypeDataUpdate,
        senderDeviceId: localDeviceId,
        senderLamportClock: _clock.current,
        timestamp: DateTime.now(),
        ttl: AppConstants.messageTtlDefault,
        hopCount: 0,
        payload: {
          'dataType': dataType,
          'operation': BleConstants.operationUpdate,
          'records': batch,
          'senderStaffName': staffName,
        },
      );
      await _transport.sendMessage(peerId, msg);
    }
    await _clock.persist();
  }

  /// Fetch rows by primary key for [table], returning the `data_update`
  /// `records` JSON for the ones found plus which ids were found vs. no
  /// longer held. `dataType` is null for an unknown table.
  Future<
      ({
        String? dataType,
        List<Map<String, dynamic>> rows,
        List<String> sent,
        List<String> missing,
      })> _fetchRowsByIds(String table, List<String> ids) async {
    final rows = <Map<String, dynamic>>[];
    final sent = <String>[];
    final missing = <String>[];
    String? dataType;
    switch (table) {
      case DigestTable.patients:
        dataType = BleConstants.dataTypePatients;
        for (final id in ids) {
          final r = await _patientRepo.findById(id);
          if (r != null) {
            rows.add(_patientToJson(r));
            sent.add(id);
          } else {
            missing.add(id);
          }
        }
        break;
      case DigestTable.vitalSigns:
        dataType = BleConstants.dataTypeVitalSigns;
        for (final id in ids) {
          final r = await _vitalRepo.findById(id);
          if (r != null) {
            rows.add(_vitalToJson(r));
            sent.add(id);
          } else {
            missing.add(id);
          }
        }
        break;
      case DigestTable.medicalRecords:
        dataType = BleConstants.dataTypeMedicalRecords;
        for (final id in ids) {
          final r = await _recordRepo.findById(id);
          if (r != null) {
            rows.add(_medicalRecordToJson(r));
            sent.add(id);
          } else {
            missing.add(id);
          }
        }
        break;
    }
    return (dataType: dataType, rows: rows, sent: sent, missing: missing);
  }

  /// Ship [rows] for [dataType] as byte-bounded `data_update`s, each kept
  /// small enough to clear the ESP relay's 4 KB reassembly buffer (see
  /// [byteBoundedBatches]).
  Future<void> _shipRowBatches(
    String peerId,
    String localDeviceId,
    String dataType,
    List<Map<String, dynamic>> rows,
    String staffName,
  ) async {
    // Byte-bounded so no single data_update overruns the ESP relay's 4 KB
    // reassembly buffer (which silently discards oversized messages). See
    // byteBoundedBatches / row_batcher.dart.
    for (final batch in byteBoundedBatches(rows)) {
      final msg = BleMessage(
        messageId: UuidGenerator.generate(),
        messageType: BleConstants.messageTypeDataUpdate,
        senderDeviceId: localDeviceId,
        senderLamportClock: _clock.current,
        timestamp: DateTime.now(),
        ttl: AppConstants.messageTtlDefault,
        hopCount: 0,
        payload: {
          'dataType': dataType,
          'operation': BleConstants.operationUpdate,
          'records': batch,
          'senderStaffName': staffName,
        },
      );
      await _transport.sendMessage(peerId, msg);
    }
  }

  /// Manifest-exchange responder (2026-06-03): reply to a cursor-paginated
  /// [ManifestRequest] with one [ManifestPage] of `(rowId, leafHash)`
  /// entries for rowIds > `afterId`, ordered by primary key, plus our
  /// current `baseRoot` so the initiator can detect a mid-pull change.
  Future<void> handleManifestRequest(BleMessage message, String peerId) async {
    final ManifestRequest req;
    try {
      req = ManifestRequest.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] manifest_request from $peerId malformed '
          '($e) — dropping');
      return;
    }
    final localDeviceId = await _requireLocalDeviceId();
    // The ESP relay fans metadata to every phone except the sender, so a
    // manifest_request reaches phones it isn't addressed to — only the
    // targeted device answers.
    if (req.targetDeviceId != localDeviceId) return;

    // Phase D telemetry: the inbound manifest_request we are about to
    // answer, logged once by the targeted responder (past the guard) so a
    // relay-fanned broadcast is not multiply counted. Feeds the bandwidth
    // assertion MerkleBandwidthRatio.
    _debugEmitter?.emit(
      eventType: 'manifest_request_received',
      lamport: 0,
      payload: {
        'table': req.table,
        'byte_size': utf8.encode(jsonEncode(message.toJson())).length,
      },
    );

    final tree = await _merkleBuilder.buildFromTable(req.table);
    final all = tree.leaves; // PK-sorted
    var start = 0;
    if (req.afterId != null) {
      start = all.indexWhere((l) => l.rowId.compareTo(req.afterId!) > 0);
      if (start < 0) start = all.length;
    }
    // Clamp the page size independently of the requested limit: an
    // over-large page (a buggy/old peer sending a huge or zero limit) would
    // exceed the ESP's ~4 KB reassembly/parse buffer. ~32 entries (~3 KB)
    // leaves headroom.
    const maxPage = 32;
    final limit = (req.limit <= 0 || req.limit > maxPage) ? maxPage : req.limit;
    final slice = all.skip(start).take(limit).toList();
    final hasMore = start + slice.length < all.length;

    final page = ManifestPage(
      requestId: req.requestId,
      table: req.table,
      baseRoot: tree.rootHash,
      afterId: req.afterId,
      nextAfterId: slice.isEmpty ? null : slice.last.rowId,
      hasMore: hasMore,
      entries: [
        for (final l in slice)
          LeafManifestEntry(rowId: l.rowId, leafHash: l.leafHash),
      ],
    );
    final msg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeManifestPage,
      senderDeviceId: localDeviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: page.toJson(),
    );
    await _transport.sendMessage(peerId, msg);
    // Phase D telemetry: the outbound manifest_page — the O(N)
    // (rowId, leafHash) metadata that is the dominant cost of manifest
    // reconciliation, and the term the bandwidth assertion needs to weigh
    // honestly against a flat resend.
    _debugEmitter?.emit(
      eventType: 'manifest_page_sent',
      lamport: 0,
      payload: {
        'table': req.table,
        'entries': page.entries.length,
        'has_more': page.hasMore,
        'byte_size': utf8.encode(jsonEncode(msg.toJson())).length,
      },
    );
  }

  /// Manifest-exchange responder: ship exactly the requested rows as
  /// batched `data_update`s, then a `batch_row_done` so the initiator can
  /// retry a lost batch without waiting for the next digest round.
  Future<void> handleBatchRowRequest(BleMessage message, String peerId) async {
    final BatchRowRequest req;
    try {
      req = BatchRowRequest.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] batch_row_request from $peerId malformed '
          '($e) — dropping');
      return;
    }
    final localDeviceId = await _requireLocalDeviceId();
    if (req.targetDeviceId != localDeviceId) return;

    // Phase D telemetry: the inbound batch_row_request (the O(k) list of
    // divergent rowIds this peer is pulling), logged once by the targeted
    // responder. Feeds MerkleBandwidthRatio.
    _debugEmitter?.emit(
      eventType: 'batch_row_request_received',
      lamport: 0,
      payload: {
        'table': req.table,
        'row_ids': req.rowIds.length,
        'byte_size': utf8.encode(jsonEncode(message.toJson())).length,
      },
    );

    final fetched = await _fetchRowsByIds(req.table, req.rowIds);
    if (fetched.dataType == null) {
      debugPrint('[SYNC_ENGINE] batch_row_request from $peerId for unknown '
          'table ${req.table} — dropping');
      return;
    }
    final staffName = await _staffNameProvider();
    debugPrint('[SYNC_ENGINE] batch_row_request from $peerId for '
        '${req.table}: shipping ${fetched.sent.length}, '
        'missing ${fetched.missing.length}');
    await _shipRowBatches(
        peerId, localDeviceId, fetched.dataType!, fetched.rows, staffName);

    final doneMsg = BleMessage(
      messageId: UuidGenerator.generate(),
      messageType: BleConstants.messageTypeBatchRowDone,
      senderDeviceId: localDeviceId,
      senderLamportClock: 0,
      timestamp: DateTime.now(),
      ttl: AppConstants.messageTtlDefault,
      hopCount: 0,
      payload: BatchRowDone(
        requestId: req.requestId,
        table: req.table,
        sentIds: fetched.sent,
        missingIds: fetched.missing,
      ).toJson(),
    );
    await _transport.sendMessage(peerId, doneMsg);
    await _clock.persist();
  }

  Future<MerkleWalkCoordinator> _coordinatorFor(String peerId) async {
    // Bug 1 (Phase C smoke-test regression): the coordinator needs the
    // local device id baked in so outbound merkle_walk_request and
    // row_request envelopes carry a non-empty `senderDeviceId`. Without
    // it, the ESP32's `RoutingTable::getPhoneHandles(excludeDeviceId)`
    // can't exclude the originator (every real device id is != ""), so
    // the message gets fanned back to us, queue saturates, real
    // data_updates get evicted.
    final localDeviceId = await _requireLocalDeviceId();
    return _walkCoordinators.putIfAbsent(
      peerId,
      () => MerkleWalkCoordinator(
        builder: _merkleBuilder,
        transport: _transport,
        peerDeviceId: peerId,
        localDeviceId: localDeviceId,
        debugEmitter: _debugEmitter,
        // Stamp the per-peer reconciliation cooldown when a walk SETTLES
        // (completes or gives up), not at walk start — so a stalled walk
        // cannot block its own recovery.
        onWalksSettled: () => _lastDigestRequestSent[peerId] = DateTime.now(),
      ),
    );
  }

  Future<ManifestSyncCoordinator> _manifestCoordinatorFor(String peerId) async {
    final localDeviceId = await _requireLocalDeviceId();
    return _manifestCoordinators.putIfAbsent(
      peerId,
      () => ManifestSyncCoordinator(
        builder: _merkleBuilder,
        transport: _transport,
        peerDeviceId: peerId,
        localDeviceId: localDeviceId,
        // Stamp the per-peer cooldown on settle (completed or nothing to
        // pull), mirroring the walk coordinator.
        onSettled: (_) => _lastDigestRequestSent[peerId] = DateTime.now(),
      ),
    );
  }

  /// Initiator entry point: begin a manifest sync of [table] against the
  /// peer reachable over [peerId] (transport id) whose app device id is
  /// [targetDeviceId].
  Future<void> startManifestSync(
    String peerId,
    String table,
    String targetDeviceId,
  ) async {
    final coord = await _manifestCoordinatorFor(peerId);
    await coord.start(table: table, targetDeviceId: targetDeviceId);
  }

  /// Initiator-side routing for an inbound `manifest_page`.
  Future<void> handleManifestPage(BleMessage message, String peerId) async {
    final ManifestPage page;
    try {
      page = ManifestPage.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] manifest_page from $peerId malformed ($e) '
          '— dropping');
      return;
    }
    final coord = await _manifestCoordinatorFor(peerId);
    await coord.onManifestPage(page);
  }

  /// Initiator-side routing for an inbound `batch_row_done`.
  Future<void> handleBatchRowDone(BleMessage message, String peerId) async {
    final BatchRowDone done;
    try {
      done = BatchRowDone.fromJson(message.payload);
    } catch (e) {
      debugPrint('[SYNC_ENGINE] batch_row_done from $peerId malformed ($e) '
          '— dropping');
      return;
    }
    final coord = await _manifestCoordinatorFor(peerId);
    await coord.onBatchRowDone(done);
  }

  /// Handle an inbound legacy `digest_request`. Live anti-entropy uses
  /// manifest set-diff plus `batch_row_request`; the old full-table request
  /// remains a no-op compatibility handler.
  Future<void> handleDigestRequest(BleMessage message, String peerId) async {
    debugPrint('[SyncEngine] ignoring legacy digest_request from $peerId '
        '(manifest set-diff superseded the flat-resend path)');
  }

  // ── Parent-match conflict detection
  //
  // Both `_processPatients` and `_processMedicalRecords` share the same
  // five-step decision tree per inbound row:
  //
  //   1. Local row absent          → upsert blindly. (No conflict can
  //                                    exist against nothing.) Emit a
  //                                    legacy `captureInsert` so the
  //                                    existing toast UX still fires
  //                                    for brand-new arrivals.
  //   2. Parent-match               → `incoming.parent_lamport ==
  //                                    local.lamport && parent_row_hash
  //                                    == content_hash(local)`. The
  //                                    incoming write descends from
  //                                    our current version: upsert.
  //                                    Silent (no event).
  //   3. Sentinel close             → some peer's merge-commit carries
  //                                    `parent_row_hash == sentinel`
  //                                    of our local branch set: upsert,
  //                                    clear branches, fire
  //                                    `onRemoteResolution`.
  //   4. Genuine fork               → queue a branch via
  //                                    `_conflictQueue.addBranch`,
  //                                    fire `onConflictRaised`. Local
  //                                    row is NOT mutated.
  //
  // Tombstones: an incoming `is_deleted=true` write
  // travels through the same gate. It only soft-deletes the local row
  // when the parent-match (or sentinel) holds; otherwise it queues as
  // a branch like any other concurrent edit.
  //
  // Missing `parent_lamport` / `parent_row_hash` on the inbound wire
  // (peer still on the pre-Phase-A code) cannot match any local row
  // by construction, so the row falls through to step 4 and queues.

  Future<int> _processPatients(
    List<Map<String, dynamic>> records,
    BleMessage message,
  ) async {
    var conflicts = 0;
    // Local capture so Dart can flow-analyse non-null inside the loop;
    // a bare field-access cannot be promoted across `await`.
    final patientsDao = _patientsDao;
    final staffName = (message.payload['senderStaffName'] as String?) ??
        'an unidentified device';
    for (final json in records) {
      try {
        final remoteId = json['patientId'] as String;
        final incomingLamport = (json['lamportTimestamp'] as num).toInt();
        final parentLamport = (json['parentLamport'] as num?)?.toInt();
        final parentRowHash = json['parentRowHash'] as String?;
        final companion = _patientCompanionFromJson(json);
        final existing = await _patientRepo.findById(remoteId);

        if (existing == null) {
          // First sync-arrival on THIS device → stamp syncedAt (clean-insert
          // only; the update/merge paths below leave it untouched). See the
          // syncedAt column doc on the Patients table.
          await _patientRepo
              .create(companion.copyWith(syncedAt: Value(DateTime.now())));
          _conflictNotifier?.captureInsert(
            patientId: remoteId,
            patientName: _patientNameFromJson(json),
            dataType: BleConstants.dataTypePatients,
            sourceDeviceId: message.senderDeviceId,
            sourceStaffName: staffName,
            incomingLamport: incomingLamport,
          );
          _emitDataUpdateApplied(
            table: DigestTable.patients,
            rowId: remoteId,
            lamport: incomingLamport,
            fromDeviceId: message.senderDeviceId,
          );
          continue;
        }

        // Structural-duplicate short-circuit (Bug D, hardware retest
        // 2026-05-19). The Merkle row_request fulfilment path emits a
        // fresh envelope UUID carrying identical row content; the
        // Bug-A messageId dedup misses it. Parent-match then fails
        // because the incoming carries the original create's null
        // parents while local is at the inserted lamport. Detect the
        // case here: same row id, same lamport, same is_deleted, same
        // content hash — skip silently.
        final incomingRowHash = contentHash(_patientContentFields(json));
        final incomingIsDeleted = json['isDeleted'] as bool? ?? false;
        if (patientsDao != null &&
            incomingLamport == existing.lamportTimestamp &&
            incomingIsDeleted == existing.isDeleted) {
          final localHashForDedup =
              await patientsDao.currentContentHash(remoteId);
          if (localHashForDedup != null &&
              localHashForDedup == incomingRowHash) {
            debugPrint('[SYNC_ENGINE] structural duplicate patients/$remoteId '
                'lamport=$incomingLamport — skipping');
            continue;
          }
        }

        // Fast-forward (parent-match).
        if (parentLamport != null &&
            parentRowHash != null &&
            parentLamport == existing.lamportTimestamp &&
            patientsDao != null &&
            parentRowHash == await patientsDao.currentContentHash(remoteId)) {
          await _patientRepo.update(companion);
          _emitDataUpdateApplied(
            table: DigestTable.patients,
            rowId: remoteId,
            lamport: incomingLamport,
            fromDeviceId: message.senderDeviceId,
          );
          continue;
        }

        // Sentinel merge-commit close.
        final localBranches =
            await _conflictQueue.branchesFor('patients', remoteId);
        if (localBranches.isNotEmpty &&
            parentRowHash != null &&
            patientsDao != null) {
          final localHash = await patientsDao.currentContentHash(remoteId);
          if (localHash != null) {
            final sentinel = sentinelHash([
              localHash,
              ...localBranches.map((b) => b.rowHash),
            ]);
            if (parentRowHash == sentinel) {
              await _patientRepo.update(companion);
              await _conflictQueue.clearBranches('patients', remoteId);
              _conflictNotifier?.onRemoteResolution(
                table: 'patients',
                rowId: remoteId,
                sourceDeviceId: message.senderDeviceId,
                incomingLamport: incomingLamport,
              );
              // Phase D telemetry: sentinel-close means the peer's
              // merge-commit just resolved our local branch set for this
              // row. Mirror of `_conflictNotifier.onRemoteResolution`.
              _debugEmitter?.emit(
                eventType: 'conflict_resolved_remote',
                lamport: incomingLamport,
                payload: {
                  'table': 'patients',
                  'row_id': remoteId,
                  'remote_device_id': message.senderDeviceId,
                  'merged_branch_count': localBranches.length,
                },
              );
              _emitDataUpdateApplied(
                table: DigestTable.patients,
                rowId: remoteId,
                lamport: incomingLamport,
                fromDeviceId: message.senderDeviceId,
              );
              continue;
            }
          }
        }

        // Genuine fork — queue as branch.
        conflicts++;
        final rowHash = contentHash(_patientContentFields(json));
        final payloadJson = jsonEncode(json);
        await _conflictQueue.addBranch(
          'patients',
          remoteId,
          BranchPayload(
            rowId: remoteId,
            tableName: 'patients',
            lamport: incomingLamport,
            parentLamport: parentLamport ?? 0,
            parentRowHash: parentRowHash ?? ('0' * 32),
            rowHash: rowHash,
            lastModifiedDeviceId: json['lastModifiedDeviceId'] as String,
            lastModifiedAt: DateTime.parse(json['lastModifiedAt'] as String),
            isDeleted: json['isDeleted'] as bool? ?? false,
            payloadJson: payloadJson,
          ),
        );
        _conflictNotifier?.onConflictRaised(
          table: 'patients',
          rowId: remoteId,
          sourceDeviceId: message.senderDeviceId,
          incomingLamport: incomingLamport,
        );
        // Phase D telemetry: mirror of `onConflictRaised`. `byte_size`
        // is the JSON-encoded length of the inbound row payload — the
        // bandwidth assertions in the harness sum this across all
        // raised events to compare against the flat-resend baseline.
        _debugEmitter?.emit(
          eventType: 'conflict_raised',
          lamport: incomingLamport,
          payload: {
            'table': 'patients',
            'row_id': remoteId,
            'remote_device_id': message.senderDeviceId,
            'parent_lamport': parentLamport,
            'parent_row_hash': parentRowHash,
            'byte_size': utf8.encode(payloadJson).length,
          },
        );
      } catch (e) {
        debugPrint(
            '[SyncEngine] _processPatients: skipping malformed record: $e');
      }
    }
    return conflicts;
  }

  Future<int> _processMedicalRecords(
    List<Map<String, dynamic>> records,
    BleMessage message,
  ) async {
    var conflicts = 0;
    final medicalRecordsDao = _medicalRecordsDao;
    final staffName = (message.payload['senderStaffName'] as String?) ??
        'an unidentified device';
    for (final json in records) {
      try {
        final remoteId = json['recordId'] as String;
        final incomingLamport = (json['lamportTimestamp'] as num).toInt();
        final parentLamport = (json['parentLamport'] as num?)?.toInt();
        final parentRowHash = json['parentRowHash'] as String?;
        final companion = _medicalRecordCompanionFromJson(json);
        final patientId = (json['patientId'] as String?) ?? '';
        final patientName = await _resolvePatientName(patientId);
        final existing = await _recordRepo.findById(remoteId);

        if (existing == null) {
          // First sync-arrival on THIS device → stamp syncedAt (clean-insert
          // only; the update/merge paths below leave it untouched). See the
          // syncedAt column doc on the MedicalRecords table.
          await _recordRepo
              .create(companion.copyWith(syncedAt: Value(DateTime.now())));
          _conflictNotifier?.captureInsert(
            patientId: patientId,
            patientName: patientName,
            dataType: BleConstants.dataTypeMedicalRecords,
            sourceDeviceId: message.senderDeviceId,
            sourceStaffName: staffName,
            incomingLamport: incomingLamport,
          );
          _emitDataUpdateApplied(
            table: DigestTable.medicalRecords,
            rowId: remoteId,
            lamport: incomingLamport,
            fromDeviceId: message.senderDeviceId,
          );
          continue;
        }

        // Structural-duplicate short-circuit (Bug D — see
        // _processPatients for the full rationale). Same row at same
        // lamport with same content hash + is_deleted → skip silently,
        // do not raise a branch via the Merkle row_request fulfilment
        // path's fresh-UUID envelope.
        final incomingRowHash = contentHash(_medicalRecordContentFields(json));
        final incomingIsDeleted = json['isDeleted'] as bool? ?? false;
        if (medicalRecordsDao != null &&
            incomingLamport == existing.lamportTimestamp &&
            incomingIsDeleted == existing.isDeleted) {
          final localHashForDedup =
              await medicalRecordsDao.currentContentHash(remoteId);
          if (localHashForDedup != null &&
              localHashForDedup == incomingRowHash) {
            debugPrint('[SYNC_ENGINE] structural duplicate medical_records/'
                '$remoteId lamport=$incomingLamport — skipping');
            continue;
          }
        }

        // Fast-forward (parent-match).
        if (parentLamport != null &&
            parentRowHash != null &&
            parentLamport == existing.lamportTimestamp &&
            medicalRecordsDao != null &&
            parentRowHash ==
                await medicalRecordsDao.currentContentHash(remoteId)) {
          await _recordRepo.update(companion);
          _emitDataUpdateApplied(
            table: DigestTable.medicalRecords,
            rowId: remoteId,
            lamport: incomingLamport,
            fromDeviceId: message.senderDeviceId,
          );
          continue;
        }

        // Sentinel merge-commit close.
        final localBranches =
            await _conflictQueue.branchesFor('medical_records', remoteId);
        if (localBranches.isNotEmpty &&
            parentRowHash != null &&
            medicalRecordsDao != null) {
          final localHash =
              await medicalRecordsDao.currentContentHash(remoteId);
          if (localHash != null) {
            final sentinel = sentinelHash([
              localHash,
              ...localBranches.map((b) => b.rowHash),
            ]);
            if (parentRowHash == sentinel) {
              await _recordRepo.update(companion);
              await _conflictQueue.clearBranches('medical_records', remoteId);
              _conflictNotifier?.onRemoteResolution(
                table: 'medical_records',
                rowId: remoteId,
                sourceDeviceId: message.senderDeviceId,
                incomingLamport: incomingLamport,
              );
              // Phase D telemetry — see _processPatients for rationale.
              _debugEmitter?.emit(
                eventType: 'conflict_resolved_remote',
                lamport: incomingLamport,
                payload: {
                  'table': 'medical_records',
                  'row_id': remoteId,
                  'remote_device_id': message.senderDeviceId,
                  'merged_branch_count': localBranches.length,
                },
              );
              _emitDataUpdateApplied(
                table: DigestTable.medicalRecords,
                rowId: remoteId,
                lamport: incomingLamport,
                fromDeviceId: message.senderDeviceId,
              );
              continue;
            }
          }
        }

        // Genuine fork — queue as branch.
        conflicts++;
        final rowHash = contentHash(_medicalRecordContentFields(json));
        final payloadJson = jsonEncode(json);
        await _conflictQueue.addBranch(
          'medical_records',
          remoteId,
          BranchPayload(
            rowId: remoteId,
            tableName: 'medical_records',
            lamport: incomingLamport,
            parentLamport: parentLamport ?? 0,
            parentRowHash: parentRowHash ?? ('0' * 32),
            rowHash: rowHash,
            lastModifiedDeviceId: json['lastModifiedDeviceId'] as String,
            lastModifiedAt: DateTime.parse(json['lastModifiedAt'] as String),
            isDeleted: json['isDeleted'] as bool? ?? false,
            payloadJson: payloadJson,
          ),
        );
        _conflictNotifier?.onConflictRaised(
          table: 'medical_records',
          rowId: remoteId,
          sourceDeviceId: message.senderDeviceId,
          incomingLamport: incomingLamport,
        );
        // Phase D telemetry — see _processPatients for rationale.
        _debugEmitter?.emit(
          eventType: 'conflict_raised',
          lamport: incomingLamport,
          payload: {
            'table': 'medical_records',
            'row_id': remoteId,
            'remote_device_id': message.senderDeviceId,
            'parent_lamport': parentLamport,
            'parent_row_hash': parentRowHash,
            'byte_size': utf8.encode(payloadJson).length,
          },
        );
      } catch (e) {
        debugPrint(
          '[SyncEngine] _processMedicalRecords: skipping malformed record: $e',
        );
      }
    }
    return conflicts;
  }

  /// Vital signs are a G-Set. Any inbound write that
  /// collides with an existing `vital_id` is rejected silently; a
  /// `corrects_vital_id` correction is just another G-Set insert,
  /// rejected only if the *correction's* own id is already present.
  Future<int> _processVitalSigns(
    List<Map<String, dynamic>> records,
    BleMessage message,
  ) async {
    final staffName = (message.payload['senderStaffName'] as String?) ??
        'an unidentified device';
    for (final json in records) {
      try {
        final remoteId = json['vitalId'] as String;
        final incomingLamport = (json['lamportTimestamp'] as num).toInt();
        final companion = _vitalSignCompanionFromJson(json);
        final patientId = (json['patientId'] as String?) ?? '';
        final patientName = await _resolvePatientName(patientId);

        // First sync-arrival on THIS device → stamp syncedAt (G-Set insert
        // only; the tombstone fast-forward below leaves it untouched). See the
        // syncedAt column doc on the VitalSigns table.
        final result = await _vitalRepo.insertIfAbsent(
            companion.copyWith(syncedAt: Value(DateTime.now())));
        if (result is VitalSignRejected) {
          // G-Set: edits on an existing vital are rejected — EXCEPT a
          // soft-delete tombstone, which is the one legal one-way
          // transition. Apply it when it is strictly newer than our local
          // row, so a delete converges instead of leaving the two sides'
          // roots permanently mismatched (which would make manifest sync
          // re-run forever).
          final incomingDeleted = (json['isDeleted'] as bool?) ?? false;
          if (incomingDeleted) {
            final local = await _vitalRepo.findById(remoteId);
            if (local != null &&
                !local.isDeleted &&
                incomingLamport > local.lamportTimestamp) {
              await _vitalRepo.softDelete(
                remoteId,
                lastModifiedAt:
                    DateTime.parse(json['lastModifiedAt'] as String),
                lamportTimestamp: incomingLamport,
                lastModifiedDeviceId:
                    (json['lastModifiedDeviceId'] as String?) ??
                        message.senderDeviceId,
              );
              debugPrint('[SyncEngine] applied vital tombstone $remoteId '
                  '(lamport $incomingLamport) — converging');
              continue;
            }
          }
          debugPrint(
            '[SyncEngine] rejected vital_signs edit on existing $remoteId '
            '(immutable G-Set row)',
          );
          continue;
        }
        _conflictNotifier?.captureInsert(
          patientId: patientId,
          patientName: patientName,
          dataType: BleConstants.dataTypeVitalSigns,
          sourceDeviceId: message.senderDeviceId,
          sourceStaffName: staffName,
          incomingLamport: incomingLamport,
        );
        _emitDataUpdateApplied(
          table: DigestTable.vitalSigns,
          rowId: remoteId,
          lamport: incomingLamport,
          fromDeviceId: message.senderDeviceId,
        );
      } catch (e) {
        debugPrint(
          '[SyncEngine] _processVitalSigns: skipping malformed record: $e',
        );
      }
    }
    // Vitals never count as conflicts — by construction they cannot fork.
    return 0;
  }

  /// Content-hash field map for an inbound patient JSON payload. Must
  /// match `PatientsDao._contentFields` byte-for-byte — see the
  /// docstring on that method for the field list + serialisation rules.
  Map<String, String?> _patientContentFields(Map<String, dynamic> j) {
    String? s(Object? v) => v as String?;
    String date(Object? v) =>
        DateTime.parse(v as String).toUtc().toIso8601String();
    return <String, String?>{
      'first_name': j['firstName'] as String? ?? '',
      'last_name': j['lastName'] as String? ?? '',
      'date_of_birth': date(j['dateOfBirth']),
      'gender': j['gender'] as String? ?? '',
      'phone_number': s(j['phoneNumber']),
      'emergency_contact': s(j['emergencyContact']),
      'blood_type': s(j['bloodType']),
      'allergies': s(j['allergies']),
      'chronic_conditions': s(j['chronicConditions']),
      'admission_notes': s(j['admissionNotes']),
      'registration_date': date(j['registrationDate']),
      'current_ward': s(j['currentWard']),
      'assigned_doctor': s(j['assignedDoctor']),
    };
  }

  /// Content-hash field map for an inbound medical-record JSON payload.
  /// Must match `MedicalRecordsDao._contentFields` byte-for-byte.
  Map<String, String?> _medicalRecordContentFields(Map<String, dynamic> j) {
    String date(Object? v) =>
        DateTime.parse(v as String).toUtc().toIso8601String();
    return <String, String?>{
      'patient_id': j['patientId'] as String? ?? '',
      'record_date': date(j['recordDate']),
      'record_type': j['recordType'] as String? ?? '',
      'record_data': j['recordData'] as String? ?? '',
      'recorded_by': j['recordedBy'] as String? ?? '',
      'recorded_by_role': j['recordedByRole'] as String? ?? '',
      'severity': j['severity'] as String?,
      'status': j['status'] as String? ?? '',
    };
  }

  Future<String> _resolvePatientName(String patientId) async {
    if (patientId.isEmpty) return '(unknown)';
    final p = await _patientRepo.findById(patientId);
    if (p == null) return '(unknown)';
    return '${p.firstName} ${p.lastName}';
  }

  String _patientNameFromJson(
    Map<String, dynamic> json, {
    String fallback = '(unknown)',
  }) {
    final first = json['firstName'] as String?;
    final last = json['lastName'] as String?;
    if (first == null && last == null) return fallback;
    return '${first ?? ''} ${last ?? ''}'.trim();
  }

  Future<int> _sendLocalDelta(
    String peerDeviceId,
    String localDeviceId,
  ) async {
    var sent = 0;
    // Phase D telemetry: sum of JSON-encoded bytes across every
    // outbound data_update message in this flush. Folded into the
    // `data_update_sent` emit so the bandwidth assertion can compare
    // against the flat-resend baseline.
    var totalBytes = 0;
    final lastAcked = await _syncRepo.getLastAckedLamport(peerDeviceId);
    final staffName = await _staffNameProvider();

    // The incremental path ships only rows above `lastAcked`. Manifest
    // set-diff recovers older divergent rows with `batch_row_request`,
    // without re-sending the whole table.
    final patients = await _patientRepo.getModifiedAfterLamport(lastAcked);
    final vitals = await _vitalRepo.getModifiedAfterLamport(lastAcked);
    final records = await _recordRepo.getModifiedAfterLamport(lastAcked);
    int maxRowLamport(Iterable<int> ls) =>
        ls.isEmpty ? -1 : ls.reduce((a, b) => a > b ? a : b);
    debugPrint(
      '[SYNC_ENGINE] _sendLocalDelta peer=$peerDeviceId '
      'lastAcked=$lastAcked localClock=${_clock.current} '
      'patients=${patients.length} '
      'vitals=${vitals.length} '
      'records=${records.length} '
      'maxRowLamport(p/v/r)='
      '${maxRowLamport(patients.map((e) => e.lamportTimestamp))}/'
      '${maxRowLamport(vitals.map((e) => e.lamportTimestamp))}/'
      '${maxRowLamport(records.map((e) => e.lamportTimestamp))}',
    );
    for (final batch
        in byteBoundedBatches(patients.map(_patientToJson).toList())) {
      final msg = BleMessage(
        messageId: UuidGenerator.generate(),
        messageType: BleConstants.messageTypeDataUpdate,
        senderDeviceId: localDeviceId,
        senderLamportClock: _clock.current,
        timestamp: DateTime.now(),
        ttl: AppConstants.messageTtlDefault,
        hopCount: 0,
        payload: {
          'dataType': BleConstants.dataTypePatients,
          'operation': BleConstants.operationUpdate,
          'records': batch,
          'senderStaffName': staffName,
        },
      );
      totalBytes += utf8.encode(jsonEncode(msg.toJson())).length;
      await _transport.sendMessage(peerDeviceId, msg);
      sent += batch.length;
      // Side-channel: per-row local-write hook for the scenario
      // runtime. Lamport on the event is the row's own stamp (the
      // value the receiver indexes against), not the per-message
      // envelope tick. See [LocalWriteEvent].
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (final p in batch) {
        _localWritesCtrl.add(LocalWriteEvent(
          table: DigestTable.patients,
          rowId: p['patientId'] as String,
          lamport: p['lamportTimestamp'] as int,
          wallTimeMs: nowMs,
        ));
      }
    }

    for (final batch in byteBoundedBatches(vitals.map(_vitalToJson).toList())) {
      final msg = BleMessage(
        messageId: UuidGenerator.generate(),
        messageType: BleConstants.messageTypeDataUpdate,
        senderDeviceId: localDeviceId,
        senderLamportClock: _clock.current,
        timestamp: DateTime.now(),
        ttl: AppConstants.messageTtlDefault,
        hopCount: 0,
        payload: {
          'dataType': BleConstants.dataTypeVitalSigns,
          'operation': BleConstants.operationUpdate,
          'records': batch,
          'senderStaffName': staffName,
        },
      );
      totalBytes += utf8.encode(jsonEncode(msg.toJson())).length;
      await _transport.sendMessage(peerDeviceId, msg);
      sent += batch.length;
      // Side-channel: per-row local-write hook. See [LocalWriteEvent].
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (final v in batch) {
        _localWritesCtrl.add(LocalWriteEvent(
          table: DigestTable.vitalSigns,
          rowId: v['vitalId'] as String,
          lamport: v['lamportTimestamp'] as int,
          wallTimeMs: nowMs,
        ));
      }
    }

    for (final batch
        in byteBoundedBatches(records.map(_medicalRecordToJson).toList())) {
      final msg = BleMessage(
        messageId: UuidGenerator.generate(),
        messageType: BleConstants.messageTypeDataUpdate,
        senderDeviceId: localDeviceId,
        senderLamportClock: _clock.current,
        timestamp: DateTime.now(),
        ttl: AppConstants.messageTtlDefault,
        hopCount: 0,
        payload: {
          'dataType': BleConstants.dataTypeMedicalRecords,
          'operation': BleConstants.operationUpdate,
          'records': batch,
          'senderStaffName': staffName,
        },
      );
      totalBytes += utf8.encode(jsonEncode(msg.toJson())).length;
      await _transport.sendMessage(peerDeviceId, msg);
      sent += batch.length;
      // Side-channel: per-row local-write hook. See [LocalWriteEvent].
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      for (final r in batch) {
        _localWritesCtrl.add(LocalWriteEvent(
          table: DigestTable.medicalRecords,
          rowId: r['recordId'] as String,
          lamport: r['lamportTimestamp'] as int,
          wallTimeMs: nowMs,
        ));
      }
    }

    // ── Step 7: hint-only watermark advance ─────────────────────────────
    // Post-Step-7 the watermark is *only* advanced from rows this
    // phone has just transmitted, never from the ack's
    // `highestLamportSeen` (see `docs/sync-design-evolution.md` §2.3
    // for the trap that motivated this change). The watermark is now
    // a per-peer "I have shipped at least up to this lamport" hint
    // used to skip work on the next incremental flush. Correctness
    // belongs to the digest layer; this is purely an efficiency
    // optimisation — and must therefore be monotonic, hence reuse
    // of the repo's existing monotonic-write guard.
    int maxSeen = -1;
    for (final p in patients) {
      if (p.lamportTimestamp > maxSeen) maxSeen = p.lamportTimestamp;
    }
    for (final v in vitals) {
      if (v.lamportTimestamp > maxSeen) maxSeen = v.lamportTimestamp;
    }
    for (final r in records) {
      if (r.lamportTimestamp > maxSeen) maxSeen = r.lamportTimestamp;
    }
    if (maxSeen > 0) {
      await _syncRepo.updateLastAckedLamport(peerDeviceId, maxSeen);
    }

    await _clock.persist();

    // Phase-3 test-harness hook: when running under a debug build that
    // wired a `DebugEventEmitter`, surface a `data_update_sent` event
    // tagged with the active test_id/step. No-op in production and in
    // unit tests that don't opt in (emitter is null).
    if (sent > 0) {
      _debugEmitter?.emit(
        eventType: 'data_update_sent',
        lamport: _clock.current,
        payload: {
          'peer_device_id': peerDeviceId,
          'records_sent': sent,
          'patients': patients.length,
          'vitals': vitals.length,
          'records': records.length,
          // Phase D telemetry: total JSON-encoded bytes across every
          // data_update emitted in this flush. Drives the bandwidth
          // assertion `MerkleBandwidthRatio` in the harness.
          'byte_size': totalBytes,
        },
      );
    }
    return sent;
  }

  Future<String> _requireLocalDeviceId() async {
    final meta = await _syncRepo.getDeviceMetadata();
    if (meta == null) {
      throw StateError('Device metadata is not initialized');
    }
    return meta.deviceId;
  }

  // Bug A receive-side dedup table. The ESP32 has its own messageId
  // dedup on the forwarding path, but that doesn't help us against the
  // sync_request → queue-flush replay pattern: every flush emits the
  // SAME messageId to the same phone. Keep a bounded LRU of recently-
  // processed inbound ids and short-circuit duplicates at the door.
  //
  // 200 entries × 10 minutes is plenty for the smoke-test scale and
  // doesn't grow without bound. LinkedHashMap preserves insertion
  // order so we evict the oldest entry when over capacity.
  final LinkedHashMap<String, DateTime> _recentInboundMessageIds =
      LinkedHashMap<String, DateTime>();
  static const int _recentInboundMessageIdCapacity = 200;
  static const Duration _recentInboundMessageIdTtl = Duration(minutes: 10);

  bool _rememberInboundMessageId(String messageId) {
    final now = DateTime.now();
    _recentInboundMessageIds.removeWhere(
      (_, seenAt) => now.difference(seenAt) > _recentInboundMessageIdTtl,
    );
    if (_recentInboundMessageIds.containsKey(messageId)) {
      return false;
    }
    _recentInboundMessageIds[messageId] = now;
    while (_recentInboundMessageIds.length > _recentInboundMessageIdCapacity) {
      _recentInboundMessageIds.remove(_recentInboundMessageIds.keys.first);
    }
    return true;
  }

  Map<String, dynamic> _patientToJson(Patient p) => {
        'patientId': p.patientId,
        'firstName': p.firstName,
        'lastName': p.lastName,
        'dateOfBirth': p.dateOfBirth.toIso8601String(),
        'gender': p.gender,
        'phoneNumber': p.phoneNumber,
        'emergencyContact': p.emergencyContact,
        'bloodType': p.bloodType,
        'allergies': p.allergies,
        'chronicConditions': p.chronicConditions,
        'admissionNotes': p.admissionNotes,
        'registrationDate': p.registrationDate.toIso8601String(),
        'currentWard': p.currentWard,
        'assignedDoctor': p.assignedDoctor,
        'lamportTimestamp': p.lamportTimestamp,
        'originDeviceId': p.originDeviceId,
        'lastModifiedDeviceId': p.lastModifiedDeviceId,
        'lastModifiedAt': p.lastModifiedAt.toIso8601String(),
        'isDeleted': p.isDeleted,
        // Parent-match pointers. Null only for rows migrated
        // from schema v3 before the editor first touched them. Peers
        // running pre-Phase-A code ignore the unknown keys; peers on
        // Phase A use them to fast-forward vs. queue a branch.
        'parentLamport': p.parentLamport,
        'parentRowHash': p.parentRowHash,
        // Schema v4 removed the patient `version` field and legacy wire
        // pin; v3 peers are no longer supported.
      };

  PatientsCompanion _patientCompanionFromJson(Map<String, dynamic> j) {
    return PatientsCompanion(
      patientId: Value(j['patientId'] as String),
      firstName: Value(j['firstName'] as String),
      lastName: Value(j['lastName'] as String),
      dateOfBirth: Value(DateTime.parse(j['dateOfBirth'] as String)),
      gender: Value(j['gender'] as String),
      phoneNumber: Value(j['phoneNumber'] as String?),
      emergencyContact: Value(j['emergencyContact'] as String?),
      bloodType: Value(j['bloodType'] as String?),
      allergies: Value(j['allergies'] as String?),
      chronicConditions: Value(j['chronicConditions'] as String?),
      admissionNotes: Value(j['admissionNotes'] as String?),
      registrationDate: Value(DateTime.parse(j['registrationDate'] as String)),
      currentWard: Value(j['currentWard'] as String?),
      assignedDoctor: Value(j['assignedDoctor'] as String?),
      lamportTimestamp: Value((j['lamportTimestamp'] as num).toInt()),
      originDeviceId: Value(j['originDeviceId'] as String),
      lastModifiedDeviceId: Value(j['lastModifiedDeviceId'] as String),
      lastModifiedAt: Value(DateTime.parse(j['lastModifiedAt'] as String)),
      isDeleted: Value(j['isDeleted'] as bool? ?? false),
      // Carry parent-match pointers through to the row. Absent on the
      // wire ⇒ `Value.absent()` so the DAO's existing column default
      // applies (NULL, treated as "unmatchable parent" by the detector).
      parentLamport: j['parentLamport'] == null
          ? const Value.absent()
          : Value((j['parentLamport'] as num).toInt()),
      parentRowHash: j['parentRowHash'] == null
          ? const Value.absent()
          : Value(j['parentRowHash'] as String),
      // `version` dropped from patients table in v4 (Phase A) — ignored.
    );
  }

  Map<String, dynamic> _vitalToJson(VitalSign v) => {
        'vitalId': v.vitalId,
        'patientId': v.patientId,
        'measurementTime': v.measurementTime.toIso8601String(),
        'temperature': v.temperature,
        'heartRate': v.heartRate,
        'systolicBp': v.systolicBp,
        'diastolicBp': v.diastolicBp,
        'respiratoryRate': v.respiratoryRate,
        'oxygenSaturation': v.oxygenSaturation,
        'measuredBy': v.measuredBy,
        'notes': v.notes,
        'lamportTimestamp': v.lamportTimestamp,
        'originDeviceId': v.originDeviceId,
        'lastModifiedDeviceId': v.lastModifiedDeviceId,
        'lastModifiedAt': v.lastModifiedAt.toIso8601String(),
        'isDeleted': v.isDeleted,
        // G-Set correction reference. Null for
        // ordinary measurements; non-null when this row supersedes
        // [correctsVitalId]. Peers running pre-Phase-A code ignore the
        // unknown key.
        'correctsVitalId': v.correctsVitalId,
        // `version` was dropped from vital_signs in schema v6
        // because vital signs are a G-Set. The legacy-field cleanup also
        // dropped the wire pin — v5 peers are
        // no longer supported now that Phase A has fully landed.
      };

  VitalSignsCompanion _vitalSignCompanionFromJson(Map<String, dynamic> j) {
    return VitalSignsCompanion(
      vitalId: Value(j['vitalId'] as String),
      patientId: Value(j['patientId'] as String),
      measurementTime: Value(DateTime.parse(j['measurementTime'] as String)),
      temperature: Value((j['temperature'] as num?)?.toDouble()),
      heartRate: Value((j['heartRate'] as num?)?.toInt()),
      systolicBp: Value((j['systolicBp'] as num?)?.toInt()),
      diastolicBp: Value((j['diastolicBp'] as num?)?.toInt()),
      respiratoryRate: Value((j['respiratoryRate'] as num?)?.toInt()),
      oxygenSaturation: Value((j['oxygenSaturation'] as num?)?.toInt()),
      measuredBy: Value(j['measuredBy'] as String),
      notes: Value(j['notes'] as String?),
      lamportTimestamp: Value((j['lamportTimestamp'] as num).toInt()),
      originDeviceId: Value(j['originDeviceId'] as String),
      lastModifiedDeviceId: Value(j['lastModifiedDeviceId'] as String),
      lastModifiedAt: Value(DateTime.parse(j['lastModifiedAt'] as String)),
      isDeleted: Value(j['isDeleted'] as bool? ?? false),
      // Carry G-Set correction reference through to the row. Absent on
      // the wire ⇒ `Value.absent()` so the column defaults to NULL.
      correctsVitalId: j['correctsVitalId'] == null
          ? const Value.absent()
          : Value(j['correctsVitalId'] as String),
      // `version` dropped from vital_signs table in v6 when G-Set handling
      // landed — ignored on inbound.
    );
  }

  Map<String, dynamic> _medicalRecordToJson(MedicalRecord r) => {
        'recordId': r.recordId,
        'patientId': r.patientId,
        'recordDate': r.recordDate.toIso8601String(),
        'recordType': r.recordType,
        'recordData': r.recordData,
        'recordedBy': r.recordedBy,
        'recordedByRole': r.recordedByRole,
        'severity': r.severity,
        'status': r.status,
        'lamportTimestamp': r.lamportTimestamp,
        'originDeviceId': r.originDeviceId,
        'lastModifiedDeviceId': r.lastModifiedDeviceId,
        'lastModifiedAt': r.lastModifiedAt.toIso8601String(),
        'isDeleted': r.isDeleted,
        // Parent-match pointers. See `_patientToJson` for
        // rationale.
        'parentLamport': r.parentLamport,
        'parentRowHash': r.parentRowHash,
        // Schema v5 removed the medical-record `version` field and legacy
        // wire pin; v4 peers are no longer supported.
      };

  MedicalRecordsCompanion _medicalRecordCompanionFromJson(
    Map<String, dynamic> j,
  ) {
    return MedicalRecordsCompanion(
      recordId: Value(j['recordId'] as String),
      patientId: Value(j['patientId'] as String),
      recordDate: Value(DateTime.parse(j['recordDate'] as String)),
      recordType: Value(j['recordType'] as String),
      recordData: Value(j['recordData'] as String),
      recordedBy: Value(j['recordedBy'] as String),
      recordedByRole: Value(j['recordedByRole'] as String),
      severity: Value(j['severity'] as String?),
      status: Value(j['status'] as String),
      lamportTimestamp: Value((j['lamportTimestamp'] as num).toInt()),
      originDeviceId: Value(j['originDeviceId'] as String),
      lastModifiedDeviceId: Value(j['lastModifiedDeviceId'] as String),
      lastModifiedAt: Value(DateTime.parse(j['lastModifiedAt'] as String)),
      isDeleted: Value(j['isDeleted'] as bool? ?? false),
      // Carry parent-match pointers through. See `_patientCompanionFromJson`.
      parentLamport: j['parentLamport'] == null
          ? const Value.absent()
          : Value((j['parentLamport'] as num).toInt()),
      parentRowHash: j['parentRowHash'] == null
          ? const Value.absent()
          : Value(j['parentRowHash'] as String),
      // `version` dropped from medical_records table in v5 (Phase A
      // medical-record parent matching) — ignored on inbound.
    );
  }

  /// Internal helper: fire a [DataUpdateEvent] for a successfully
  /// applied inbound row. Called from the three table-specific
  /// `_processX` methods at every apply-success site (clean-insert,
  /// parent-match fast-forward, sentinel merge-commit close). Wall
  /// time is captured here so callers don't have to thread it.
  void _emitDataUpdateApplied({
    required String table,
    required String rowId,
    required int lamport,
    required String fromDeviceId,
  }) {
    _dataUpdatesCtrl.add(DataUpdateEvent(
      table: table,
      rowId: rowId,
      lamport: lamport,
      wallTimeMs: DateTime.now().millisecondsSinceEpoch,
      fromDeviceId: fromDeviceId,
    ));
  }

  /// Close the side-channel broadcast streams. Idempotent and safe
  /// to call from a test teardown even when no listener ever
  /// attached. The engine has no other long-lived owned resources
  /// (the DB / transport / clock are all injected and disposed by
  /// the caller).
  Future<void> dispose() async {
    if (!_localWritesCtrl.isClosed) {
      await _localWritesCtrl.close();
    }
    if (!_dataUpdatesCtrl.isClosed) {
      await _dataUpdatesCtrl.close();
    }
    if (!_digestAnnouncedCtrl.isClosed) {
      await _digestAnnouncedCtrl.close();
    }
  }
}

/// No-op stand-in for [ConflictQueueService] used when an engine
/// instance is created without a real queue wired in. The legacy
/// `digest_test` constructions and a few isolated unit tests don't
/// exercise the conflict path; using this lets them keep their
/// minimal setup without dragging in DAOs for tables they never read.
///
/// All inbound writes that *would* queue a branch silently fall
/// through. Tests that care about branching always inject a real
/// service (see `sync_engine_parent_match_test.dart`).
class _NoopConflictQueueService implements ConflictQueueService {
  @override
  Future<void> addBranch(
    String tableName,
    String rowId,
    BranchPayload payload,
  ) async {}

  @override
  Future<List<ConflictBranch>> branchesFor(
    String tableName,
    String rowId,
  ) async =>
      const [];

  @override
  Future<void> clearBranches(String tableName, String rowId) async {}

  @override
  Future<int> totalCount() async => 0;

  @override
  Stream<int> totalCountStream() => Stream<int>.value(0);

  @override
  Future<List<ConflictBranchSummary>> listSummaries({String? table}) async =>
      const [];

  @override
  Stream<List<ConflictBranchSummary>> listSummariesStream({String? table}) =>
      Stream<List<ConflictBranchSummary>>.value(const []);
}
