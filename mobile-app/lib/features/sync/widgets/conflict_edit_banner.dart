import 'package:flutter/material.dart';

/// Non-blocking banner shown at the top of the patient / medical-record
/// edit form when the row has unresolved conflict branches.
///
/// Behaviour:
///  - Tapping the banner anywhere except the close icon invokes
///    [onReview] — the host wires that to `ConflictResolutionScreen.show`.
///  - Tapping the close icon hides the banner for the lifetime of the
///    widget (i.e. dismiss-per-form-session). The next time the user
///    re-opens the edit screen the banner reappears so they can't lose
///    visibility of the pending conflict.
///  - The banner does NOT block typing into the form — the user's edits
///    save to their current view; merging happens through the modal.
class ConflictEditBanner extends StatefulWidget {
  /// Total branches awaiting resolution for this row, including the
  /// local edited row. Rendered verbatim in the banner copy.
  final int branchCount;

  /// Invoked on tap (excluding the close icon). The host opens the
  /// resolution modal.
  final VoidCallback onReview;

  const ConflictEditBanner({
    super.key,
    required this.branchCount,
    required this.onReview,
  });

  @override
  State<ConflictEditBanner> createState() => _ConflictEditBannerState();
}

class _ConflictEditBannerState extends State<ConflictEditBanner> {
  bool _dismissed = false;

  @override
  Widget build(BuildContext context) {
    if (_dismissed) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Material(
      color: scheme.tertiaryContainer,
      child: InkWell(
        onTap: widget.onReview,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(Icons.compare_arrows, color: scheme.onTertiaryContainer),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'This record has ${widget.branchCount} unresolved '
                  'versions. Your edits save to your current view; '
                  'tap to review and merge.',
                  style: TextStyle(color: scheme.onTertiaryContainer),
                ),
              ),
              IconButton(
                tooltip: 'Dismiss',
                icon: Icon(Icons.close, color: scheme.onTertiaryContainer),
                onPressed: () => setState(() => _dismissed = true),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
