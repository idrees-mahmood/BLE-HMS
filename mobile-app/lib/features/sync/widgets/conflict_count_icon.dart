import 'package:flutter/material.dart';

/// Top app-bar widget that surfaces the number of rows currently sitting
/// in the conflict queue. Lives between [TetherPill] and the theme
/// toggle in [AppShell]'s `actions` slot.
///
/// Behaviour:
/// - When the wrapped stream emits `0` (or has no data yet) the widget
///   collapses to a [SizedBox.shrink] so the layout slot is preserved
///   but nothing is visible. This avoids a layout shift when conflicts
///   appear / clear.
/// - When the count is `>= 1` an [IconButton] showing a [Badge] over an
///   [Icons.compare_arrows] icon is rendered. Tapping invokes [onTap]
///   which the caller wires to the inbox route (`/conflicts`).
///
/// The widget is intentionally stream-shaped rather than service-shaped
/// so it stays trivially testable: tests pass a synthetic
/// [Stream<int>] without needing the full Drift database stack.
class ConflictCountIcon extends StatelessWidget {
  /// Live count of rows with at least one branch in the queue.
  /// Typically `ConflictQueueService.totalCountStream()`.
  final Stream<int> countStream;

  /// Invoked on tap. Wired to the conflicts inbox route by [AppShell].
  /// Tests pass a counter increment to verify wiring.
  final VoidCallback onTap;

  const ConflictCountIcon({
    super.key,
    required this.countStream,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<int>(
      stream: countStream,
      builder: (context, snap) {
        final n = snap.data ?? 0;
        if (n <= 0) {
          // Empty layout slot — keeps the action row stable so the
          // adjacent theme toggle does not jump when conflicts arrive.
          // We still emit a Semantics node so assistive tech can
          // announce the empty state if it lands focus here.
          return Semantics(
            label: 'No unresolved conflicts',
            container: true,
            child: const SizedBox.shrink(),
          );
        }
        final label =
            n == 1 ? '1 unresolved conflict' : '$n unresolved conflicts';
        return Semantics(
          label: label,
          button: true,
          container: true,
          child: IconButton(
            tooltip: 'Pending conflicts ($n)',
            icon: Badge(
              label: Text('$n'),
              child: const Icon(Icons.compare_arrows),
            ),
            onPressed: onTap,
          ),
        );
      },
    );
  }
}
