import 'dart:async';

import 'package:flutter/material.dart';
import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/features/sync/tether/conflict_notifier.dart';

/// Subscribes to [ConflictNotifier.events] and surfaces each as a
/// SnackBar over its child subtree. Two variants land here:
///
///  * [ConflictKind.raised] — a peer wrote a concurrent edit and a
///    branch was queued locally. Toast shows a 4 s SnackBar with a
///    "Review" action that invokes [onViewTapped] (router wires it to
///    the resolution modal).
///
///  * [ConflictKind.resolvedRemotely] — a peer merged a conflict that
///    affected us and the sentinel write closed our local branches.
///    Toast shows a 3 s passive SnackBar (no action).
///
/// Legacy [ConflictKind.insert] / [update] / [tombstone] kinds — pre-
/// Phase-A LWW UX — still render the original 5 s "View" SnackBar so
/// existing notifier consumers stay functional.
///
/// Inbound toasts are gated by an optional [showInboundToasts]
/// predicate; the surrounding settings-aware host reads
/// `device_metadata.show_conflict_toasts` and skips `messenger
/// .showSnackBar` when the user disabled inbound conflict toasts.
/// Resolution-success toasts and legacy kinds bypass the predicate.
///
/// Place high in the widget tree (e.g. inside the AppShell scaffold) so
/// the SnackBar overlays patient screens without blocking interaction.
class ConflictToastHost extends StatefulWidget {
  final ConflictNotifier notifier;
  final Widget child;
  final void Function(ConflictEvent)? onViewTapped;

  /// Synchronous predicate consulted before showing an inbound
  /// [ConflictKind.raised] toast. Returning `false` suppresses the
  /// SnackBar (the underlying branch is still recorded — the inbox
  /// dot remains visible). Defaults to "always show".
  final bool Function()? showInboundToasts;

  const ConflictToastHost({
    super.key,
    required this.notifier,
    required this.child,
    this.onViewTapped,
    this.showInboundToasts,
  });

  @override
  State<ConflictToastHost> createState() => _ConflictToastHostState();
}

class _ConflictToastHostState extends State<ConflictToastHost> {
  StreamSubscription<ConflictEvent>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.notifier.events.listen(_show);
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _show(ConflictEvent ev) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (messenger == null) return;

    switch (ev.kind) {
      case ConflictKind.raised:
        // User disabled inbound toasts? Drop the SnackBar entirely.
        // The branch row still exists; the inbox dot still shows.
        if (widget.showInboundToasts != null && !widget.showInboundToasts!()) {
          return;
        }
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 4),
            backgroundColor: const Color(0xFF212121),
            content: _toastBody(
              title: 'Concurrent edit on ${ev.dataType}',
              body: 'Tap Review to merge versions.',
            ),
            action: widget.onViewTapped == null
                ? null
                : SnackBarAction(
                    label: 'Review',
                    textColor: const Color(0xFF5DD672),
                    onPressed: () => widget.onViewTapped!(ev),
                  ),
          ),
        );
        return;
      case ConflictKind.resolvedRemotely:
        // Passive: no action button. We don't gate this on the
        // inbound-toast setting — the user explicitly cares that the
        // peer closed their conflict and there's nothing for them to
        // do about it. (Auto-dismiss in 3 s.)
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 3),
            backgroundColor: const Color(0xFF212121),
            content: _toastBody(
              title: 'Conflict resolved remotely',
              body: 'A peer merged ${ev.dataType} for you.',
            ),
          ),
        );
        return;
      case ConflictKind.insert:
      case ConflictKind.update:
      case ConflictKind.tombstone:
        // Legacy LWW kinds — keep the original 5 s "View" SnackBar
        // so pre-existing notifier consumers (vitals UX, etc.) are
        // unaffected by the Phase-B toast revamp.
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            duration: const Duration(seconds: 5),
            backgroundColor: const Color(0xFF212121),
            content: _toastBody(
              title: _titleFor(ev),
              body: _bodyFor(ev),
            ),
            action: widget.onViewTapped == null
                ? null
                : SnackBarAction(
                    label: 'View',
                    textColor: const Color(0xFF5DD672),
                    onPressed: () => widget.onViewTapped!(ev),
                  ),
          ),
        );
        return;
    }
  }

  Widget _toastBody({required String title, required String body}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
                fontWeight: FontWeight.w600, color: Colors.white),
          ),
          const SizedBox(height: 2),
          Text(
            body,
            style: const TextStyle(color: Colors.white70, fontSize: 12),
          ),
        ],
      ),
    );
  }

  String _titleFor(ConflictEvent ev) {
    switch (ev.kind) {
      case ConflictKind.insert:
        return 'New from ${ev.sourceStaffName}';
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

  String _bodyFor(ConflictEvent ev) {
    final fields = ev.fields.map((f) => f.name).join(', ');
    if (ev.fields.isEmpty) return ev.patientName;
    return '${ev.patientName} · $fields';
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
