import 'dart:async';
import 'dart:io';

import 'package:args/args.dart';

import 'package:headless_runner/src/headless_client.dart';

Future<void> main(List<String> args) async {
  final parser = ArgParser()
    ..addOption('site', abbr: 's', defaultsTo: 'A',
        help: 'Site identifier (A, B, C, ...)')
    ..addOption('url', abbr: 'u', defaultsTo: 'ws://localhost:8085',
        help: 'Director WebSocket URL')
    ..addOption('token', abbr: 't',
        help: 'Auth token (or set HOME_PC_TOKEN env)')
    ..addOption('sim-slots', defaultsTo: '1',
        help: 'Number of sim slots to advertise')
    ..addFlag('help', abbr: 'h', negatable: false);

  final parsed = parser.parse(args);
  if (parsed['help'] as bool) {
    stderr.writeln('Headless site runner — connects to director, speaks WS protocol.');
    stderr.writeln('');
    stderr.writeln('Usage: dart run bin/headless_runner.dart [options]');
    stderr.writeln(parser.usage);
    exit(0);
  }

  final site = parsed['site'] as String;
  final url = parsed['url'] as String;
  final token = (parsed['token'] as String?) ??
      Platform.environment['HOME_PC_TOKEN'] ??
      'secret';
  final simSlots = int.parse(parsed['sim-slots'] as String);

  final client = HeadlessClient(
    site: site,
    url: url,
    token: token,
    simSlots: simSlots,
  );

  final done = Completer<void>();
  ProcessSignal.sigint.watch().listen((_) async {
    stderr.writeln('\nShutting down...');
    await client.dispose();
    done.complete();
  });

  try {
    await client.connectAndRegister();
    stderr.writeln('Headless runner active. Press Ctrl-C to stop.');
    await done.future;
  } catch (e) {
    stderr.writeln('Fatal: $e');
    await client.dispose();
    exit(1);
  }
}
