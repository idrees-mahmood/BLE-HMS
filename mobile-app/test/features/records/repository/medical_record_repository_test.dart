import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';

void main() {
  late AppDatabase db;
  late MedicalRecordRepository repo;
  const patientId = 'test-patient';

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = MedicalRecordRepositoryImpl(db.medicalRecordsDao);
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

  MedicalRecordsCompanion makeRecord({
    String? id,
    String type = AppConstants.recordTypeDiagnosis,
    String status = AppConstants.recordStatusActive,
  }) =>
      MedicalRecordsCompanion.insert(
        recordId: id ?? UuidGenerator.generate(),
        patientId: patientId,
        recordDate: DateTime.now(),
        recordType: type,
        recordData: '{}',
        recordedBy: 'Dr. A',
        recordedByRole: 'Doctor',
        status: status,
        lamportTimestamp: 1,
        originDeviceId: 'dev',
        lastModifiedDeviceId: 'dev',
        lastModifiedAt: DateTime.now(),
      );

  group('MedicalRecordRepository', () {
    test('create and retrieve record by id', () async {
      await repo.create(makeRecord(id: 'r1'));
      final r = await repo.findById('r1');
      expect(r, isNotNull);
      expect(r!.recordedBy, 'Dr. A');
    });

    test('watchByPatient streams all records for patient', () async {
      await repo.create(makeRecord());
      await repo.create(makeRecord());
      final records = await repo.watchByPatient(patientId).first;
      expect(records.length, 2);
    });

    test('watchActiveByType returns only treatment+active records', () async {
      await repo.create(
        makeRecord(
          type: AppConstants.recordTypeTreatment,
          status: AppConstants.recordStatusActive,
        ),
      );
      await repo.create(
        makeRecord(
          type: AppConstants.recordTypeDiagnosis,
          status: AppConstants.recordStatusActive,
        ),
      );

      final treatments =
          await repo.watchActiveByType(patientId, AppConstants.recordTypeTreatment).first;
      expect(treatments.length, 1);
      expect(treatments.first.recordType, AppConstants.recordTypeTreatment);
    });

    test('softDelete hides record from watchByPatient', () async {
      await repo.create(makeRecord(id: 'r-del'));
      await repo.softDelete(
        'r-del',
        lastModifiedAt: DateTime.now(),
        lamportTimestamp: 2,
        lastModifiedDeviceId: 'dev',
      );
      final records = await repo.watchByPatient(patientId).first;
      expect(records.where((r) => r.recordId == 'r-del'), isEmpty);
    });
  });
}