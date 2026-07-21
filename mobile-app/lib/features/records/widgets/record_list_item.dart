import 'package:flutter/material.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/sync/widgets/conflict_row_dot.dart';
import 'package:hms_offline/features/sync/widgets/sync_provenance.dart';

class RecordListItem extends StatelessWidget {
  final MedicalRecord record;
  final VoidCallback? onTap;

  const RecordListItem({super.key, required this.record, this.onTap});

  Color _severityColor() {
    return switch (record.severity) {
      'critical' => Colors.red,
      'high' => Colors.orange,
      'low' => Colors.green,
      _ => Colors.blue,
    };
  }

  @override
  Widget build(BuildContext context) {
    return ListTile(
      onTap: onTap,
      leading: Container(
        width: 6,
        decoration: BoxDecoration(
          color: record.severity != null ? _severityColor() : Colors.grey,
          borderRadius: BorderRadius.circular(3),
        ),
      ),
      title: Row(
        children: [
          Expanded(
            child: Text(
              record.recordType.replaceAll('_', ' ').toUpperCase(),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
            ),
          ),
          // Phase A: per-row conflict_pending dot. Stable-size slot so
          // the title doesn't reflow when the flag toggles.
          Padding(
            padding: const EdgeInsets.only(left: 6),
            child: ConflictRowDot(
              conflictPending: record.conflictPending,
            ),
          ),
        ],
      ),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(DateFormatter.toDisplayDateTime(record.recordDate)),
          Text(
            'by ${record.recordedBy} - ${record.status}',
            style: const TextStyle(fontSize: 11),
          ),
        ],
      ),
      // Convergence-at-a-glance: "synced +3.2 s" for a row that arrived via
      // sync, "created here" for a locally-made one — read the whole list's
      // deltas without opening each record.
      trailing: Text(
        SyncProvenance.summary(record.lastModifiedAt, record.syncedAt),
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: record.syncedAt != null
              ? Theme.of(context).colorScheme.primary
              : Theme.of(context).colorScheme.outline,
        ),
      ),
      isThreeLine: true,
    );
  }
}
