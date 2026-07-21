import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/core/utils/uuid_generator.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';

void main() {
  late AppDatabase db;
  late PatientRepository repo;

  setUp(() {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    repo = PatientRepositoryImpl(db.patientsDao);
  });

  tearDown(() async {
    await db.close();
  });

  group('PatientRepository', () {
    PatientsCompanion makePatient({String? id}) => PatientsCompanion.insert(
          patientId: id ?? UuidGenerator.generate(),
          firstName: 'Ada',
          lastName: 'Lovelace',
          dateOfBirth: DateTime(1815, 12, 10),
          gender: 'Female',
          registrationDate: DateTime.now(),
          lamportTimestamp: 1,
          originDeviceId: 'device-001',
          lastModifiedDeviceId: 'device-001',
          lastModifiedAt: DateTime.now(),
        );

    test('create stores a patient retrievable by id', () async {
      final companion = makePatient(id: 'patient-abc');
      await repo.create(companion);
      final found = await repo.findById('patient-abc');
      expect(found, isNotNull);
      expect(found!.firstName, 'Ada');
    });

    test('watchAll emits the created patient', () async {
      await repo.create(makePatient());
      final patients = await repo.watchAll().first;
      expect(patients.length, 1);
    });

    test('update changes the patient first name', () async {
      final id = UuidGenerator.generate();
      await repo.create(makePatient(id: id));
      await repo.update(
        PatientsCompanion(
          patientId: Value(id),
          firstName: const Value('Updated'),
          lamportTimestamp: const Value(2),
          lastModifiedDeviceId: const Value('device-002'),
          lastModifiedAt: Value(DateTime.now()),
        ),
      );
      final found = await repo.findById(id);
      expect(found!.firstName, 'Updated');
    });

    test('softDelete sets isDeleted=true and hides from watchAll', () async {
      final id = UuidGenerator.generate();
      await repo.create(makePatient(id: id));
      await repo.softDelete(
        id,
        lastModifiedAt: DateTime.now(),
        lamportTimestamp: 2,
        lastModifiedDeviceId: 'device-001',
      );
      final all = await repo.watchAll().first;
      expect(all.where((p) => p.patientId == id), isEmpty);
      final raw = await repo.findById(id);
      expect(raw!.isDeleted, isTrue);
    });

    test('search returns matching patient by first name', () async {
      await repo.create(makePatient());
      final results = await repo.search('ada');
      expect(results.isNotEmpty, isTrue);
      expect(results.first.firstName, 'Ada');
    });

    test('search returns empty list when no match', () async {
      await repo.create(makePatient());
      final results = await repo.search('zzz');
      expect(results, isEmpty);
    });

    test('getModifiedAfter returns only recently changed patients', () async {
      final old = makePatient(id: 'old').copyWith(
        lastModifiedAt: Value(DateTime(2020)),
      );
      final recent = makePatient(id: 'new');
      await repo.create(old);
      await repo.create(recent);

      final cutoff = DateTime(2023);
      final results = await repo.getModifiedAfter(cutoff);
      expect(results.any((p) => p.patientId == 'new'), isTrue);
      expect(results.any((p) => p.patientId == 'old'), isFalse);
    });
  });
}