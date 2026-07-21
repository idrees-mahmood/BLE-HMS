import 'package:flutter/material.dart';
import 'package:hms_offline/core/constants/app_constants.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';
import 'package:hms_offline/data/database/app_database.dart';

class VitalsSummaryCard extends StatelessWidget {
  final VitalSign latest;

  const VitalsSummaryCard({super.key, required this.latest});

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.all(8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Latest - ${DateFormatter.toDisplayDateTime(latest.measurementTime)}',
              style: Theme.of(context).textTheme.labelSmall,
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 16,
              runSpacing: 8,
              children: [
                if (latest.temperature != null)
                  _Stat(
                    'Temp',
                    '${latest.temperature!.toStringAsFixed(1)}C',
                    _tempWarning(latest.temperature!),
                  ),
                if (latest.heartRate != null)
                  _Stat(
                    'HR',
                    '${latest.heartRate} bpm',
                    _hrWarning(latest.heartRate!),
                  ),
                if (latest.systolicBp != null && latest.diastolicBp != null)
                  _Stat('BP', '${latest.systolicBp}/${latest.diastolicBp} mmHg', false),
                if (latest.respiratoryRate != null)
                  _Stat('RR', '${latest.respiratoryRate} /min', false),
                if (latest.oxygenSaturation != null)
                  _Stat(
                    'SpO2',
                    '${latest.oxygenSaturation}%',
                    latest.oxygenSaturation! < AppConstants.oxygenSaturationMin,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  bool _tempWarning(double temp) =>
      temp < AppConstants.tempMinC || temp > AppConstants.tempMaxC;

  bool _hrWarning(int heartRate) =>
      heartRate < AppConstants.heartRateMin || heartRate > AppConstants.heartRateMax;
}

class _Stat extends StatelessWidget {
  final String label;
  final String value;
  final bool warning;

  const _Stat(this.label, this.value, this.warning);

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          label,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Colors.grey),
        ),
        Text(
          value,
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: warning ? Colors.red : null,
          ),
        ),
      ],
    );
  }
}