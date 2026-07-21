import 'package:flutter/material.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';

/// Sticky banner shown under the app bar whenever the tether is in a
/// degraded or error state. Hidden completely when [Tethered] or [Idle]
/// — keeps the UI clean while sync is healthy.
///
/// Only one banner ever shows at a time. Activity banners
/// (e.g. "✓ synced 4s ago") are a separate concern handled by the toast
/// host; this widget is for sticky degraded/error messaging only.
class TetherBanner extends StatelessWidget {
  final Stream<TetherStatus> stream;
  final TetherStatus initial;
  final VoidCallback? onPrimaryAction;

  const TetherBanner({
    super.key,
    required this.stream,
    this.initial = const Idle(),
    this.onPrimaryAction,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<TetherStatus>(
      stream: stream,
      initialData: initial,
      builder: (ctx, snap) {
        final s = snap.data ?? initial;
        final spec = _BannerSpec.from(s);
        if (spec == null) return const SizedBox.shrink();
        return Material(
          color: spec.bg,
          child: SafeArea(
            top: false,
            bottom: false,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${spec.title} — ${spec.body}',
                      style: TextStyle(
                        color: spec.fg,
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  if (spec.action != null && onPrimaryAction != null)
                    GestureDetector(
                      onTap: onPrimaryAction,
                      child: Text(
                        spec.action!,
                        style: TextStyle(
                          color: spec.fg,
                          fontSize: 12,
                          decoration: TextDecoration.underline,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BannerSpec {
  final Color bg;
  final Color fg;
  final String title;
  final String body;
  final String? action;

  const _BannerSpec({
    required this.bg,
    required this.fg,
    required this.title,
    required this.body,
    this.action,
  });

  /// Returns null when no banner should show (Tethered or Idle).
  static _BannerSpec? from(TetherStatus s) {
    return switch (s) {
      Tethered() => null,
      Idle() => null,
      Searching() || Disconnected() || Reconnecting() => const _BannerSpec(
          bg: Color(0xFFFFF3CD),
          fg: Color(0xFF5D4037),
          title: 'Working offline',
          body: 'patient data not syncing',
          action: 'Retry',
        ),
      AdapterOff() => const _BannerSpec(
          bg: Color(0xFFFFF3CD),
          fg: Color(0xFF5D4037),
          title: 'Bluetooth turned off',
          body: 'sync disabled',
          action: 'Open settings',
        ),
      PermissionMissing() => const _BannerSpec(
          bg: Color(0xFFFFEBEE),
          fg: Color(0xFFB71C1C),
          title: 'Bluetooth permission denied',
          body: 'sync disabled',
          action: 'Grant',
        ),
      Unsupported() => const _BannerSpec(
          bg: Color(0xFFFFEBEE),
          fg: Color(0xFFB71C1C),
          title: 'Sync unavailable',
          body: 'this device has no Bluetooth Low Energy hardware',
        ),
    };
  }
}
