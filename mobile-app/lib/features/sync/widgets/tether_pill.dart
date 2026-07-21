import 'package:flutter/material.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';

/// Persistent indicator of the mesh tether's state. Lives in the app
/// bar's actions slot of every screen via [AppShell]. Tapping opens the
/// status sheet.
class TetherPill extends StatelessWidget {
  final Stream<TetherStatus> stream;
  final TetherStatus initial;
  final VoidCallback? onTap;

  const TetherPill({
    super.key,
    required this.stream,
    this.initial = const Idle(),
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<TetherStatus>(
      stream: stream,
      initialData: initial,
      builder: (ctx, snap) {
        final s = snap.data ?? initial;
        final spec = _PillSpec.from(s);
        return InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: spec.bg,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: spec.dot,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  spec.label,
                  style: TextStyle(fontSize: 11, color: spec.fg),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Visual recipe per [TetherStatus] subclass. Centralised so the
/// banner widget and any future surface render the same colours.
class _PillSpec {
  final Color bg;
  final Color fg;
  final Color dot;
  final String label;

  const _PillSpec(this.bg, this.fg, this.dot, this.label);

  static _PillSpec from(TetherStatus s) {
    return switch (s) {
      Tethered(deviceName: final n) =>
        _PillSpec(Colors.white24, Colors.white, const Color(0xFF5DD672), n),
      Searching() => _PillSpec(
          const Color(0xFFFFC107),
          const Color(0xFF5D4037),
          const Color(0xFF5D4037),
          'Searching…',
        ),
      Reconnecting(attempt: final a) => _PillSpec(
          const Color(0xFFFFC107),
          const Color(0xFF5D4037),
          const Color(0xFF5D4037),
          'Reconnecting ($a)',
        ),
      Disconnected() => _PillSpec(
          const Color(0xFFFFC107),
          const Color(0xFF5D4037),
          const Color(0xFF5D4037),
          'Disconnected',
        ),
      AdapterOff() => _PillSpec(
          const Color(0xFFFFC107),
          const Color(0xFF5D4037),
          const Color(0xFF5D4037),
          'Bluetooth off',
        ),
      PermissionMissing() => _PillSpec(
          const Color(0xFFE57373),
          Colors.white,
          Colors.white,
          'Permissions needed',
        ),
      Unsupported() => _PillSpec(
          const Color(0xFFE57373),
          Colors.white,
          Colors.white,
          'BT unsupported',
        ),
      Idle() => _PillSpec(
          Colors.white24,
          Colors.white70,
          Colors.white54,
          'Connecting…',
        ),
    };
  }
}
