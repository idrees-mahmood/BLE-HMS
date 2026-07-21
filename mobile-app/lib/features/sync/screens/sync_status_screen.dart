import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/core/router/app_dependencies.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'dart:convert';

import 'package:hms_offline/data/models/conflict_event.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';
import 'package:hms_offline/features/sync/bloc/sync_bloc.dart';
import 'package:hms_offline/features/sync/bloc/sync_event.dart';
import 'package:hms_offline/features/sync/bloc/sync_state.dart';
import 'package:hms_offline/features/sync/widgets/ble_preflight_dialog.dart';
import 'package:hms_offline/features/sync/widgets/conflict_diff_sheet.dart';

class SyncStatusScreen extends StatelessWidget {
  const SyncStatusScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<SyncBloc, SyncState>(
      builder: (context, state) {
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _BleControlCard(state: state),
            const SizedBox(height: 16),
            if (state is SyncScanning && state.discoveredPeers.isNotEmpty)
              _DiscoveredDevicesList(peers: state.discoveredPeers),
            const SizedBox(height: 16),
            const _SyncHistorySection(),
            const SizedBox(height: 16),
            _DebugSection(state: state),
          ],
        );
      },
    );
  }
}

Future<void> _startScanWithPreflight(BuildContext context) async {
  // Loop once: if the user came back from settings (returned `true`
  // from the dialog), re-check. Otherwise we stop.
  final bloc = context.read<SyncBloc>();
  for (var attempt = 0; attempt < 2; attempt++) {
    final result = await BlePreflight().check();
    if (result.isReady) {
      bloc.add(const SyncStartScanEvent());
      return;
    }
    if (!context.mounted) return;
    final retry = await showBlePreflightDialog(context, result);
    if (!retry) return;
  }
}

class _BleControlCard extends StatelessWidget {
  final SyncState state;

  const _BleControlCard({required this.state});

  @override
  Widget build(BuildContext context) {
    final isScanning = state is SyncScanning;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                const Text('Bluetooth'),
                const Spacer(),
                Switch(
                  value: isScanning,
                  onChanged: (on) async {
                    if (on) {
                      await _startScanWithPreflight(context);
                    } else {
                      context.read<SyncBloc>().add(const SyncStopScanEvent());
                    }
                  },
                ),
              ],
            ),
            if (state is SyncInProgress) const LinearProgressIndicator(),
            if (state is SyncComplete)
              Text(
                'Last sync: ${(state as SyncComplete).summary.recordsReceived} received, ${(state as SyncComplete).summary.recordsSent} sent',
              ),
            if (state is SyncError)
              Text(
                'Error: ${(state as SyncError).message}',
                style: const TextStyle(color: Colors.red),
              ),
          ],
        ),
      ),
    );
  }
}

class _DiscoveredDevicesList extends StatelessWidget {
  final List<DiscoveredPeer> peers;

  const _DiscoveredDevicesList({required this.peers});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Discovered devices', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        ...peers.map(
          (peer) => Card(
            child: ListTile(
              title: Text(peer.deviceName),
              subtitle: Text('Last seen ${DateFormatter.timeAgo(peer.lastSeen)}'),
              trailing: FilledButton(
                onPressed: () {
                  context.read<SyncBloc>().add(SyncConnectToDeviceEvent(peer.deviceId));
                },
                child: const Text('Sync'),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _SyncHistorySection extends StatelessWidget {
  const _SyncHistorySection();

  @override
  Widget build(BuildContext context) {
    final syncRepo = context.read<AppDependencies>().syncRepo;
    return StreamBuilder<List<SyncLog>>(
      stream: syncRepo.watchRecentLogs(),
      builder: (context, snapshot) {
        final logs = snapshot.data ?? <SyncLog>[];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Sync history', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (logs.isEmpty)
              const Text('No sync history yet')
            else
              ...logs.take(10).map(
                    (log) {
                      final events = _parseConflictEvents(log.metadata);
                      return ListTile(
                        dense: true,
                        title: Text(
                          '${log.syncStatus} - ${log.recordsReceived} recv / ${log.recordsSent} sent',
                        ),
                        subtitle: Text(DateFormatter.toDisplayDateTime(log.syncTimestamp)),
                        leading: Icon(
                          log.syncStatus == 'success' ? Icons.check_circle : Icons.error,
                          color: log.syncStatus == 'success' ? Colors.green : Colors.red,
                        ),
                        trailing: events.isEmpty
                            ? null
                            : const Icon(Icons.chevron_right, size: 18),
                        onTap: events.isEmpty
                            ? null
                            : () => _showHistoryDiff(context, events),
                      );
                    },
                  ),
          ],
        );
      },
    );
  }
}

class _DebugSection extends StatelessWidget {
  final SyncState state;

  const _DebugSection({required this.state});

  @override
  Widget build(BuildContext context) {
    final syncRepo = context.read<AppDependencies>().syncRepo;
    return ExpansionTile(
      title: const Text('Debug'),
      children: [
        FutureBuilder<DeviceMetadataRow?>(
          future: syncRepo.getDeviceMetadata(),
          builder: (_, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return const SizedBox.shrink();
            }
            return ListTile(
              title: const Text('Lamport clock'),
              trailing: Text('${data.lamportClock}'),
            );
          },
        ),
      ],
    );
  }
}

List<ConflictEvent> _parseConflictEvents(String? metadata) {
  if (metadata == null || metadata.isEmpty) return const [];
  try {
    final decoded = jsonDecode(metadata) as List<dynamic>;
    return decoded
        .map((e) => ConflictEvent.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  } catch (_) {
    return const [];
  }
}

Future<void> _showHistoryDiff(
    BuildContext context, List<ConflictEvent> events) async {
  if (events.length == 1) {
    await ConflictDiffSheet.show(context, events.first);
    return;
  }
  // Multiple events in one sync — show a list, tap to drill into each.
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: events
            .map(
              (e) => ListTile(
                title: Text(e.patientName),
                subtitle: Text(
                  '${e.kind.name} · ${e.sourceStaffName}',
                ),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () {
                  Navigator.of(ctx).pop();
                  ConflictDiffSheet.show(context, e);
                },
              ),
            )
            .toList(),
      ),
    ),
  );
}