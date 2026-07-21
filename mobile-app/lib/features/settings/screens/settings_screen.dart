import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hms_offline/core/router/app_dependencies.dart';
import 'package:hms_offline/data/database/app_database.dart';
import 'package:hms_offline/features/settings/cubit/theme_cubit.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  /// Locally-cached value of `device_metadata.show_conflict_toasts`.
  /// Loaded once in [initState]; switch flips it optimistically then
  /// writes through to the DAO. `null` while loading.
  bool? _showConflictToasts;

  @override
  void initState() {
    super.initState();
    _loadShowConflictToasts();
  }

  Future<void> _loadShowConflictToasts() async {
    final db = context.read<AppDatabase>();
    final v = await db.deviceMetadataDao.getShowConflictToasts();
    if (!mounted) return;
    setState(() => _showConflictToasts = v);
  }

  @override
  Widget build(BuildContext context) {
    final syncRepo = context.read<AppDependencies>().syncRepo;
    return FutureBuilder(
      future: syncRepo.getDeviceMetadata(),
      builder: (context, snapshot) {
        final meta = snapshot.data;
        return ListView(
          children: [
            const _SectionHeader('Device'),
            if (meta != null) ...[
              ListTile(
                title: const Text('Device name'),
                subtitle: Text(meta.deviceName),
                trailing: const Icon(Icons.edit),
                onTap: () => _editDeviceName(context, meta.deviceName),
              ),
              ListTile(
                title: const Text('Device ID'),
                subtitle: Text(meta.deviceId),
                trailing: IconButton(
                  icon: const Icon(Icons.copy),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: meta.deviceId));
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(const SnackBar(content: Text('Copied')));
                  },
                ),
              ),
            ],
            const _SectionHeader('Appearance'),
            BlocBuilder<ThemeCubit, AppThemeMode>(
              builder: (context, mode) {
                return ListTile(
                  title: const Text('Theme'),
                  subtitle: Text(mode.name),
                  trailing: const Icon(Icons.brightness_auto),
                  onTap: () => context.read<ThemeCubit>().cycle(),
                );
              },
            ),
            const _SectionHeader('Sync'),
            SwitchListTile(
              title: const Text('Auto-scan on startup'),
              value: true,
              onChanged: (_) {},
            ),
            SwitchListTile(
              title: const Text('Show inbound conflict toasts'),
              subtitle: const Text(
                'Brief notifications when a peer makes a concurrent '
                'edit. The conflict inbox always shows pending '
                'conflicts regardless of this setting.',
              ),
              value: _showConflictToasts ?? true,
              onChanged: _showConflictToasts == null
                  ? null
                  : (v) async {
                      final db = context.read<AppDatabase>();
                      setState(() => _showConflictToasts = v);
                      await db.deviceMetadataDao.setShowConflictToasts(v);
                    },
            ),
            const _SectionHeader('Data management'),
            ListTile(
              title: const Text('Clear sync logs'),
              leading: const Icon(Icons.delete_outline),
              onTap: () => _confirmClearLogs(context),
            ),
            const _SectionHeader('About'),
            const ListTile(
              title: Text('Version'),
              trailing: Text('1.0.0+1'),
            ),
          ],
        );
      },
    );
  }

  void _editDeviceName(BuildContext context, String current) {
    final controller = TextEditingController(text: current);
    showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Device name'),
          content: TextField(controller: controller),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Save'),
            ),
          ],
        );
      },
    );
  }

  void _confirmClearLogs(BuildContext context) {
    showDialog(
      context: context,
      builder: (_) {
        return AlertDialog(
          title: const Text('Clear sync logs?'),
          content: const Text('This cannot be undone.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () async {
                final cutoff = DateTime.now();
                await context.read<AppDependencies>().syncRepo.clearLogsOlderThan(cutoff);
                if (context.mounted) {
                  Navigator.pop(context);
                }
              },
              child: const Text('Clear'),
            ),
          ],
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  final String title;

  const _SectionHeader(this.title);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
      child: Text(
        title.toUpperCase(),
        style: Theme.of(context)
            .textTheme
            .labelSmall
            ?.copyWith(color: Theme.of(context).colorScheme.primary),
      ),
    );
  }
}