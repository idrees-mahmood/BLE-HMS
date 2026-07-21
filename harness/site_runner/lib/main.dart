// Site_runner Flutter macOS entry point. Loads SiteConfig from disk,
// spins up the SiteRunner with the production BLE stack (BLEManager
// + BleTransport + TetherSession per sim slot), then renders the F6
// HomeScreen against the runner's live data sources.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';
import 'package:hms_offline/features/sync/ble_manager.dart';
import 'package:hms_offline/features/sync/ble_preflight.dart';
import 'package:hms_offline/features/sync/message_handler.dart';
import 'package:hms_offline/features/sync/tether/tether_session.dart';

import 'src/ble/flutter_reactive_ble_adapter.dart';
import 'src/runner.dart';
import 'src/site_config.dart';
import 'src/worker/worker_main.dart';
import 'ui/home_screen.dart';

Future<void> main(List<String> args) async {
  if (args.contains('--child')) {
    final code = await runWorker(args);
    exit(code);
  }

  WidgetsFlutterBinding.ensureInitialized();

  final configPath = args.isNotEmpty
      ? args.first
      : '${Platform.environment['HOME']}/.fyp-harness/site.yaml';
  final yaml = await File(configPath).readAsString();
  final config = SiteConfig.parseYaml(yaml);

  final override = Platform.environment['ESP32_DEVICE_ID'];

  // Shared adapter status stream so all sim phones' TetherSessions
  // react to BT-off/on uniformly. FlutterReactiveBle().statusStream
  // is a SINGLE-SUBSCRIPTION stream — the second TetherSession
  // constructor would throw "Stream has already been listened to"
  // when it tried to .listen() on it. Wrap as broadcast so N
  // TetherSessions can subscribe in parallel.
  final adapterStatusStream =
      FlutterReactiveBle().statusStream.asBroadcastStream();
  // Surface BLE adapter status so a blind preflight scan is diagnosable at a
  // glance: `unauthorized` ⇒ macOS denied Bluetooth (Info.plist must carry
  // NSBluetoothAlwaysUsageDescription AND the app must be enabled in System
  // Settings → Privacy & Security → Bluetooth); `poweredOff` ⇒ BT off;
  // `ready` ⇒ good. A CLI proxy is exempt (Terminal's grant), so the app
  // going blind while the proxy sees the ESP points straight here.
  adapterStatusStream
      .listen((s) => stderr.writeln('[site_runner] BLE adapter status: $s'));

  final runner = SiteRunner(
    config: config,
    adapterFactory: FlutterReactiveBleAdapter.new,
    bleManagerFactory: () => BLEManager(const MessageHandler()),
    tetherSessionFactory: (mgr) => TetherSession(
      bleManager: mgr,
      preflight: BlePreflight(),
      adapterStatusStream: adapterStatusStream,
    ),
  );
  await runner.start(
    esp32DeviceId: (override != null && override.isNotEmpty) ? override : null,
  );

  runApp(SiteRunnerApp(runner: runner));
}

class SiteRunnerApp extends StatelessWidget {
  const SiteRunnerApp({super.key, required this.runner});
  final SiteRunner runner;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'HMS Site Runner',
      theme: ThemeData(
        useMaterial3: true,
        colorSchemeSeed: Colors.indigo,
      ),
      home: HomeScreen(
        siteName: runner.config.site,
        directorUrl: runner.config.homePc.url,
        inventory: runner.inventory,
        runStateBroadcaster: runner.runStateBroadcaster,
        isConnected: () => runner.wsClient?.isConnected ?? false,
        clockOffsetMs: () => runner.wsClient?.clockOffsetMs,
        onRescan: runner.rescanDevices,
        nodes: runner.nodes,
      ),
    );
  }
}
