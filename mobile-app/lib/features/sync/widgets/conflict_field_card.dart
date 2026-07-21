import 'package:flutter/material.dart';

/// A tappable card that displays one branch's value for a single conflict
/// field. Tapping the card selects this branch as the winning value for the
/// field; the selected card lifts and gains a coloured border.
///
/// Designed to sit inside the [ConflictResolutionScreen] field grid alongside
/// other [ConflictFieldCard]s for the same field (one per branch).
class ConflictFieldCard extends StatelessWidget {
  /// Small label rendered above the value, e.g. the field name ("firstName").
  final String fieldLabel;

  /// The branch's value for that field. Empty string renders as "(empty)".
  final String value;

  /// Optional sub-line under the value identifying the branch source,
  /// e.g. "from Phone-B" or "mine".
  final String? subtitle;

  /// Selection state controls the visual lift + coloured border.
  final bool isSelected;

  /// Fires when the card is tapped anywhere inside its bounds.
  final VoidCallback onTap;

  /// Fixed width so siblings line up in a Row/Wrap.
  final double width;

  const ConflictFieldCard({
    super.key,
    required this.fieldLabel,
    required this.value,
    required this.isSelected,
    required this.onTap,
    required this.width,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;

    final borderColor = isSelected ? scheme.primary : scheme.outlineVariant;
    final borderWidth = isSelected ? 2.0 : 1.0;
    final elevation = isSelected ? 2.0 : 0.0;
    final backgroundColor = isSelected
        // ignore: deprecated_member_use
        ? scheme.primaryContainer.withOpacity(0.18)
        : scheme.surface;

    return SizedBox(
      width: width,
      child: Material(
        color: Colors.transparent,
        elevation: elevation,
        shadowColor: scheme.shadow,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: backgroundColor,
              border: Border.all(color: borderColor, width: borderWidth),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  fieldLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  value.isEmpty ? '(empty)' : value,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: value.isEmpty
                        ? scheme.onSurfaceVariant
                        : scheme.onSurface,
                    fontStyle:
                        value.isEmpty ? FontStyle.italic : FontStyle.normal,
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact, non-interactive row used for fields whose value is identical
/// across every branch. Rendered grey and smaller than [ConflictFieldCard]
/// to collapse visual noise — there is nothing for the user to decide.
class ConflictAgreedFieldRow extends StatelessWidget {
  final String fieldLabel;
  final String value;

  const ConflictAgreedFieldRow({
    super.key,
    required this.fieldLabel,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final mutedStyle = theme.textTheme.bodySmall?.copyWith(
      color: scheme.onSurfaceVariant,
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            fieldLabel,
            style: mutedStyle?.copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              value.isEmpty ? '(empty)' : value,
              style: mutedStyle,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
