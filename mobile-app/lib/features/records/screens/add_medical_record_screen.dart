import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/records/bloc/record_bloc.dart';
import 'package:hms_offline/features/records/bloc/record_event.dart';
import 'package:hms_offline/features/records/bloc/record_state.dart';
import 'package:hms_offline/features/sync/conflict_queue_service.dart';
import 'package:hms_offline/features/sync/conflict_resolution_service.dart';
import 'package:hms_offline/features/sync/screens/conflict_resolution_screen.dart';
import 'package:hms_offline/features/sync/widgets/conflict_edit_banner.dart';

class AddMedicalRecordScreen extends StatefulWidget {
  final String patientId;

  /// Optional record id. When supplied, the screen is in edit mode and
  /// will show a [ConflictEditBanner] at the top of the form whenever
  /// the row has unresolved conflict branches. The current router only
  /// invokes this screen in "add" mode (no `recordId`), but the param
  /// is wired so a future edit route can opt in without further changes.
  final String? recordId;

  const AddMedicalRecordScreen({
    super.key,
    required this.patientId,
    this.recordId,
  });

  @override
  State<AddMedicalRecordScreen> createState() => _AddMedicalRecordScreenState();
}

class _AddMedicalRecordScreenState extends State<AddMedicalRecordScreen> {
  final _formKey = GlobalKey<FormState>();
  final _data = TextEditingController();
  String _type = AppConstants.recordTypeDiagnosis;
  String _status = AppConstants.recordStatusActive;
  String? _severity;

  @override
  void dispose() {
    _data.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<RecordBloc, RecordState>(
      listener: (context, state) {
        if (state is RecordOperationSuccess) {
          context.pop();
        }
        if (state is RecordError) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(state.message)));
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Add Medical Record')),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              if (widget.recordId != null)
                _RecordConflictBannerHost(recordId: widget.recordId!),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Record type *'),
                items: [
                  AppConstants.recordTypeDiagnosis,
                  AppConstants.recordTypeTreatment,
                  AppConstants.recordTypeNote,
                ]
                    .map(
                      (type) => DropdownMenuItem(
                        value: type,
                        child: Text(type.replaceAll('_', ' ')),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _type = value);
                  }
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _severity,
                decoration: const InputDecoration(labelText: 'Severity'),
                items: [
                  null,
                  AppConstants.severityCritical,
                  AppConstants.severityHigh,
                  AppConstants.severityNormal,
                  AppConstants.severityLow,
                ]
                    .map(
                      (severity) => DropdownMenuItem(
                        value: severity,
                        child: Text(severity ?? 'None'),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _severity = value),
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status *'),
                items: [
                  AppConstants.recordStatusActive,
                  AppConstants.recordStatusOngoing,
                  AppConstants.recordStatusResolved,
                ]
                    .map(
                      (status) => DropdownMenuItem(value: status, child: Text(status)),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _status = value);
                  }
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _data,
                maxLines: 5,
                decoration: const InputDecoration(labelText: 'Notes / details *'),
                validator: (value) =>
                    (value == null || value.trim().isEmpty) ? 'Required' : null,
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _submit,
                child: const Text('Save Record'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    context.read<RecordBloc>().add(
          RecordCreateEvent(
            MedicalRecordsCompanion(
              patientId: Value(widget.patientId),
              recordType: Value(_type),
              recordData: Value(_data.text.trim()),
              status: Value(_status),
              severity: Value(_severity),
              recordedBy: const Value(''),
              recordedByRole: const Value(''),
            ),
          ),
        );
  }
}

/// Mounts a [ConflictEditBanner] above the record form when the
/// targeted row has unresolved branches. Pulls the [MedicalRecord]
/// from the [RecordBloc]'s loaded list (route builder already issues
/// `RecordLoadEvent`) and the branch count from
/// [ConflictQueueService] (provided at app-root scope).
class _RecordConflictBannerHost extends StatelessWidget {
  final String recordId;
  const _RecordConflictBannerHost({required this.recordId});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<RecordBloc, RecordState>(
      buildWhen: (a, b) => b is RecordLoaded,
      builder: (context, state) {
        if (state is! RecordLoaded) return const SizedBox.shrink();
        MedicalRecord? record;
        for (final r in state.records) {
          if (r.recordId == recordId) {
            record = r;
            break;
          }
        }
        if (record == null || !record.conflictPending) {
          return const SizedBox.shrink();
        }
        final queue = RepositoryProvider.of<ConflictQueueService>(context);
        return FutureBuilder<int>(
          future: queue
              .branchesFor('medical_records', recordId)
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
                    tableName: 'medical_records',
                    rowId: recordId,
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