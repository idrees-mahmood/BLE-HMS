// Runs the N-central probe. Mac-only.
//
// Usage on Mac:
//   cd harness/site_runner
//   flutter run -d macos --target=bin/probe_central.dart
//
// (flutter_reactive_ble requires the Flutter platform binding, so
// running via plain `dart run` is not supported.)

import 'dart:io';

import 'package:harness_site_runner/src/transport/n_central_probe.dart';

Future<void> main(List<String> args) async {
  var n = 3;
  for (var i = 0; i < args.length - 1; i++) {
    if (args[i] == '-n') n = int.parse(args[i + 1]);
  }
  stderr.writeln('Probing $n FlutterReactiveBle centrals concurrently...');
  final result = await probeNCentrals(n: n);
  stdout.writeln(result.summary());
  exit(result.successCount == n ? 0 : 1);
}
