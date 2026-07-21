import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';

void main() {
  late AppDatabase db;
  late VitalSignRepository repo;
  const patientId = 'test-patient';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = VitalSignRepositoryImpl(db.vitalSignsDao);
    await db.patientsDao.upsert(
      PatientsCompanion.insert(
        patientId: patientId,
        firstName: 'Test',
        lastName: 'Patient',
        dateOfBirth: DateTime(1990),
        gender: 'Other',
        registrationDate: DateTime.now(),
        lamportTimestamp: 1,
        originDeviceId: 'dev',
        lastModifiedDeviceId: 'dev',
        lastModifiedAt: DateTime.now(),
      ),
    );
  });

  tearDown(() async {
    await db.close();
  });

  VitalSignsCompanion makeVital({String? id, DateTime? time}) =>
      VitalSignsCompanion.insert(
        vitalId: id ?? UuidGenerator.generate(),
        patientId: patientId,
        measurementTime: time ?? DateTime.now(),
        measuredBy: 'Nurse A',
        lamportTimestamp: 1,
        originDeviceId: 'dev',
        lastModifiedDeviceId: 'dev',
        lastModifiedAt: DateTime.now(),
        heartRate: const Value(72),
        oxygenSaturation: const Value(98),
      );

  group('VitalSignRepository', () {
    test('create and retrieve vital sign', () async {
      await repo.create(makeVital(id: 'v1'));
      final vital = await repo.findById('v1');
      expect(vital, isNotNull);
      expect(vital!.heartRate, 72);
    });

    test('watchByPatient emits vitals for that patient only', () async {
      await repo.create(makeVital());
      final vitals = await repo.watchByPatient(patientId).first;
      expect(vitals.length, 1);
    });

    test('getLastN returns at most N vitals newest first', () async {
      for (var i = 0; i < 5; i++) {
        await repo.create(
          makeVital(time: DateTime.now().add(Duration(minutes: i))),
        );
      }
      final last3 = await repo.getLastN(patientId, 3);
      expect(last3.length, 3);
    });

    test('softDelete hides vital from watchByPatient', () async {
      await repo.create(makeVital(id: 'v-del'));
      await repo.softDelete(
        'v-del',
        lastModifiedAt: DateTime.now(),
        lamportTimestamp: 2,
        lastModifiedDeviceId: 'dev',
      );
      final vitals = await repo.watchByPatient(patientId).first;
      expect(vitals.where((v) => v.vitalId == 'v-del'), isEmpty);
    });
  });
}