import 'dart:io';

import 'package:harness_director/src/cli.dart';

/// Director CLI entrypoint.
///
/// All logic lives in `lib/src/cli.dart`'s [runCli] so unit tests can
/// invoke the command runner in-process. Subcommands:
///   - `serve`    : long-running WebSocket + admin HTTP server.
///   - `prepare`  : POST scenario YAML to a running director.
///   - `begin`    : POST `/admin/begin`.
///   - `end`      : POST `/admin/end`.
///   - `report`   : render Markdown report from the per-test SQLite DB.
Future<void> main(List<String> args) async {
  final code = await runCli(args);
  if (code != 0) exit(code);
}
