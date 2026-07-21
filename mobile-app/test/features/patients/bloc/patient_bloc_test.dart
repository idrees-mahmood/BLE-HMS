import 'package:bloc_test/bloc_test.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/bloc/patient_bloc.dart';
import 'package:hms_offline/features/patients/bloc/patient_event.dart';
import 'package:hms_offline/features/patients/bloc/patient_state.dart';
import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

void main() {
  late AppDatabase db;
  late PatientBloc bloc;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.deviceMetadataDao.upsert(
      DeviceMetadataTableCompanion.insert(
        deviceId: 'test-dev',
        deviceName: 'Test Device',
        deviceType: 'mobile',
        firstSeenAt: DateTime.now(),
      ),
    );
    final clock = LamportClockService(db.deviceMetadataDao, 'test-dev');
    await clock.init();
    bloc = PatientBloc(
      repository: PatientRepositoryImpl(db.patientsDao),
      clock: clock,
      deviceId: 'test-dev',
      staffName: 'Dr. Test',
      staffRole: 'Doctor',
    );
  });

  tearDown(() async {
    await bloc.close();
    await db.close();
  });

  PatientsCompanion minimalCompanion() => PatientsCompanion(
        firstName: const Value('Ada'),
        lastName: const Value('Lovelace'),
        dateOfBirth: Value(DateTime(1815, 12, 10)),
        gender: const Value('Female'),
      );

  group('PatientBloc', () {
    blocTest<PatientBloc, PatientState>(
      'PatientLoadEvent emits Loading then Loaded',
      build: () => bloc,
      act: (b) => b.add(const PatientLoadEvent()),
      expect: () => [isA<PatientLoading>(), isA<PatientLoaded>()],
    );

    blocTest<PatientBloc, PatientState>(
      'PatientCreateEvent adds patient and emits Success then Loaded',
      build: () => bloc,
      act: (b) => b.add(PatientCreateEvent(minimalCompanion())),
      expect: () => [
        isA<PatientOperationSuccess>(),
        isA<PatientLoading>(),
        isA<PatientLoaded>(),
      ],
      verify: (b) {
        final loaded = b.state as PatientLoaded;
        expect(loaded.patients.length, 1);
        expect(loaded.patients.first.firstName, 'Ada');
      },
    );

    blocTest<PatientBloc, PatientState>(
      'PatientDeleteEvent soft-deletes and reloads',
      build: () => bloc,
      act: (b) async {
        b.add(PatientCreateEvent(minimalCompanion()));
        await Future<void>.delayed(Duration.zero);
        final loaded = b.state as PatientLoaded;
        b.add(PatientDeleteEvent(loaded.patients.first.patientId));
      },
      skip: 3,
      expect: () => [
        isA<PatientOperationSuccess>(),
        isA<PatientLoading>(),
        isA<PatientLoaded>(),
      ],
      verify: (b) {
        final loaded = b.state as PatientLoaded;
        expect(loaded.patients, isEmpty);
      },
    );
  });
}