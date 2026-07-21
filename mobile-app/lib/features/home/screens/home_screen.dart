import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:hms_offline/core/utils/date_formatter.dart';
import 'package:hms_offline/features/home/bloc/home_cubit.dart';
import 'package:hms_offline/features/sync/bloc/sync_bloc.dart';
import 'package:hms_offline/features/sync/bloc/sync_state.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocListener<SyncBloc, SyncState>(
      listener: (context, syncState) {
        context.read<HomeCubit>().updateFromSyncState(syncState);
      },
      child: BlocBuilder<HomeCubit, HomeStats>(
        builder: (context, stats) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              _StatusBanner(stats: stats),
              const SizedBox(height: 24),
              Text('Quick Actions', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 12),
              const _QuickActionGrid(),
            ],
          );
        },
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  final HomeStats stats;

  const _StatusBanner({required this.stats});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.circle,
                  size: 12,
                  color: stats.bleActive ? Colors.green : Colors.grey,
                ),
                const SizedBox(width: 8),
                Text(stats.bleActive ? 'BLE Active' : 'BLE Inactive'),
                const Spacer(),
                Text('${stats.peerCount} peer${stats.peerCount == 1 ? '' : 's'}'),
              ],
            ),
            const Divider(height: 16),
            Text('${stats.patientCount} patients on device'),
            if (stats.lastSyncTime != null)
              Text('Last sync: ${DateFormatter.timeAgo(stats.lastSyncTime!)}'),
          ],
        ),
      ),
    );
  }
}

class _QuickActionGrid extends StatelessWidget {
  const _QuickActionGrid();

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 1.4,
      children: [
        _ActionCard(
          icon: Icons.people,
          label: 'Patients',
          onTap: () => context.go('/patients'),
        ),
        _ActionCard(
          icon: Icons.person_add,
          label: 'Add Patient',
          onTap: () => context.go('/patients/new'),
        ),
        _ActionCard(
          icon: Icons.sync,
          label: 'Sync Status',
          onTap: () => context.go('/sync'),
        ),
        _ActionCard(
          icon: Icons.settings,
          label: 'Settings',
          onTap: () => context.go('/settings'),
        ),
      ],
    );
  }
}

class _ActionCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _ActionCard({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 32),
            const SizedBox(height: 8),
            Text(label, style: Theme.of(context).textTheme.labelLarge),
          ],
        ),
      ),
    );
  }
}