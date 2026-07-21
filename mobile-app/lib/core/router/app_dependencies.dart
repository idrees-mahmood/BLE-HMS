import 'package:hms_offline/features/patients/repository/patient_repository.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/settings/repository/staff_profile_repository.dart';
import 'package:hms_offline/features/sync/repository/sync_repository.dart';
import 'package:hms_offline/features/vitals/repository/vital_sign_repository.dart';
import 'package:hms_offline/services/lamport_clock_service.dart';

class AppDependencies {
  final PatientRepository patientRepo;
  final VitalSignRepository vitalRepo;
  final MedicalRecordRepository recordRepo;
  final SyncRepository syncRepo;
  final StaffProfileRepository staffRepo;
  final LamportClockService clock;
  final String deviceId;
  final String staffName;
  final String staffRole;

  const AppDependencies({
    required this.patientRepo,
    required this.vitalRepo,
    required this.recordRepo,
    required this.syncRepo,
    required this.staffRepo,
    required this.clock,
    required this.deviceId,
    required this.staffName,
    required this.staffRole,
  });
}