import 'package:flutter/material.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';

/// "Created vs synced-to-this-device" provenance block, surfaced on record
/// detail screens so convergence timing can be read off a single record by
/// hand — the manual fallback for when the automated harness isn't available.
///
/// - [createdAt] is the row's `lastModifiedAt`: the *origin* device's clock,
///   propagated unchanged through sync, so for an unedited record it is the
///   creation time and is identical on every device. (It does move if the
///   record is later edited — the tables that matter for convergence runs
///   aren't edited.)
/// - [syncedAt] is THIS device's local wall-clock when the row first arrived
///   via sync; `null` means the row was created locally here, never received.
/// - The "+Δ" chip is [syncedAt] − [createdAt]: how long after creation the
///   row landed on this device (≈ convergence latency when clocks are in sync).
class SyncProvenance extends StatelessWidget {
  final DateTime createdAt;
  final DateTime? syncedAt;
  final String originDeviceId;
  final int lamport;

  const SyncProvenance({
    super.key,
    required this.createdAt,
    required this.syncedAt,
    required this.originDeviceId,
    required this.lamport,
  });

  static String _shortId(String id) => id.length <= 12
      ? id
      : '${id.substring(0, 8)}…${id.substring(id.length - 4)}';

  /// One-line summary for list rows: "synced +3.2 s" for a row received via
  /// sync, or "created here" for a locally-created one. Lets a whole list of
  /// records show its convergence deltas at a glance, no tapping in.
  static String summary(DateTime createdAt, DateTime? syncedAt) =>
      syncedAt == null
          ? 'created here'
          : 'synced ${DateFormatter.latency(createdAt, syncedAt)}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final synced = syncedAt;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _row(theme, 'Created', DateFormatter.toPreciseDateTime(createdAt)),
        if (synced != null)
          _row(
            theme,
            'Synced here',
            DateFormatter.toPreciseDateTime(synced),
            delta: DateFormatter.latency(createdAt, synced),
          )
        else
          _row(theme, 'Synced here', '— created on this device',
              valueColor: theme.colorScheme.outline),
        _row(theme, 'Origin', _shortId(originDeviceId)),
        _row(theme, 'Lamport', '$lamport'),
      ],
    );
  }

  Widget _row(ThemeData theme, String label, String value,
      {String? delta, Color? valueColor}) {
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
            child: SelectableText(
              value,
              style: theme.textTheme.bodyMedium?.copyWith(color: valueColor),
            ),
          ),
          if (delta != null) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                delta,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onPrimaryContainer,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
