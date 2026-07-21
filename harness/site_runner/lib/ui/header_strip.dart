// HeaderStrip — site name, director URL, connection status, and
// clock-skew estimate in a single row at the top of the F6 home
// screen.
//
// WsClient.isConnected and WsClient.clockOffsetMs are non-stream
// fields today, so the strip polls them on a 1Hz timer. ValueListenable
// could replace this later; polling keeps the contract surface minimal.

import 'dart:async';

import 'package:flutter/material.dart';

class HeaderStrip extends StatefulWidget {
  const HeaderStrip({
    super.key,
    required this.site,
    required this.directorUrl,
    required this.isConnected,
    required this.clockOffsetMs,
    this.pollInterval = const Duration(seconds: 1),
  });

  /// Site name from SiteConfig (e.g. 'A'). Rendered statically.
  final String site;

  /// Director WebSocket URL from SiteConfig. Rendered statically.
  final String directorUrl;

  /// Provides the current connection state. Polled, not subscribed —
  /// WsClient doesn't expose a stream for this today.
  final bool Function() isConnected;

  /// Provides the current clock-skew estimate (ms) or null if not
  /// yet known. Polled.
  final int? Function() clockOffsetMs;

  /// How often to re-poll the connection + skew fields.
  final Duration pollInterval;

  @override
  State<HeaderStrip> createState() => _HeaderStripState();
}

class _HeaderStripState extends State<HeaderStrip> {
  Timer? _timer;
  late bool _connected = widget.isConnected();
  late int? _skew = widget.clockOffsetMs();

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(widget.pollInterval, (_) {
      final nextConnected = widget.isConnected();
      final nextSkew = widget.clockOffsetMs();
      if (nextConnected != _connected || nextSkew != _skew) {
        setState(() {
          _connected = nextConnected;
          _skew = nextSkew;
        });
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final skewLabel = _skew == null
        ? 'Skew —'
        : (_skew! >= 0 ? 'Skew +${_skew}ms' : 'Skew ${_skew}ms');
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      color: theme.colorScheme.surfaceContainer,
      child: Row(
        children: [
          Expanded(
            child: Text(
              widget.directorUrl,
              style: theme.textTheme.bodyMedium,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          const SizedBox(width: 12),
          Text(skewLabel, style: theme.textTheme.bodyMedium),
          const SizedBox(width: 12),
          _ConnectionChip(connected: _connected),
        ],
      ),
    );
  }
}

class _ConnectionChip extends StatelessWidget {
  const _ConnectionChip({required this.connected});
  final bool connected;
  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = connected ? Colors.green : theme.colorScheme.error;
    final icon = connected ? Icons.check_circle : Icons.cancel;
    final label = connected ? 'Connected' : 'Disconnected';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, color: color, size: 18),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(color: color)),
      ],
    );
  }
}
