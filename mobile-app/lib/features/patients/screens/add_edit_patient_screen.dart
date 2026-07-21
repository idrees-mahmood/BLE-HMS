import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/bloc/patient_bloc.dart';
import 'package:hms_offline/features/patients/bloc/patient_event.dart';
import 'package:hms_offline/features/patients/bloc/patient_state.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/screens/conflict_resolution_screen.dart';
import 'package:hms_offline/features/sync/widgets/conflict_edit_banner.dart';

class AddEditPatientScreen extends StatefulWidget {
  final String? patientId;

  const AddEditPatientScreen({super.key, required this.patientId});

  @override
  State<AddEditPatientScreen> createState() => _AddEditPatientScreenState();
}

class _AddEditPatientScreenState extends State<AddEditPatientScreen> {
  final _formKey = GlobalKey<FormState>();
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _phone = TextEditingController();
  final _emergency = TextEditingController();
  final _allergies = TextEditingController();
  final _conditions = TextEditingController();
  final _admissionNotes = TextEditingController();
  final _ward = TextEditingController();
  final _doctor = TextEditingController();

  String _gender = 'Male';
  String? _bloodType;
  DateTime _dob = DateTime(1990);
  bool _isEdit = false;

  static const _bloodTypes = [null, 'A+', 'A-', 'B+', 'B-', 'AB+', 'AB-', 'O+', 'O-'];

  @override
  void initState() {
    super.initState();
    _isEdit = widget.patientId != null;
    if (_isEdit) {
      _loadExisting();
    }
  }

  Future<void> _loadExisting() async {
    // Placeholder hook for edit mode prefill.
  }

  @override
  void dispose() {
    for (final controller in [
      _firstName,
      _lastName,
      _phone,
      _emergency,
      _allergies,
      _conditions,
      _admissionNotes,
      _ward,
      _doctor,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<PatientBloc, PatientState>(
      listener: (context, state) {
        if (state is PatientOperationSuccess) {
          context.pop();
        } else if (state is PatientError) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(state.message)));
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(_isEdit ? 'Edit Patient' : 'Add Patient'),
        ),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (_isEdit) _ConflictBannerHost(patientId: widget.patientId!),
              _field('First name *', _firstName, required: true),
              _field('Last name *', _lastName, required: true),
              _dateField(context),
              _genderDropdown(),
              _bloodTypeDropdown(),
              _field('Phone number', _phone),
              _field('Emergency contact', _emergency),
              _field('Allergies', _allergies, maxLines: 3),
              _field('Chronic conditions', _conditions, maxLines: 3),
              _field('Admission notes', _admissionNotes, maxLines: 3),
              _field('Current ward', _ward),
              _field('Assigned doctor', _doctor),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _submit,
                child: Text(_isEdit ? 'Save Changes' : 'Add Patient'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    bool required = false,
    int maxLines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: TextFormField(
        controller: controller,
        maxLines: maxLines,
        decoration: InputDecoration(labelText: label),
        validator: required
            ? (value) => (value == null || value.trim().isEmpty) ? 'Required' : null
            : null,
      ),
    );
  }

  Widget _dateField(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: ListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Date of birth *'),
        subtitle: Text('${_dob.day}/${_dob.month}/${_dob.year}'),
        trailing: const Icon(Icons.calendar_today),
        onTap: () async {
          final picked = await showDatePicker(
            context: context,
            initialDate: _dob,
            firstDate: DateTime(1900),
            lastDate: DateTime.now(),
          );
          if (picked != null) {
            setState(() => _dob = picked);
          }
        },
      ),
    );
  }

  Widget _genderDropdown() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DropdownButtonFormField<String>(
        initialValue: _gender,
        decoration: const InputDecoration(labelText: 'Gender *'),
        items: ['Male', 'Female', 'Other']
            .map((gender) => DropdownMenuItem(value: gender, child: Text(gender)))
            .toList(),
        onChanged: (value) {
          if (value != null) {
            setState(() => _gender = value);
          }
        },
      ),
    );
  }

  Widget _bloodTypeDropdown() {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DropdownButtonFormField<String?>(
        initialValue: _bloodType,
        decoration: const InputDecoration(labelText: 'Blood type'),
        items: _bloodTypes
            .map((type) => DropdownMenuItem(value: type, child: Text(type ?? 'Unknown')))
            .toList(),
        onChanged: (value) => setState(() => _bloodType = value),
      ),
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final companion = PatientsCompanion(
      firstName: Value(_firstName.text.trim()),
      lastName: Value(_lastName.text.trim()),
      dateOfBirth: Value(_dob),
      gender: Value(_gender),
      phoneNumber: Value(_phone.text.trim().isEmpty ? null : _phone.text.trim()),
      emergencyContact:
          Value(_emergency.text.trim().isEmpty ? null : _emergency.text.trim()),
      bloodType: Value(_bloodType),
      allergies: Value(_allergies.text.trim().isEmpty ? null : _allergies.text.trim()),
      chronicConditions:
          Value(_conditions.text.trim().isEmpty ? null : _conditions.text.trim()),
      admissionNotes: Value(
        _admissionNotes.text.trim().isEmpty ? null : _admissionNotes.text.trim(),
      ),
      currentWard: Value(_ward.text.trim().isEmpty ? null : _ward.text.trim()),
      assignedDoctor: Value(_doctor.text.trim().isEmpty ? null : _doctor.text.trim()),
    );

    if (_isEdit) {
      context.read<PatientBloc>().add(
            PatientUpdateEvent(companion.copyWith(patientId: Value(widget.patientId!))),
          );
    } else {
      context.read<PatientBloc>().add(PatientCreateEvent(companion));
    }
  }
}

/// Mounts a [ConflictEditBanner] above the patient form when the row
/// has unresolved branches. Pulls the current [Patient] from the
/// [PatientBloc] (already loaded by the route builder) and the branch
/// count from [ConflictQueueService] (provided at app-root scope, see
/// `app_router._buildConflictsInbox`). On tap it shows the resolution
/// modal — the same entry point used by the inbox.
class _ConflictBannerHost extends StatelessWidget {
  final String patientId;
  const _ConflictBannerHost({required this.patientId});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PatientBloc, PatientState>(
      buildWhen: (a, b) => b is PatientLoaded,
      builder: (context, state) {
        if (state is! PatientLoaded) return const SizedBox.shrink();
        Patient? patient;
        for (final p in state.patients) {
          if (p.patientId == patientId) {
            patient = p;
            break;
          }
        }
        if (patient == null || !patient.conflictPending) {
          return const SizedBox.shrink();
        }
        final queue = RepositoryProvider.of<ConflictQueueService>(context);
        return FutureBuilder<int>(
          // +1 for the local row, which the resolution modal also
          // surfaces as a branch in its UI (kLocalBranchKey).
          future: queue
              .branchesFor('patients', patientId)
              .then((b) => b.length + 1),
          builder: (context, snap) {
            if (snap.data == null || snap.data! < 2) {
              return const SizedBox.shrink();
            }
            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: ConflictEditBanner(
                branchCount: snap.data!,
                onReview: () {
                  final db = RepositoryProvider.of<AppDatabase>(context);
                  final resolutionService =
                      RepositoryProvider.of<ConflictResolutionService>(context);
                  ConflictResolutionScreen.show(
                    context,
                    tableName: 'patients',
                    rowId: patientId,
                    resolutionService: resolutionService,
                    patientsDao: db.patientsDao,
                    medicalRecordsDao: db.medicalRecordsDao,
                    conflictQueue: queue,
                  );
                },
              ),
            );
          },
        );
      },
    );
  }
}