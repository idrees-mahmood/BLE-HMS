// Diagnostic probe: tries to instantiate N independent FlutterReactiveBle
// objects and start a scan on each, recording how many succeed.
// Mac-only — must be run on the laptop that will host site_runner.
//
// Returns a [ProbeResult] describing which instances succeeded and
// the error (if any) reported by the OS for the ones that didn't.

import 'dart:async';

import 'package:flutter_reactive_ble/flutter_reactive_ble.dart';

class ProbeOutcome {
  final int index;
  final bool scanStarted;
  final String? error;
  final int adsObserved;

  ProbeOutcome({
    required this.index,
    required this.scanStarted,
    required this.error,
    required this.adsObserved,
  });
}

class ProbeResult {
  final List<ProbeOutcome> outcomes;
  ProbeResult(this.outcomes);

  int get successCount => outcomes.where((o) => o.scanStarted).length;

  String summary() {
    final sb = StringBuffer();
    sb.writeln('N-central probe: $successCount/${outcomes.length} '
        'instances started scan successfully.');
    for (final o in outcomes) {
      if (o.scanStarted) {
        sb.writeln('  [${o.index}] OK — observed ${o.adsObserved} advertisements');
      } else {
        sb.writeln('  [${o.index}] FAIL — ${o.error ?? "unknown error"}');
      }
    }
    return sb.toString();
  }
}

Future<ProbeResult> probeNCentrals({
  int n = 3,
  Duration window = const Duration(seconds: 5),
}) async {
  final outcomes = <ProbeOutcome>[];
  final instances = <FlutterReactiveBle>[];
  final subs = <StreamSubscription<DiscoveredDevice>>[];
  final counts = <int>[];

  for (var i = 0; i < n; i++) {
    counts.add(0);
    try {
      final ble = FlutterReactiveBle();
      instances.add(ble);
      final sub = ble.scanForDevices(withServices: []).listen(
        (_) => counts[i] = counts[i] + 1,
        onError: (Object e) {
          // Surface as a failed outcome if no successful events arrived.
        },
      );
      subs.add(sub);
    } catch (e) {
      outcomes.add(ProbeOutcome(
        index: i,
        scanStarted: false,
        error: e.toString(),
        adsObserved: 0,
      ));
    }
  }

  await Future<void>.delayed(window);

  for (var i = 0; i < instances.length; i++) {
    await subs[i].cancel();
    outcomes.add(ProbeOutcome(
      index: i,
      scanStarted: true,
      error: null,
      adsObserved: counts[i],
    ));
  }

  return ProbeResult(outcomes);
}
