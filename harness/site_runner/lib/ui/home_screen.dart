// HomeScreen — composes the three F6 panels (HeaderStrip,
// DevicesPanel, RunStatePanel) into the site_runner's top-level UI.
//
// Reads everything off the SiteRunner instance the app passes in.
// Stateless because all dynamic state lives in the panels' own
// stream subscriptions.

import 'package:flutter/material.dart';
import 'package:harness_site_runner/src/preflight/device_inventory.dart';
import 'package:harness_site_runner/src/run_state_broadcaster.dart';
import 'package:harness_site_runner/src/sim_phone_node.dart';

import 'devices_panel.dart';
import 'header_strip.dart';
import 'run_state_panel.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.siteName,
    required this.directorUrl,
    required this.inventory,
    required this.runStateBroadcaster,
    required this.isConnected,
    required this.clockOffsetMs,
    required this.onRescan,
    this.nodes = const [],
  });

  final String siteName;
  final String directorUrl;
  final DeviceInventory inventory;

  /// Nullable because the broadcaster doesn't exist until
  /// `SiteRunner.start()` runs. When null the run-state panel is
  /// rendered with an idle snapshot — gives the UI a graceful pre-
  /// start state rather than crashing on a null subscribe.
  final RunStateBroadcaster? runStateBroadcaster;

  final bool Function() isConnected;
  final int? Function() clockOffsetMs;
  final Future<void> Function() onRescan;

  /// Per-sim-slot SimPhoneNodes for live tether-status display.
  /// Empty in the legacy unit-test path.
  final List<SimPhoneNode> nodes;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('HMS Site Runner — Site $siteName'),
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeaderStrip(
            site: siteName,
            directorUrl: directorUrl,
            isConnected: isConnected,
            clockOffsetMs: clockOffsetMs,
          ),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                children: [
                  DevicesPanel(
                    snapshots: inventory.snapshots,
                    initial: inventory.current,
                    onRescan: onRescan,
                    nodes: nodes,
                  ),
                  RunStatePanel(
                    snapshots: runStateBroadcaster?.snapshots ??
                        const Stream.empty(),
                    initial: runStateBroadcaster?.current ??
                        const RunStateSnapshot(),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
