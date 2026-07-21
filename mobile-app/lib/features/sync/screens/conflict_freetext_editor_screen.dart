import 'package:flutter/material.dart';

/// Full-screen editor used when the user needs to hand-merge a long-text
/// field (e.g. a clinical note) whose two branches disagree.
///
/// Layout:
///   - AppBar with a back/cancel button (calls [onCancel]) and a "Save"
///     action (calls [onSave] with the current contents of the edit pane).
///   - Body has three panels:
///       * "mine"   — read-only, shows [initialMine].
///       * "theirs" — read-only, shows [initialTheirs].
///       * "merged" — editable TextField pre-populated with [initialEdit].
///   - Responsive: on wide layouts (>= 720 dp) the mine/theirs panels sit
///     side-by-side above the edit pane; on narrow layouts they stack.
///
/// The widget is intentionally a plain `StatefulWidget` (not pushed by an
/// internal Navigator call) so callers can host it inside a sheet, a
/// dialog, or a route — they decide how to dismiss it via [onSave] /
/// [onCancel].
class ConflictFreetextEditor extends StatefulWidget {
  /// Human-readable field name, e.g. "clinical notes".
  final String fieldLabel;

  /// Local branch text, rendered read-only.
  final String initialMine;

  /// Remote branch text, rendered read-only.
  final String initialTheirs;

  /// Initial contents of the editable merge pane. Usually one of the two
  /// branches pre-selected by the caller.
  final String initialEdit;

  /// Called with the current text of the edit pane when the user taps
  /// Save. The caller is responsible for any Navigator.pop / persistence.
  final void Function(String) onSave;

  /// Called when the user taps the back/cancel action.
  final VoidCallback onCancel;

  /// Wide-layout breakpoint in logical pixels. Anything wider lays the
  /// mine/theirs panels side-by-side.
  static const double wideBreakpoint = 720;

  const ConflictFreetextEditor({
    super.key,
    required this.fieldLabel,
    required this.initialMine,
    required this.initialTheirs,
    required this.initialEdit,
    required this.onSave,
    required this.onCancel,
  });

  @override
  State<ConflictFreetextEditor> createState() => _ConflictFreetextEditorState();
}

class _ConflictFreetextEditorState extends State<ConflictFreetextEditor> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialEdit);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Cancel',
          onPressed: widget.onCancel,
        ),
        title: Text('Merge: ${widget.fieldLabel}'),
        actions: [
          TextButton.icon(
            onPressed: () => widget.onSave(_controller.text),
            icon: const Icon(Icons.check),
            label: const Text('Save'),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide =
                constraints.maxWidth >= ConflictFreetextEditor.wideBreakpoint;
            final readOnlyPanels = wide
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _ReadOnlyPanel(
                          label: 'mine',
                          text: widget.initialMine,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _ReadOnlyPanel(
                          label: 'theirs',
                          text: widget.initialTheirs,
                        ),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Expanded(
                        child: _ReadOnlyPanel(
                          label: 'mine',
                          text: widget.initialMine,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: _ReadOnlyPanel(
                          label: 'theirs',
                          text: widget.initialTheirs,
                        ),
                      ),
                    ],
                  );

            return Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // The two read-only panels share roughly the same vertical
                  // budget as the editor so both branches stay visible while
                  // the user types.
                  Flexible(flex: 1, child: readOnlyPanels),
                  const SizedBox(height: 12),
                  Text(
                    'Merged value',
                    style: theme.textTheme.labelMedium,
                  ),
                  const SizedBox(height: 4),
                  Flexible(
                    flex: 1,
                    child: TextField(
                      controller: _controller,
                      maxLines: null,
                      expands: true,
                      textAlignVertical: TextAlignVertical.top,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        hintText: 'Edit the merged text…',
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _ReadOnlyPanel extends StatelessWidget {
  final String label;
  final String text;

  const _ReadOnlyPanel({required this.label, required this.text});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        // ignore: deprecated_member_use
        color: scheme.surfaceContainerHighest.withOpacity(0.4),
        border: Border.all(color: scheme.outlineVariant),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          Expanded(
            child: SingleChildScrollView(
              child: Text(
                text.isEmpty ? '(empty)' : text,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontStyle: text.isEmpty ? FontStyle.italic : FontStyle.normal,
                  color:
                      text.isEmpty ? scheme.onSurfaceVariant : scheme.onSurface,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
