import 'package:flutter/material.dart';

/// Inline, git-style line diff between two free-text values.
///
/// Designed for short clinical notes / long-text fields where the user is
/// hand-merging two concurrent edits. Renders monospaced lines with `+`/`-`
/// markers similar to a unified diff hunk.
///
/// Algorithm: a naive line-by-line walk with no LCS optimisation. The
/// inputs are split on `\n`; for each line index `i` shared by both
/// sides, an equal line is emitted as a single grey context line. If the
/// lines at index `i` differ, the `mine` line is emitted as a `-` line
/// followed by the `theirs` line as a `+` line. Lines past the end of the
/// shorter side become pure removes (mine longer) or pure adds (theirs
/// longer). This is O(n+m) and good enough for the short note fields the
/// app exposes — a proper Myers diff would be overkill and harder to
/// review at a glance.
///
/// Theming: removed lines use `colorScheme.error`, added lines use
/// `colorScheme.tertiary` (Material 3 has no semantic "success" colour, so
/// tertiary is the conventional substitute for additive deltas). Context
/// lines use `colorScheme.onSurfaceVariant`.
class ConflictFreetextDiff extends StatelessWidget {
  /// The local branch's text (rendered as the "-" / removed side).
  final String mine;

  /// The remote branch's text (rendered as the "+" / added side).
  final String theirs;

  const ConflictFreetextDiff({
    super.key,
    required this.mine,
    required this.theirs,
  });

  List<_DiffLine> _diff() {
    final mineLines = mine.split('\n');
    final theirsLines = theirs.split('\n');
    final out = <_DiffLine>[];
    final n = mineLines.length > theirsLines.length
        ? mineLines.length
        : theirsLines.length;
    for (var i = 0; i < n; i++) {
      final a = i < mineLines.length ? mineLines[i] : null;
      final b = i < theirsLines.length ? theirsLines[i] : null;
      if (a != null && b != null && a == b) {
        out.add(_DiffLine(kind: _DiffKind.same, text: a));
      } else {
        if (a != null) {
          out.add(_DiffLine(kind: _DiffKind.remove, text: a));
        }
        if (b != null) {
          out.add(_DiffLine(kind: _DiffKind.add, text: b));
        }
      }
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lines = _diff();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final line in lines)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
            color: switch (line.kind) {
              // ignore: deprecated_member_use
              _DiffKind.add => scheme.tertiaryContainer.withOpacity(0.35),
              // ignore: deprecated_member_use
              _DiffKind.remove => scheme.errorContainer.withOpacity(0.35),
              _DiffKind.same => null,
            },
            child: Text(
              '${line.kind.marker} ${line.text}',
              style: TextStyle(
                fontFamily: 'monospace',
                fontFeatures: const [FontFeature.tabularFigures()],
                fontSize: theme.textTheme.bodySmall?.fontSize,
                color: switch (line.kind) {
                  _DiffKind.add => scheme.tertiary,
                  _DiffKind.remove => scheme.error,
                  _DiffKind.same => scheme.onSurfaceVariant,
                },
              ),
            ),
          ),
      ],
    );
  }
}

enum _DiffKind {
  same(' '),
  // U+2212 minus sign, matching the visual "−" asserted by tests.
  remove('−'),
  add('+');

  final String marker;
  const _DiffKind(this.marker);
}

class _DiffLine {
  final _DiffKind kind;
  final String text;
  const _DiffLine({required this.kind, required this.text});
}
