import 'package:drift/drift.dart' show Value;
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/vitals/bloc/vital_bloc.dart';
import 'package:hms_offline/features/vitals/bloc/vital_event.dart';
import 'package:hms_offline/features/vitals/bloc/vital_state.dart';

class AddVitalSignsScreen extends StatefulWidget {
  final String patientId;

  const AddVitalSignsScreen({super.key, required this.patientId});

  @override
  State<AddVitalSignsScreen> createState() => _AddVitalSignsScreenState();
}

class _AddVitalSignsScreenState extends State<AddVitalSignsScreen> {
  final _formKey = GlobalKey<FormState>();
  final _temp = TextEditingController();
  final _hr = TextEditingController();
  final _systolic = TextEditingController();
  final _diastolic = TextEditingController();
  final _rr = TextEditingController();
  final _spo2 = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    for (final controller in [_temp, _hr, _systolic, _diastolic, _rr, _spo2, _notes]) {
      controller.dispose();
    }
    super.dispose();
  }

  bool _warn(String text, double min, double max) {
    final value = double.tryParse(text);
    return value != null && (value < min || value > max);
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<VitalBloc, VitalState>(
      listener: (context, state) {
        if (state is VitalOperationSuccess) {
          context.pop();
        }
        if (state is VitalError) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(state.message)));
        }
      },
      child: Scaffold(
        appBar: AppBar(title: const Text('Record Vital Signs')),
        body: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _numField(
                'Temperature (C)',
                _temp,
                warning: _warn(_temp.text, AppConstants.tempMinC, AppConstants.tempMaxC),
              ),
              _numField(
                'Heart rate (BPM)',
                _hr,
                warning: _warn(
                  _hr.text,
                  AppConstants.heartRateMin.toDouble(),
                  AppConstants.heartRateMax.toDouble(),
                ),
              ),
              Row(
                children: [
                  Expanded(child: _numField('Systolic BP (mmHg)', _systolic)),
                  const SizedBox(width: 12),
                  Expanded(child: _numField('Diastolic BP (mmHg)', _diastolic)),
                ],
              ),
              _numField('Respiratory rate (/min)', _rr),
              _numField(
                'SpO2 (%)',
                _spo2,
                warning: _warn(
                  _spo2.text,
                  AppConstants.oxygenSaturationMin.toDouble(),
                  AppConstants.oxygenSaturationMax.toDouble(),
                ),
              ),
              TextFormField(
                controller: _notes,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Notes'),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _submit,
                child: const Text('Save Vital Signs'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _numField(String label, TextEditingController controller, {bool warning = false}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: StatefulBuilder(
        builder: (_, setLocal) {
          return TextFormField(
            controller: controller,
            keyboardType: TextInputType.number,
            decoration: InputDecoration(
              labelText: label,
              suffixIcon: warning ? const Icon(Icons.warning, color: Colors.orange) : null,
            ),
            onChanged: (_) => setLocal(() {}),
            validator: (value) {
              if (value == null || value.isEmpty) {
                return null;
              }
              if (double.tryParse(value) == null) {
                return 'Enter a number';
              }
              return null;
            },
          );
        },
      ),
    );
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) {
      return;
    }

    final values = [_temp, _hr, _systolic, _diastolic, _rr, _spo2];
    if (values.every((controller) => controller.text.trim().isEmpty)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter at least one measurement')),
      );
      return;
    }

    context.read<VitalBloc>().add(
          VitalCreateEvent(
            VitalSignsCompanion(
              patientId: Value(widget.patientId),
              measurementTime: Value(DateTime.now()),
              temperature: Value(double.tryParse(_temp.text)),
              heartRate: Value(int.tryParse(_hr.text)),
              systolicBp: Value(int.tryParse(_systolic.text)),
              diastolicBp: Value(int.tryParse(_diastolic.text)),
              respiratoryRate: Value(int.tryParse(_rr.text)),
              oxygenSaturation: Value(int.tryParse(_spo2.text)),
              notes: Value(_notes.text.trim().isEmpty ? null : _notes.text.trim()),
              measuredBy: const Value(''),
            ),
          ),
        );
  }
}