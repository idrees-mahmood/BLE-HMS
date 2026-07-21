import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/sync_engine.dart';
import 'package:hms_offline/features/sync/tether/auto_sync_scheduler.dart';
import 'package:mockito/annotations.dart';
import 'package:mockito/mockito.dart';

import 'auto_sync_scheduler_test.mocks.dart';

@GenerateMocks([SyncEngine])
void main() {
  late AppDatabase db;
  late MockSyncEngine engine;
  late AutoSyncScheduler scheduler;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    engine = MockSyncEngine();
    when(engine.performSync(any)).thenAnswer(
      (_) async => const SyncSummary(
        peerDeviceId: 'p',
        recordsSent: 0,
        recordsReceived: 0,
        conflictsResolved: 0,
      ),
    );
    when(engine.announceDigest(any)).thenAnswer((_) async {});
    scheduler = AutoSyncScheduler(
      db: db,
      syncEngine: engine,
      debounce: const Duration(milliseconds: 50),
      periodicInterval: const Duration(milliseconds: 200),
    );
    scheduler.start();
  });

  tearDown(() async {
    await scheduler.dispose();
    await db.close();
  });

  test('periodic timer fires while activePeer is set', () async {
    scheduler.setActivePeer('p1');
    // Wait long enough for at least 2 periodic ticks (200 ms each).
    await Future<void>.delayed(const Duration(milliseconds: 500));
    verify(engine.performSync('p1')).called(greaterThanOrEqualTo(2));
  });

  test('periodic timer pauses after setActivePeer(null)', () async {
    scheduler.setActivePeer('p1');
    await Future<void>.delayed(const Duration(milliseconds: 250));
    // Drain the calls accumulated while peer was set.
    verify(engine.performSync(any));

    scheduler.setActivePeer(null);
    await Future<void>.delayed(const Duration(milliseconds: 500));

    // After clearing the peer, no further performSync should fire.
    verifyNever(engine.performSync(any));
  });

  group('periodic digest announce (Step 5 cadence)', () {
    /// Build a scheduler with a custom digest cadence so the test can
    /// drive the counter without waiting for the production every-5
    /// default.
    AutoSyncScheduler buildScheduler(int every) {
      final s = AutoSyncScheduler(
        db: db,
        syncEngine: engine,
        debounce: const Duration(milliseconds: 50),
        periodicInterval: const Duration(milliseconds: 100),
        digestPeriodicEvery: every,
      );
      s.start();
      return s;
    }

    test('does NOT announce on every tick — only every Nth', () async {
      await scheduler.dispose();
      scheduler = buildScheduler(3);
      scheduler.setActivePeer('p1');

      // Wait for ~5 ticks: 5 × 100 ms = 500 ms; one extra to make
      // counts deterministic across timer jitter.
      await Future<void>.delayed(const Duration(milliseconds: 550));

      // performSync runs every tick; announceDigest only on tick #3.
      // Allow a small range to absorb timer jitter at the boundary.
      verify(engine.performSync('p1')).called(greaterThanOrEqualTo(3));
      verify(engine.announceDigest('p1'))
          .called(inInclusiveRange(1, 2));
    });

    test('announces every tick when digestPeriodicEvery=1', () async {
      await scheduler.dispose();
      scheduler = buildScheduler(1);
      scheduler.setActivePeer('p1');

      await Future<void>.delayed(const Duration(milliseconds: 350));

      // Should announce on every tick. ≥3 in 350 ms with 100 ms
      // period; allow some jitter at the edges.
      verify(engine.announceDigest('p1')).called(greaterThanOrEqualTo(2));
    });

    test('disables announce entirely when digestPeriodicEvery=0', () async {
      await scheduler.dispose();
      scheduler = buildScheduler(0);
      scheduler.setActivePeer('p1');

      await Future<void>.delayed(const Duration(milliseconds: 350));

      verifyNever(engine.announceDigest(any));
    });

    test('switching peers resets the digest tick counter', () async {
      await scheduler.dispose();
      scheduler = buildScheduler(3);
      scheduler.setActivePeer('p1');
      // Two ticks under p1 — not enough for an announce.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      verifyNever(engine.announceDigest('p1'));

      // Switch peers. The counter should reset for p2.
      scheduler.setActivePeer('p2');
      // One more tick (only the FIRST under p2) should NOT announce.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      verifyNever(engine.announceDigest('p2'));

      // After three more ticks under p2, an announce should fire.
      await Future<void>.delayed(const Duration(milliseconds: 250));
      verify(engine.announceDigest('p2')).called(greaterThanOrEqualTo(1));
    });

    test('once peer is cleared, no further digest announces fire', () async {
      await scheduler.dispose();
      scheduler = buildScheduler(1); // every tick
      scheduler.setActivePeer('p1');
      // Let it run long enough that announces have fired.
      await Future<void>.delayed(const Duration(milliseconds: 350));
      // Drain whatever announces have happened so far.
      verify(engine.announceDigest('p1')).called(greaterThanOrEqualTo(1));

      // Clear the peer. From this point on, the periodic callback
      // sees `_activePeerId == null` at entry and bails before
      // touching the digest path.
      scheduler.setActivePeer(null);
      await Future<void>.delayed(const Duration(milliseconds: 350));
      verifyNever(engine.announceDigest(any));
    });
  });
}
