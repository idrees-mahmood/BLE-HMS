// RunStatePanel — renders the current scenario run from the
// RunStateBroadcaster stream. Same RunStateSnapshot the dashboard
// will consume; visualisation parity by construction (L8.6.2).
//
// Idle state shows "No run active". Active state shows test id,
// topology badge, current step, elapsed time. Aborted state colors
// the reason red. Elapsed time updates every second via a local
// Timer (snapshots only fire on lifecycle changes, not every tick).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:harness_shared/shared.dart';

class RunStatePanel extends StatefulWidget {
  const RunStatePanel({
    super.key,
    required this.snapshots,
    required this.initial,
    this.elapsedTickInterval = const Duration(seconds: 1),
  });

  final Stream<RunStateSnapshot> snapshots;
  final RunStateSnapshot initial;

  /// How often to tick the elapsed-time clock when a run is active.
  /// Tests override to fast-forward the tick.
  final Duration elapsedTickInterval;

  @override
  State<RunStatePanel> createState() => _RunStatePanelState();
}

class _RunStatePanelState extends State<RunStatePanel> {
  late RunStateSnapshot _snapshot = widget.initial;
  StreamSubscription<RunStateSnapshot>? _sub;
  Timer? _elapsedTicker;

  @override
  void initState() {
    super.initState();
    _sub = widget.snapshots.listen((s) {
      if (!mounted) return;
      setState(() => _snapshot = s);
    });
    _elapsedTicker = Timer.periodic(widget.elapsedTickInterval, (_) {
      if (!mounted || !_snapshot.isActive) return;
      // Force a rebuild so the elapsed-time string refreshes.
      setState(() {});
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    _elapsedTicker?.cancel();
    super.dispose();
  }

  String _elapsed() {
    if (_snapshot.startedAt == null) return '—';
    final end = _snapshot.endedAt ?? DateTime.now();
    final d = end.difference(_snapshot.startedAt!);
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    final hh = h > 0 ? '${h.toString().padLeft(2, '0')}:' : '';
    return '$hh${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.play_circle_outline,
                    color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('Current Run', style: theme.textTheme.titleMedium),
              ],
            ),
            const Divider(),
            if (!_snapshot.isActive && _snapshot.endedAt == null)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No run active.'),
              )
            else
              _runDetails(context),
          ],
        ),
      ),
    );
  }

  Widget _runDetails(BuildContext context) {
    final theme = Theme.of(context);
    final topology = _snapshot.topology?.name.toUpperCase() ?? 'UNKNOWN';
    final topologyColor = switch (_snapshot.topology) {
      RunTopology.hardware => Colors.deepPurple,
      RunTopology.hybrid => Colors.amber.shade800,
      RunTopology.sim => Colors.blueGrey,
      null => Colors.grey,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _row('Test ID',
            Text(_snapshot.testId ?? '—', overflow: TextOverflow.ellipsis)),
        _row(
          'Topology',
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: BoxDecoration(
              color: topologyColor.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(6),
            ),
            child: Text(topology,
                style: TextStyle(
                    color: topologyColor,
                    fontWeight: FontWeight.w700,
                    fontSize: 12)),
          ),
        ),
        _row('Step', Text(_snapshot.scenarioStep ?? '—')),
        _row('Elapsed', Text(_elapsed())),
        if (_snapshot.aborted)
          _row(
            'Aborted',
            Text(
              _snapshot.abortReason ?? 'unknown reason',
              style: TextStyle(
                color: theme.colorScheme.error,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }

  Widget _row(String label, Widget value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: 90,
              child: Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Colors.grey,
                    ),
              ),
            ),
            Expanded(child: value),
          ],
        ),
      );
}
