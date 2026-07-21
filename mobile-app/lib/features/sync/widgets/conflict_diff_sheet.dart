import 'package:flutter/material.dart';
import 'package:hms_offline/data/models/conflict_event.dart';

/// Modal bottom sheet showing the field-level diff captured for a single
/// remote write. Opened from the ConflictToastHost's "View" action and
/// from the sync history screen's chevron tap.
class ConflictDiffSheet extends StatelessWidget {
  final ConflictEvent event;

  const ConflictDiffSheet({super.key, required this.event});

  /// Convenience for showing this sheet from anywhere with a BuildContext.
  static Future<void> show(BuildContext context, ConflictEvent event) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => ConflictDiffSheet(event: event),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  // ignore: deprecated_member_use
                  color: theme.colorScheme.outline.withOpacity(0.4),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(_titleFor(event), style: theme.textTheme.titleMedium),
            const SizedBox(height: 4),
            Text(
              event.patientName,
              style: theme.textTheme.bodyMedium
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            const SizedBox(height: 12),
            Text(
              '${event.timestamp.toLocal()} · Lamport '
              '${event.localLamport} → ${event.incomingLamport}',
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.outline),
            ),
            const Divider(height: 24),
            ..._bodyChildren(theme),
          ],
        ),
      ),
    );
  }

  String _titleFor(ConflictEvent ev) {
    switch (ev.kind) {
      case ConflictKind.insert:
        return 'New record from ${ev.sourceStaffName}';
      case ConflictKind.update:
        return 'Updated by ${ev.sourceStaffName}';
      case ConflictKind.tombstone:
        return 'Deleted on ${ev.sourceStaffName}\'s device';
      case ConflictKind.raised:
        return 'Concurrent edit on ${ev.dataType}';
      case ConflictKind.resolvedRemotely:
        return 'Conflict resolved remotely';
    }
  }

  List<Widget> _bodyChildren(ThemeData theme) {
    if (event.kind == ConflictKind.tombstone) {
      return [
        Text(
          'This record was soft-deleted remotely. The local copy is no '
          'longer visible in the patient list.',
          style: theme.textTheme.bodyMedium,
        ),
      ];
    }
    if (event.fields.isEmpty) {
      return [
        Text(
          'A new record was added by ${event.sourceStaffName}.',
          style: theme.textTheme.bodyMedium,
        ),
      ];
    }
    return [
      Text('Changes', style: theme.textTheme.labelMedium),
      const SizedBox(height: 8),
      ...event.fields.map((f) => _DiffRow(diff: f)),
    ];
  }
}

class _DiffRow extends StatelessWidget {
  final FieldDiff diff;
  const _DiffRow({required this.diff});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(diff.name,
              style: theme.textTheme.bodySmall
                  ?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 2),
          Row(
            children: [
              Expanded(
                child: Text(
                  '${diff.oldValue ?? '—'}',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.outline,
                    decoration: TextDecoration.lineThrough,
                  ),
                ),
              ),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: 8),
                child: Icon(Icons.arrow_forward, size: 14),
              ),
              Expanded(
                child: Text(
                  '${diff.newValue ?? '—'}',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
