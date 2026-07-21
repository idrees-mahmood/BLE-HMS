import 'package:flutter/material.dart';

/// Source metadata for one branch of a conflict — the device that produced
/// the write, the user behind it, and the wall-clock time of the edit.
///
/// `userName` is a plain string for v1. A future revision will resolve it
/// from `staff_profiles` via `lastModifiedDeviceId`; until then callers
/// typically pass the device id (or a derived label) as the user name.
class BranchProvenance {
  final String deviceName;
  final String userName;
  final DateTime modifiedAt;

  const BranchProvenance({
    required this.deviceName,
    required this.userName,
    required this.modifiedAt,
  });
}

/// Horizontal strip displayed above the per-field grid in the conflict
/// resolution modal. Renders one [Chip] per branch summarising who
/// produced the version the user is being asked to choose between.
///
/// The chip format is "user · device · HH:mm". With three or more
/// branches the row becomes horizontally scrollable so it never
/// overflows on narrow screens.
class ConflictProvenanceRow extends StatelessWidget {
  final List<BranchProvenance> branches;

  const ConflictProvenanceRow({super.key, required this.branches});

  static String _formatTime(DateTime t) {
    final local = t.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    return '$hh:$mm';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < branches.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Chip(
              visualDensity: VisualDensity.compact,
              backgroundColor: scheme.surfaceContainerHighest,
              side: BorderSide(color: scheme.outlineVariant),
              label: Text(
                '${branches[i].userName} · '
                '${branches[i].deviceName} · '
                '${_formatTime(branches[i].modifiedAt)}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurface,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
