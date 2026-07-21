// harness/director/lib/src/dashboard/dashboard_hub.dart
import 'dart:convert';

import 'package:harness_shared/shared.dart' show RunStateSnapshot;

import '../orchestration/run_registry.dart';
import 'runs_index.dart';
import 'site_snapshot.dart';

/// The dashboard's broadcast hub. Each subscribed client is a
/// `void Function(String)` sink (typically a WebSocket sink wrapped
/// to ignore errors). On `subscribe`, the hub immediately pushes
/// the initial snapshot of all four kinds; subsequent `notify*`
/// calls broadcast to every subscriber.
///
/// Pure state-on-demand: the hub does not cache the four snapshots
/// — it builds them from `registry` / `scenariosJsonProvider` /
/// `runsIndex` / the last `notifyRunState` snapshot at each
/// broadcast. Cheap for the small data sizes in v1 (≤ 10 sites,
/// ≤ 50 scenarios, ≤ N runs in history).
class DashboardHub {
  final RunRegistry registry;
  final RunsIndex runsIndex;
  final List<Map<String, Object?>> Function() scenariosJsonProvider;

  /// Latest run-state snapshot — held in memory so a fresh subscribe
  /// can replay it as part of the initial snapshot. Null until the
  /// first run launches.
  RunStateSnapshot? _latestRunState;

  final Set<void Function(String)> _subscribers = {};

  DashboardHub({
    required this.registry,
    required this.runsIndex,
    required this.scenariosJsonProvider,
  });

  /// Add a subscriber and immediately push the four initial snapshots.
  void subscribe(void Function(String) sink) {
    _subscribers.add(sink);
    sink(_envelope('sites_update', {'sites': _sitesJson()}));
    sink(_envelope('scenarios_update', {'scenarios': scenariosJsonProvider()}));
    final runStateJson = _latestRunState?.toJson() ?? <String, Object?>{};
    sink(_envelope('run_state', {'snapshot': runStateJson}));
    sink(_envelope('history_update', {'runs': _historyJson()}));
  }

  void unsubscribe(void Function(String) sink) {
    _subscribers.remove(sink);
  }

  void notifySitesChanged() {
    _broadcast(_envelope('sites_update', {'sites': _sitesJson()}));
  }

  void notifyScenariosChanged() {
    _broadcast(
        _envelope('scenarios_update', {'scenarios': scenariosJsonProvider()}));
  }

  void notifyRunState(RunStateSnapshot snapshot) {
    _latestRunState = snapshot;
    _broadcast(_envelope('run_state', {'snapshot': snapshot.toJson()}));
  }

  void notifyHistoryChanged() {
    _broadcast(_envelope('history_update', {'runs': _historyJson()}));
  }

  // --- internals --------------------------------------------------------

  List<Map<String, Object?>> _sitesJson() {
    final out = <Map<String, Object?>>[];
    for (final site in registry.registeredSites) {
      final laptop = registry.laptopFor(site)!;
      out.add(SiteSnapshot(
        site: site,
        connected: true, // registered = currently WS-connected
        simSlots: laptop.simSlots,
        attachedPhones: laptop.attachedPhones.toList(),
        availableEsps: laptop.availableEsps.toList(),
      ).toJson());
    }
    return out;
  }

  List<Map<String, Object?>> _historyJson() =>
      runsIndex.scan().map((e) => e.toJson()).toList();

  String _envelope(String kind, Map<String, Object?> body) =>
      jsonEncode({'kind': kind, ...body});

  void _broadcast(String frame) {
    for (final sink in _subscribers.toList()) {
      try {
        sink(frame);
      } catch (_) {
        // Dead sink — drop it. Next iteration's snapshot will be
        // a smaller subscriber set.
        _subscribers.remove(sink);
      }
    }
  }
}
