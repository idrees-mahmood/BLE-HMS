import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

void main() {
  late AppDatabase db;
  late LamportClockService clock;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.deviceMetadataDao.upsert(
      DeviceMetadataTableCompanion.insert(
        deviceId: 'test-device',
        deviceName: 'Test',
        deviceType: 'mobile',
        firstSeenAt: DateTime.now(),
      ),
    );
    clock = LamportClockService(db.deviceMetadataDao, 'test-device');
    await clock.init();
  });

  tearDown(() async => db.close());

  group('LamportClockService', () {
    test('starts at 0', () {
      expect(clock.current, 0);
    });

    test('tick increments and returns new value', () {
      expect(clock.tick(), 1);
      expect(clock.tick(), 2);
      expect(clock.current, 2);
    });

    test('update with higher value sets clock to received+1', () {
      clock.tick();
      clock.update(5);
      expect(clock.current, 6);
    });

    test('update with lower value does not decrease clock', () {
      clock.tick();
      clock.tick();
      clock.update(1);
      expect(clock.current, 3);
    });

    test('update with equal value increments by 1', () {
      clock.tick();
      clock.update(1);
      expect(clock.current, 2);
    });

    test('tick persists to database', () async {
      clock.tick();
      await clock.persist();
      final meta = await db.deviceMetadataDao.getDevice();
      expect(meta!.lamportClock, 1);
    });

    test('init loads persisted clock value', () async {
      clock.tick();
      clock.tick();
      await clock.persist();

      final clock2 = LamportClockService(db.deviceMetadataDao, 'test-device');
      await clock2.init();
      expect(clock2.current, 2);
    });

    // ── Crash-durability hardening (protocol evaluation) ──

    test('persist never lowers the durable clock (MAX-write)', () async {
      // Two BLoC/sync paths can interleave at await points so a later DAO
      // write carries a STALE lower value; a plain overwrite would regress
      // the durable clock below a Lamport already emitted on the wire. The
      // DAO write must be monotonic (MAX), so a lower write is a no-op.
      clock.tick();
      clock.tick();
      clock.tick(); // current = 3
      await clock.persist();
      await db.deviceMetadataDao.updateLamportClock('test-device', 1);
      final meta = await db.deviceMetadataDao.getDevice();
      expect(meta!.lamportClock, 3,
          reason: 'a lower write must not regress the durable clock');
    });

    test('init self-heals from the highest row lamport when persist was lost',
        () async {
      // A crash after rows were committed (carrying lamport 42) but before
      // the clock persisted leaves the stored clock behind (here 4). init()
      // must seed from max(stored, highest row lamport) so the next local
      // write cannot reuse a Lamport already on a durable row.
      await db.deviceMetadataDao.updateLamportClock('test-device', 4);
      final healed = LamportClockService(
        db.deviceMetadataDao,
        'test-device',
        highestRowLamport: () async => 42,
      );
      await healed.init();
      expect(healed.current, 42);
    });

    test('init keeps the stored clock when it already leads the rows',
        () async {
      await db.deviceMetadataDao.updateLamportClock('test-device', 100);
      final s = LamportClockService(
        db.deviceMetadataDao,
        'test-device',
        highestRowLamport: () async => 42,
      );
      await s.init();
      expect(s.current, 100);
    });

    test('patientsDao.maxLamport: 0 when empty, the max row lamport otherwise',
        () async {
      expect(await db.patientsDao.maxLamport(), 0);
      Future<void> seed(String id, int lamport) =>
          db.into(db.patients).insert(PatientsCompanion.insert(
                patientId: id,
                firstName: 'F',
                lastName: 'L',
                dateOfBirth: DateTime.utc(2000),
                gender: 'Other',
                registrationDate: DateTime.utc(2026, 5, 1),
                lamportTimestamp: lamport,
                originDeviceId: 'phA',
                lastModifiedDeviceId: 'phA',
                lastModifiedAt: DateTime.utc(2026, 5, 1),
              ));
      await seed('p1', 3);
      await seed('p2', 9);
      await seed('p3', 5);
      expect(await db.patientsDao.maxLamport(), 9);
    });
  });
}