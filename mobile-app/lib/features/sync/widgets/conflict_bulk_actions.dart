import 'package:flutter/material.dart';

/// One branch entry for the bulk-actions footer. Each one becomes a
/// "Keep all from {label}" outlined button.
class BranchActionLabel {
  /// Human-readable branch name, e.g. "Phone-B".
  final String label;

  /// Fires when the matching "Keep all from {label}" button is tapped.
  final VoidCallback onTap;

  const BranchActionLabel({required this.label, required this.onTap});
}

/// Footer for the conflict-resolution modal. Lays out four button kinds:
///
///   - "Keep all mine" (always first, outlined) — picks the local branch
///     for every field.
///   - "Keep all from {label}" (one outlined button per remote branch).
///   - "Save merge" (filled, primary CTA) — commits the merged value.
///   - "Review later" (text button, least prominent) — dismisses the
///     modal without writing anything.
///
/// The whole footer is a [Wrap] so narrow phones flow buttons onto a
/// second line rather than overflowing.
class ConflictBulkActions extends StatelessWidget {
  /// Remote branches the user can bulk-pick. Empty list is valid: the
  /// local branch is always rendered via [onKeepMine].
  final List<BranchActionLabel> branchOptions;

  /// Tap handler for the always-present "Keep all mine" button.
  final VoidCallback onKeepMine;

  /// Primary CTA — commits the user's current per-field selections as the
  /// merged result.
  final VoidCallback onSaveMerge;

  /// Dismisses the modal without writing; the conflict stays in the
  /// inbox for later.
  final VoidCallback onReviewLater;

  /// When false, the "Save merge" CTA is rendered disabled (typically
  /// because the user has not selected a value for every conflicting
  /// field yet).
  final bool enabled;

  const ConflictBulkActions({
    super.key,
    required this.branchOptions,
    required this.onSaveMerge,
    required this.onReviewLater,
    required this.onKeepMine,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          OutlinedButton(
            onPressed: onKeepMine,
            child: const Text('Keep all mine'),
          ),
          for (final branch in branchOptions)
            OutlinedButton(
              onPressed: branch.onTap,
              child: Text('Keep all from ${branch.label}'),
            ),
          TextButton(
            onPressed: onReviewLater,
            child: const Text('Review later'),
          ),
          FilledButton(
            onPressed: enabled ? onSaveMerge : null,
            child: const Text('Save merge'),
          ),
        ],
      ),
    );
  }
}
