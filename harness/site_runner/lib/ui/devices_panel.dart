// DevicesPanel — F6's "what's connected right now" widget. Subscribes
// to a DeviceInventory snapshots stream and renders one row per
// device with kind icon, identifier, state badge, and RSSI/last-seen
// where applicable. Includes a Rescan button wired to a caller-
// supplied callback (site_runner.rescanDevices in production).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:harness_shared/shared.dart';
import 'package:harness_site_runner/src/preflight/device_inventory.dart';
import 'package:harness_site_runner/src/sim_phone_node.dart';
import 'package:hms_offline/features/sync/tether/tether_status.dart';

class DevicesPanel extends StatefulWidget {
  const DevicesPanel({
    super.key,
    required this.snapshots,
    required this.initial,
    required this.onRescan,
    this.rescanInFlight = false,
    this.nodes = const [],
  });

  /// Stream of inventory updates. Tests pass a controlled stream;
  /// production passes `runner.inventory.snapshots`.
  final Stream<DeviceInventorySnapshot> snapshots;

  /// Initial snapshot to render before any stream events arrive.
  /// Tests pass a constructed snapshot; production passes
  /// `runner.inventory.current`.
  final DeviceInventorySnapshot initial;

  /// Callback fired when the operator presses Rescan. Production
  /// wires this to `runner.rescanDevices()`.
  final Future<void> Function() onRescan;

  /// When true, the Rescan button is disabled and shows a spinner.
  final bool rescanInFlight;

  /// Per-sim-phone SimPhoneNodes. When non-empty, the panel renders a
  /// "Tether status" section showing live TetherStatus for each.
  final List<SimPhoneNode> nodes;

  @override
  State<DevicesPanel> createState() => _DevicesPanelState();
}

class _DevicesPanelState extends State<DevicesPanel> {
  late DeviceInventorySnapshot _snapshot = widget.initial;
  StreamSubscription<DeviceInventorySnapshot>? _sub;
  bool _localRescanInFlight = false;

