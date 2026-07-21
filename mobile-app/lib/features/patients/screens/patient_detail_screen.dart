import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/patients/bloc/patient_bloc.dart';
import 'package:hms_offline/features/patients/bloc/patient_state.dart';
import 'package:hms_offline/features/records/bloc/record_bloc.dart';
import 'package:hms_offline/features/records/bloc/record_event.dart';
import 'package:hms_offline/features/records/bloc/record_state.dart';
import 'package:hms_offline/features/records/widgets/record_list_item.dart';
import 'package:hms_offline/features/vitals/bloc/vital_bloc.dart';
import 'package:hms_offline/features/vitals/bloc/vital_event.dart';
import 'package:hms_offline/features/vitals/bloc/vital_state.dart';
import 'package:hms_offline/features/vitals/widgets/vitals_chart.dart';
import 'package:hms_offline/features/vitals/widgets/vitals_summary_card.dart';
import 'package:hms_offline/features/sync/widgets/sync_provenance.dart';

class PatientDetailScreen extends StatefulWidget {
  final String patientId;

  const PatientDetailScreen({super.key, required this.patientId});

  @override
  State<PatientDetailScreen> createState() => _PatientDetailScreenState();
}

class _PatientDetailScreenState extends State<PatientDetailScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabs;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 4, vsync: this);
    context.read<VitalBloc>().add(VitalLoadEvent(widget.patientId));
    context.read<RecordBloc>().add(RecordLoadEvent(widget.patientId));
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<PatientBloc, PatientState>(
      builder: (context, state) {
        Patient? patient;
        if (state is PatientLoaded) {
          for (final candidate in state.patients) {
            if (candidate.patientId == widget.patientId) {
              patient = candidate;
              break;
            }
          }
        }

        if (patient == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Patient')),
            body: const Center(child: CircularProgressIndicator()),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text('${patient.firstName} ${patient.lastName}'),
            actions: [
              IconButton(
                icon: const Icon(Icons.edit),
                onPressed: () => context.go('/patients/${widget.patientId}/edit'),
              ),
            ],
            bottom: TabBar(
              controller: _tabs,
              tabs: const [
                Tab(text: 'Demographics'),
                Tab(text: 'History'),
                Tab(text: 'Vitals'),
                Tab(text: 'Treatments'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabs,
            children: [
              _DemographicsTab(patient: patient),
              _MedicalHistoryTab(patientId: widget.patientId),
              _VitalsTab(patientId: widget.patientId),
              _TreatmentsTab(patientId: widget.patientId),
            ],
          ),
        );
      },
    );
  }
}

class _DemographicsTab extends StatelessWidget {
  final Patient patient;

  const _DemographicsTab({required this.patient});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _InfoRow('Full name', '${patient.firstName} ${patient.lastName}'),
        _InfoRow('Date of birth', DateFormatter.toDisplayDate(patient.dateOfBirth)),
        _InfoRow('Age', '${DateFormatter.ageFromDob(patient.dateOfBirth)} years'),
        _InfoRow('Gender', patient.gender),
        if (patient.bloodType != null) _InfoRow('Blood type', patient.bloodType!),
        if (patient.phoneNumber != null) _InfoRow('Phone', patient.phoneNumber!),
        if (patient.emergencyContact != null)
          _InfoRow('Emergency contact', patient.emergencyContact!),
        if (patient.allergies != null) _InfoRow('Allergies', patient.allergies!),
        if (patient.chronicConditions != null)
          _InfoRow('Chronic conditions', patient.chronicConditions!),
        if (patient.currentWard != null) _InfoRow('Ward', patient.currentWard!),
        if (patient.assignedDoctor != null)
          _InfoRow('Assigned doctor', patient.assignedDoctor!),
        if (patient.admissionNotes != null)
          _InfoRow('Admission notes', patient.admissionNotes!),
        const Divider(height: 32),
        Text('Sync & provenance',
            style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        SyncProvenance(
          createdAt: patient.lastModifiedAt,
          syncedAt: patient.syncedAt,
          originDeviceId: patient.originDeviceId,
          lamport: patient.lamportTimestamp,
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;

  const _InfoRow(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 140,
            child: Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: Colors.grey),
            ),
          ),
          Expanded(child: Text(value)),
        ],
      ),
    );
  }
}

class _MedicalHistoryTab extends StatelessWidget {
  final String patientId;

  const _MedicalHistoryTab({required this.patientId});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RecordBloc, RecordState>(
      builder: (context, state) {
        final records = state is RecordLoaded ? state.records : <MedicalRecord>[];
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add Record'),
                onPressed: () => context.go('/patients/$patientId/records/new'),
              ),
            ),
            Expanded(
              child: records.isEmpty
                  ? const Center(child: Text('No medical records yet'))
                  : ListView.builder(
                      itemCount: records.length,
                      itemBuilder: (_, i) => RecordListItem(
                        record: records[i],
                        onTap: () => context.go(
                          '/patients/$patientId/records/${records[i].recordId}',
                        ),
                      ),
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _VitalsTab extends StatelessWidget {
  final String patientId;

  const _VitalsTab({required this.patientId});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<VitalBloc, VitalState>(
      builder: (context, state) {
        final vitals = state is VitalLoaded ? state.vitals : <VitalSign>[];
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.all(8),
              child: FilledButton.icon(
                icon: const Icon(Icons.add),
                label: const Text('Add Vitals'),
                onPressed: () => context.go('/patients/$patientId/vitals/new'),
              ),
            ),
            if (vitals.isNotEmpty) ...[
              VitalsSummaryCard(latest: vitals.first),
              SizedBox(
                height: 200,
                child: VitalsChart(vitals: vitals.take(50).toList()),
              ),
            ],
            Expanded(
              child: vitals.isEmpty
                  ? const Center(child: Text('No vital signs recorded yet'))
                  : ListView.builder(
                      itemCount: vitals.length,
                      itemBuilder: (_, i) {
                        final v = vitals[i];
                        return ListTile(
                          title: Text(DateFormatter.toDisplayDateTime(
                              v.measurementTime)),
                          subtitle: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'HR: ${v.heartRate ?? '-'} - O2: ${v.oxygenSaturation ?? '-'}%',
                              ),
                              Text(
                                SyncProvenance.summary(
                                    v.lastModifiedAt, v.syncedAt),
                                style: TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: v.syncedAt != null
                                      ? Theme.of(context).colorScheme.primary
                                      : Theme.of(context).colorScheme.outline,
                                ),
                              ),
                            ],
                          ),
                          trailing: Text(
                            'by ${v.measuredBy}',
                            style: const TextStyle(fontSize: 11),
                          ),
                          isThreeLine: true,
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _TreatmentsTab extends StatelessWidget {
  final String patientId;

  const _TreatmentsTab({required this.patientId});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RecordBloc, RecordState>(
      builder: (context, state) {
        final all = state is RecordLoaded ? state.records : <MedicalRecord>[];
        final treatments = all
            .where(
              (record) =>
                  record.recordType == AppConstants.recordTypeTreatment &&
                  record.status == AppConstants.recordStatusActive,
            )
            .toList();
        return treatments.isEmpty
            ? const Center(child: Text('No active treatments'))
            : ListView.builder(
                itemCount: treatments.length,
                itemBuilder: (_, i) => RecordListItem(
                  record: treatments[i],
                  onTap: () => context.go(
                    '/patients/$patientId/records/${treatments[i].recordId}',
                  ),
                ),
              );
      },
    );
  }
}