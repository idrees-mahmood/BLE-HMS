import 'package:flutter/material.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/records/repository/medical_record_repository.dart';
import 'package:hms_offline/features/sync/widgets/sync_provenance.dart';

/// Read-only detail view for a single medical record. Reached from
/// `RecordListItem` on the patient detail screen via
/// `/patients/:id/records/:recordId`.
///
/// Loads the record by id from the repository each time the screen
/// opens — fast (a single SQLite lookup) and decoupled from whatever
/// `RecordBloc` state the previous screen happened to be in. If the
/// row disappeared between list render and tap (e.g. a peer's tombstone
/// arrived) we render a "not found" state and pop back.
class RecordDetailScreen extends StatelessWidget {
  final String patientId;
  final String recordId;
  final MedicalRecordRepository repository;

  const RecordDetailScreen({
    super.key,
    required this.patientId,
    required this.recordId,
    required this.repository,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Record')),
      body: FutureBuilder<MedicalRecord?>(
        future: repository.findById(recordId),
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          final record = snapshot.data;
          if (record == null) {
            return const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'This record is no longer available. It may have been '
                  'deleted by another device.',
                  textAlign: TextAlign.center,
                ),
              ),
            );
          }
          return _RecordBody(record: record);
        },
      ),
    );
  }
}

class _RecordBody extends StatelessWidget {
  final MedicalRecord record;

  const _RecordBody({required this.record});

  Color _severityColor(BuildContext context) {
    return switch (record.severity) {
      'critical' => Colors.red,
      'high' => Colors.orange,
      'low' => Colors.green,
      _ => Theme.of(context).colorScheme.primary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleStyle = theme.textTheme.titleLarge?.copyWith(
      fontWeight: FontWeight.w600,
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (record.conflictPending)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: theme.colorScheme.tertiaryContainer,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(Icons.compare_arrows,
                      color: theme.colorScheme.onTertiaryContainer),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'This record has unresolved versions from other devices. '
                      'Resolve from the Conflicts inbox.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onTertiaryContainer,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          Row(
            children: [
              Container(
                width: 6,
                height: 32,
                margin: const EdgeInsets.only(right: 12),
                decoration: BoxDecoration(
                  color: _severityColor(context),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
              Expanded(
                child: Text(
                  record.recordType.replaceAll('_', ' ').toUpperCase(),
                  style: titleStyle,
                ),
              ),
              _StatusChip(status: record.status),
            ],
          ),
          const SizedBox(height: 20),
          _MetadataRow(
            label: 'Recorded',
            value: DateFormatter.toDisplayDateTime(record.recordDate),
          ),
          _MetadataRow(
            label: 'By',
            value: '${record.recordedBy} (${record.recordedByRole})',
          ),
          if (record.severity != null)
            _MetadataRow(
              label: 'Severity',
              value: record.severity!,
              valueColor: _severityColor(context),
            ),
          const Divider(height: 32),
          Text('Details', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          SelectableText(
            record.recordData.isEmpty ? '(no details recorded)' : record.recordData,
            style: theme.textTheme.bodyMedium,
          ),
          const Divider(height: 32),
          Text('Sync & provenance', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          SyncProvenance(
            createdAt: record.lastModifiedAt,
            syncedAt: record.syncedAt,
            originDeviceId: record.originDeviceId,
            lamport: record.lamportTimestamp,
          ),
        ],
      ),
    );
  }
}

class _MetadataRow extends StatelessWidget {
  final String label;
  final String value;
  final Color? valueColor;

  const _MetadataRow({
    required this.label,
    required this.value,
    this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 110,
            child: Text(label, style: theme.textTheme.bodySmall),
          ),
          Expanded(
            child: Text(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(color: valueColor),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  final String status;

  const _StatusChip({required this.status});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Text(
        status,
        style: theme.textTheme.labelSmall,
      ),
    );
  }
}
