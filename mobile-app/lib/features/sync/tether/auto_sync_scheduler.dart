import 'dart:async';

import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/conflict_reconciler.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';

/// Drives outbound sync against the currently tethered peer via two
/// triggers, both feeding the same [SyncEngine.performSync] code path:
///
/// - **Event-driven** (primary): Drift table-update stream → debounced
///   flush ~3 s after a local write. Snappy propagation when the tether
///   is healthy.
/// - **Periodic safety-net**: timer fires every ~2 min while a peer is
///   set, forcing a sync regardless of local activity. Catches missed
///   change events, dropped notifications, or any inbound `data_update`
///   that didn't get acked cleanly.
///
/// A single `_isFlushing` guard serialises both paths so two flushes
/// can't overlap (and so the inbound-write feedback from
/// `processDataUpdate` doesn't trigger another outbound flush).
class AutoSyncScheduler {
  final AppDatabase _db;
  final SyncEngine _syncEngine;
  final ConflictReconciler? _reconciler;
  final Duration _debounce;
  final Duration _periodicInterval;
  final int _digestPeriodicEvery;
  final int _reconcileEvery;

  /// Tables whose writes should trigger a flush. Excludes sync_logs,
  /// device_metadata, and message_queue — those are written by the sync
  /// flow itself and would cause an infinite re-flush loop.
  static const _watchedTables = {'patients', 'vital_signs', 'medical_records'};

  StreamSubscription<Set<TableUpdate>>? _subscription;
  Timer? _debounceTimer;
  Timer? _periodicTimer;
  String? _activePeerId;
  bool _isFlushing = false;
  // Counter for digest-announce cadence on the periodic tick. Reset
  // every time `setActivePeer` switches peers so a freshly-attached
  // peer doesn't get a digest mid-cycle simply because the previous
  // peer happened to be late in its window.
  int _periodicTickCount = 0;

  AutoSyncScheduler({
    required AppDatabase db,
    required SyncEngine syncEngine,
    ConflictReconciler? reconciler,
    Duration debounce = const Duration(seconds: 3),
    Duration periodicInterval = const Duration(minutes: 2),
    int digestPeriodicEvery = AppConstants.digestPeriodicEvery,
    int reconcileEvery = AppConstants.reconcileEveryNRounds,
  })  : _db = db,
        _syncEngine = syncEngine,
        _reconciler = reconciler,
        _debounce = debounce,
        _periodicInterval = periodicInterval,
        _digestPeriodicEvery = digestPeriodicEvery,
        _reconcileEvery = reconcileEvery;

  void start() {
    _subscription = _db
        .tableUpdates(const TableUpdateQuery.any())
        .where(_isUserDataChange)
        .listen(_onChange);
    debugPrint('[AUTO_SYNC] started (debounce=${_debounce.inSeconds}s, '
        'periodic=${_periodicInterval.inSeconds}s)');
  }

  /// Inform the scheduler which peer is currently tethered. Passing null
  /// (after a disconnect) cancels the debounce + periodic timers.
  void setActivePeer(String? peerId) {
    if (_activePeerId == peerId) return;
    debugPrint('[AUTO_SYNC] active peer: $_activePeerId → $peerId');
    _activePeerId = peerId;
    _periodicTickCount = 0;
    if (peerId == null) {
      _debounceTimer?.cancel();
      _stopPeriodic();
    } else {
      _startPeriodic();
    }
  }

  void _startPeriodic() {
    _periodicTimer?.cancel();
    _periodicTimer = Timer.periodic(_periodicInterval, (_) async {
      if (_activePeerId == null) return;
      debugPrint('[AUTO_SYNC] periodic tick — flushing');
      await _flush();
      _periodicTickCount++;
      // Anti-entropy cadence: announce a digest every Nth tick so
      // steady-state divergence (anything the incremental delta path
      // missed) is detected within bounded time. See
      // docs/sync-design-evolution.md §3.4.
      if (_digestPeriodicEvery > 0 &&
          _periodicTickCount % _digestPeriodicEvery == 0 &&
          _activePeerId != null) {
        try {
          debugPrint('[AUTO_SYNC] periodic tick #$_periodicTickCount — '
              'announcing digest to $_activePeerId');
          await _syncEngine.announceDigest(_activePeerId!);
        } catch (e, st) {
          debugPrint('[AUTO_SYNC] digest announce failed: $e\n$st');
        }
      }
      // Conflict-pending cache reconciliation. Runs at
      // the same cadence point as the digest but independently — even
      // if no peer is attached at tick time the local cache is worth
      // healing. Errors are logged but never propagate; this is a
      // safety net, not a critical path.
      final reconciler = _reconciler;
      if (reconciler != null &&
          _reconcileEvery > 0 &&
          _periodicTickCount % _reconcileEvery == 0) {
        try {
          final corrected = await reconciler.reconcileAll();
          if (corrected > 0) {
            debugPrint('[AUTO_SYNC] periodic tick #$_periodicTickCount — '
                'reconciler corrected $corrected row(s)');
          }
        } catch (e, st) {
          debugPrint('[AUTO_SYNC] reconcile failed: $e\n$st');
        }
      }
    });
  }

  void _stopPeriodic() {
    _periodicTimer?.cancel();
    _periodicTimer = null;
  }

  bool _isUserDataChange(Set<TableUpdate> updates) {
    return updates.any((u) => _watchedTables.contains(u.table));
  }

  void _onChange(Set<TableUpdate> updates) {
    if (_activePeerId == null) {
      debugPrint(
        '[AUTO_SYNC] change on ${updates.map((u) => u.table).toList()} '
        'but no active peer — deferring (will flush on next connect)',
      );
      return;
    }
    if (_isFlushing) {
      // Suppress feedback from rows we just wrote during processDataUpdate
      // and from sync_logs writes inside performSync.
      return;
    }
    debugPrint(
      '[AUTO_SYNC] change on ${updates.map((u) => u.table).toList()} '
      '— debouncing for ${_debounce.inSeconds}s',
    );
    _debounceTimer?.cancel();
    _debounceTimer = Timer(_debounce, _flush);
  }

  Future<void> _flush() async {
    final peerId = _activePeerId;
    if (peerId == null) return;
    if (_isFlushing) return;
    _isFlushing = true;
    try {
      debugPrint('[AUTO_SYNC] flushing to $peerId');
      final summary = await _syncEngine.performSync(peerId);
      debugPrint(
        '[AUTO_SYNC] flush done — sent=${summary.recordsSent} '
        'recv=${summary.recordsReceived}',
      );
    } catch (e, st) {
      debugPrint('[AUTO_SYNC] flush failed: $e\n$st');
    } finally {
      _isFlushing = false;
    }
  }

  Future<void> dispose() async {
    _debounceTimer?.cancel();
    _stopPeriodic();
    await _subscription?.cancel();
    _subscription = null;
  }
}
