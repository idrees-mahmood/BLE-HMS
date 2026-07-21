import 'package:flutter/material.dart';

/// Per-row conflict-pending indicator.
///
/// A 6×6 amber circle that signals the row has unresolved conflict
/// branches. Renders an empty same-sized slot when [conflictPending] is
/// false so the surrounding layout doesn't reflow as the flag toggles.
///
/// Phase A's only UI deliverable: callers (patient + record list tiles)
/// pass the denormalised `conflict_pending` flag straight in — no
/// service dependency. Phase B introduces the inbox, modal, and
/// top-bar icon that share this same colour token.
///
/// The dot is purely an unresolved-conflict indicator.
class ConflictRowDot extends StatelessWidget {
  /// Whether this row has an unresolved conflict branch.
  final bool conflictPending;

  /// Diameter of the dot in logical pixels. Also the size of the
  /// invisible slot reserved when [conflictPending] is false.
  final double size;

  /// Override colour. Defaults to an amber tone that reads as a
  /// "warning" in both light and dark themes.
  final Color? color;

  const ConflictRowDot({
    super.key,
    required this.conflictPending,
    this.size = 6.0,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    // Reserve a stable slot regardless of state so list tiles don't
    // reflow as conflict_pending toggles in the background.
    if (!conflictPending) {
      return SizedBox.square(dimension: size);
    }
    final dotColor = color ?? const Color(0xFFB35900); // amber-700
    return Semantics(
      label: 'Has unresolved conflicts',
      container: true,
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: dotColor,
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}
