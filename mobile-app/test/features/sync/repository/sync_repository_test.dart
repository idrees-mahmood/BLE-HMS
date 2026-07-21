import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';

void main() {
  late AppDatabase db;
  late SyncRepository repo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = SyncRepositoryImpl(db.syncLogsDao, db.deviceMetadataDao);
    await repo.initDevice(deviceName: 'Test Device');
  });

  tearDown(() async {
    await db.close();
  });

  test('lastAckedLamport defaults to 0 for unknown peer', () async {
    expect(await repo.getLastAckedLamport('peer-x'), 0);
  });

  test('updateLastAckedLamport persists max only (monotonic)', () async {
    await repo.updateLastAckedLamport('peer-x', 10);
    expect(await repo.getLastAckedLamport('peer-x'), 10);

    // Out-of-order older value should not regress.
    await repo.updateLastAckedLamport('peer-x', 5);
    expect(await repo.getLastAckedLamport('peer-x'), 10);

    // Newer value advances.
    await repo.updateLastAckedLamport('peer-x', 20);
    expect(await repo.getLastAckedLamport('peer-x'), 20);
  });

  test('lastAckedLamport is per-peer (independent watermarks)', () async {
    await repo.updateLastAckedLamport('peer-a', 100);
    await repo.updateLastAckedLamport('peer-b', 50);
    expect(await repo.getLastAckedLamport('peer-a'), 100);
    expect(await repo.getLastAckedLamport('peer-b'), 50);
    expect(await repo.getLastAckedLamport('peer-c'), 0);
  });
}
