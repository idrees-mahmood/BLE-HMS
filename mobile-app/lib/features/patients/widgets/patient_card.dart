import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/widgets/conflict_row_dot.dart';

class PatientCard extends StatelessWidget {
  final Patient patient;

  const PatientCard({super.key, required this.patient});

  @override
  Widget build(BuildContext context) {
    final age = DateFormatter.ageFromDob(patient.dateOfBirth);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      child: ListTile(
        leading: CircleAvatar(
          child: Text('${patient.firstName[0]}${patient.lastName[0]}'),
        ),
        title: Row(
          children: [
            Expanded(
              child: Text('${patient.firstName} ${patient.lastName}'),
            ),
            // Phase A: surface unresolved-conflict state on the row.
            // Renders an invisible same-sized slot when false so the
            // title doesn't shift as the flag toggles.
            Padding(
              padding: const EdgeInsets.only(left: 6),
              child: ConflictRowDot(
                conflictPending: patient.conflictPending,
              ),
            ),
          ],
        ),
        subtitle: Text(
          '$age yrs - ${patient.gender}${patient.currentWard != null ? ' - ${patient.currentWard}' : ''}',
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => context.go('/patients/${patient.patientId}'),
      ),
    );
  }
}