  @override
  void initState() {
    super.initState();
    _sub = widget.snapshots.listen((s) {
      if (!mounted) return;
      setState(() => _snapshot = s);
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  Future<void> _onRescanPressed() async {
    if (_localRescanInFlight || widget.rescanInFlight) return;
    setState(() => _localRescanInFlight = true);
    try {
      await widget.onRescan();
    } finally {
      if (mounted) {
        setState(() => _localRescanInFlight = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scanning = _localRescanInFlight || widget.rescanInFlight;
    return Card(
      margin: const EdgeInsets.all(12),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.devices, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Text('Devices', style: theme.textTheme.titleMedium),
                const Spacer(),
                if (scanning)
                  const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                else
                  TextButton.icon(
                    onPressed: _onRescanPressed,
                    icon: const Icon(Icons.refresh, size: 16),
                    label: const Text('Rescan'),
                  ),
              ],
            ),
            const Divider(),
            if (_snapshot.devices.isEmpty)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text('No devices configured.'),
              )
            else
              ..._snapshot.devices.map(
                (d) => _DeviceRow(
                  device: d,
                  lastSeenAtMs: _snapshot.lastSeenByKey[
                      '${d.kind}|${d.deviceId ?? ''}'],
                ),
              ),
            if (widget.nodes.isNotEmpty) ...[
              const Divider(),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Text(
                  'Tether status',
                  style: theme.textTheme.titleSmall,
                ),
              ),
              for (final node in widget.nodes)
                _TetherStatusRow(node: node),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeviceRow extends StatelessWidget {
  const _DeviceRow({required this.device, this.lastSeenAtMs});

  final DeviceStatus device;
  final int? lastSeenAtMs;

  IconData _iconFor() => switch (device.kind) {
        'esp32' => Icons.memory,
        'phone' => Icons.phone_android,
        'sim' => Icons.developer_board,
        _ => Icons.device_unknown,
      };

  Color _stateColor(BuildContext context) {
    final theme = Theme.of(context);
    return switch (device.state) {
      DeviceState.present => Colors.green,
      DeviceState.missing => theme.colorScheme.error,
      DeviceState.unreachable => Colors.orange,
      DeviceState.scheduled => Colors.blueGrey,
    };
  }

  String _stateLabel() => switch (device.state) {
        DeviceState.present => 'Reachable',
        DeviceState.missing => 'Missing',
        DeviceState.unreachable => 'Unreachable',
        DeviceState.scheduled => 'Scheduled',
      };

  String _identifier() => device.deviceId ?? '${device.kind} (aggregate)';

  String? _ageLabel(int? nowMs) {
    if (lastSeenAtMs == null || nowMs == null) return null;
    final ageMs = nowMs - lastSeenAtMs!;
    if (ageMs < 1000) return 'just now';
    if (ageMs < 60 * 1000) return '${ageMs ~/ 1000}s ago';
    if (ageMs < 60 * 60 * 1000) {
      return '${ageMs ~/ (60 * 1000)}m ago';
    }
    return '${ageMs ~/ (60 * 60 * 1000)}h ago';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final age = _ageLabel(nowMs);
    final ageSuffix = age == null ? '' : ' · last seen $age';
    final rssiSuffix = device.rssi == null ? '' : ' · ${device.rssi} dBm';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Icon(_iconFor(), size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _identifier(),
                  style: theme.textTheme.bodyMedium,
                  overflow: TextOverflow.ellipsis,
                ),
                if (rssiSuffix.isNotEmpty || ageSuffix.isNotEmpty)
                  Text(
                    'kind: ${device.kind}$rssiSuffix$ageSuffix',
                    style: theme.textTheme.bodySmall,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _stateColor(context).withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              _stateLabel(),
              style: TextStyle(
                color: _stateColor(context),
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TetherStatusRow extends StatelessWidget {
  const _TetherStatusRow({required this.node});

  final SimPhoneNode node;

  IconData _iconFor(TetherStatus s) {
    if (s is Tethered) return Icons.bluetooth_connected;
    if (s is Searching) return Icons.bluetooth_searching;
    if (s is Reconnecting) return Icons.sync_problem;
    if (s is AdapterOff) return Icons.bluetooth_disabled;
    if (s is PermissionMissing) return Icons.lock_outline;
    if (s is Unsupported) return Icons.error_outline;
    return Icons.bluetooth;
  }

  Color _colorFor(BuildContext context, TetherStatus s) {
    final theme = Theme.of(context);
    if (s is Tethered) return Colors.green;
    if (s is Reconnecting) return Colors.orange;
    if (s is AdapterOff || s is PermissionMissing || s is Unsupported) {
      return theme.colorScheme.error;
    }
    return Colors.grey;
  }

  String _describe(TetherStatus s) {
    if (s is Tethered) {
      return 'Tethered to ${s.deviceId} (${s.rssi} dBm)';
    }
    if (s is Searching) return 'Searching...';
    if (s is Reconnecting) return 'Reconnecting (attempt ${s.attempt})';
    if (s is Disconnected) return 'Disconnected (${s.reason})';
    if (s is PermissionMissing) return '${s.which} permission missing';
    if (s is AdapterOff) return 'Bluetooth off';
    if (s is Unsupported) return 'No BLE hardware';
    return 'Idle';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return StreamBuilder<TetherStatus>(
      stream: node.statusStream,
      initialData: node.tetherStatus,
      builder: (context, snapshot) {
        final status = snapshot.data ?? const Idle();
        final color = _colorFor(context, status);
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(_iconFor(status), size: 18, color: color),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.virtualPhone.deviceId,
                      style: theme.textTheme.bodyMedium,
                    ),
                    Text(
                      _describe(status),
                      style: theme.textTheme.bodySmall?.copyWith(color: color),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
