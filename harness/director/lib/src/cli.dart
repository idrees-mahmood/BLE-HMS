/// Director CLI — `package:args` `CommandRunner` wiring.
///
/// Subcommands:
///   - `serve`    : run the WebSocket + management HTTP server.
///   - `prepare`  : POST a scenario YAML to `/admin/prepare` on a
///                  running director.
///   - `begin`    : POST `/admin/begin` to start a prepared run.
///   - `end`      : POST `/admin/end` to terminate a run.
///   - `report`   : open the per-test SQLite directly and render the
///                  Markdown report. Does NOT need a live director.
///
/// Factored out of `bin/director.dart` so unit tests can invoke
/// [runCli] directly without spawning a subprocess.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:args/args.dart';
import 'package:args/command_runner.dart';
import 'package:http/http.dart' as http;
import 'package:sqlite3/sqlite3.dart';

import 'orchestration/report_renderer.dart';
import 'server.dart';

/// Entry-point used by both `bin/director.dart` and the test harness.
///
/// Returns the process exit code; on success returns 0. Errors are
/// printed to [stderrSink]; non-zero exit codes follow the `sysexits`
/// conventions (64 = usage error).
///
/// [stdoutSink] / [stderrSink] default to the real stdio sinks but
/// can be overridden in tests to capture output. [httpClient] is
/// injectable so the management subcommands can be exercised against
/// a fake server in unit tests if desired.
Future<int> runCli(
  List<String> args, {
  IOSink? stdoutSink,
  IOSink? stderrSink,
  http.Client? httpClient,
}) async {
  final out = stdoutSink ?? stdout;
  final err = stderrSink ?? stderr;

  final runner = CommandRunner<int>(
    'director',
    'Test-harness director — orchestrates PREPARE/BEGIN/END runs.',
  )
    ..addCommand(_ServeCommand(out: out, err: err))
    ..addCommand(_PrepareCommand(out: out, err: err, client: httpClient))
    ..addCommand(_BeginCommand(out: out, err: err, client: httpClient))
    ..addCommand(_EndCommand(out: out, err: err, client: httpClient))
    ..addCommand(_ReportCommand(out: out, err: err));

  try {
    final code = await runner.run(args);
    return code ?? 0;
  } on UsageException catch (e) {
    err.writeln(e.message);
    err.writeln(e.usage);
    return 64;
  }
}

/// Resolves the shared-secret token from the `--token` flag, falling
/// back to the `HOME_PC_TOKEN` env var. Returns null when neither is
/// supplied, so the caller can emit a usage error.
String? _resolveToken(ArgResults a) {
  final flag = a['token'] as String? ?? '';
  if (flag.isNotEmpty) return flag;
  final env = Platform.environment['HOME_PC_TOKEN'];
  if (env != null && env.isNotEmpty) return env;
  return null;
}

// ===========================================================================
// `serve` — start the director server.
// ===========================================================================
class _ServeCommand extends Command<int> {
  final IOSink out;
  final IOSink err;

  _ServeCommand({required this.out, required this.err}) {
    argParser
      ..addOption('port',
          defaultsTo: '8080', help: 'TCP port to listen on (0 = OS-assigned).')
      ..addOption('db-dir',
          defaultsTo: 'events',
          help: 'Directory for events_{test_id}.db files.')
      ..addOption('token',
          defaultsTo: '',
          help: 'Shared-secret token. May also come from HOME_PC_TOKEN.')
      ..addOption('scenarios-dir',
          defaultsTo: 'harness/scenarios/example',
          help: 'Directory containing .dart scenario files for ScenarioWatcher. Empty disables.');
  }

  @override
  String get name => 'serve';

  @override
  String get description =>
      'Run the WebSocket + admin HTTP server (the long-running director).';

  @override
  Future<int> run() async {
    final a = argResults!;
    final token = _resolveToken(a);
    if (token == null) {
      err.writeln(
          'error: --token (or HOME_PC_TOKEN) is required for `serve`');
      return 64;
    }
    final port = int.tryParse(a['port'] as String);
    if (port == null) {
      err.writeln('error: --port must be an integer');
      return 64;
    }
    final dbDir = a['db-dir'] as String;

    final scenariosDir = (a['scenarios-dir'] as String).isEmpty
        ? null
        : a['scenarios-dir'] as String;

    // Diagnostic: warn loudly if the directory doesn't exist. Without this,
    // ScenarioWatcher silently treats a missing dir as "no scenarios" and
    // /api/scenarios returns []. Surfacing this at startup makes
    // misconfigured paths visible.
    if (scenariosDir != null && !Directory(scenariosDir).existsSync()) {
      err.writeln(
        'warning: --scenarios-dir "$scenariosDir" does not exist (resolved from '
        'cwd ${Directory.current.path}); /api/scenarios will return an empty '
        'catalogue until the directory exists or --scenarios-dir is corrected',
      );
    }

    final server = await DirectorServer.start(
      port: port,
      dbDir: dbDir,
      token: token,
      scenariosDir: scenariosDir,
    );
    out.writeln('director listening on port ${server.port}, dbDir=$dbDir');

    final completer = Completer<int>();
    late StreamSubscription<ProcessSignal> sigintSub;
    sigintSub = ProcessSignal.sigint.watch().listen((_) async {
      out.writeln('shutdown');
      await server.close();
      await sigintSub.cancel();
      if (!completer.isCompleted) completer.complete(0);
    });
    return completer.future;
  }
}

// ===========================================================================
// Common admin-client plumbing.
// ===========================================================================
abstract class _AdminCommand extends Command<int> {
  final IOSink out;
  final IOSink err;
  final http.Client? injectedClient;

  _AdminCommand(
      {required this.out, required this.err, this.injectedClient}) {
    argParser
      ..addOption('test-id', mandatory: true, help: 'The run identifier.')
      ..addOption('token', defaultsTo: '', help: 'Shared-secret token.')
      ..addOption('host',
          defaultsTo: '127.0.0.1', help: 'Director host to talk to.')
      ..addOption('port',
          defaultsTo: '8080', help: 'Director admin HTTP port.');
  }

  /// Does the actual POST. Constructs and tears down a client when
  /// none was injected.
  Future<int> postAdmin(
    String path,
    Map<String, Object?> body, {
    int expectStatus = 200,
  }) async {
    final a = argResults!;
    final token = _resolveToken(a);
    if (token == null) {
      err.writeln('error: --token (or HOME_PC_TOKEN) is required');
      return 64;
    }
    final host = a['host'] as String;
    final port = int.tryParse(a['port'] as String);
    if (port == null) {
      err.writeln('error: --port must be an integer');
      return 64;
    }
    final url = Uri.parse('http://$host:$port$path');
    final client = injectedClient ?? http.Client();
    try {
      final r = await client.post(
        url,
        headers: {
          'authorization': 'Bearer $token',
          'content-type': 'application/json',
        },
        body: jsonEncode(body),
      );
      if (r.statusCode != expectStatus) {
        err.writeln(
            'error: $path returned ${r.statusCode}: ${r.body}');
        return 1;
      }
      out.writeln(r.body);
      return 0;
    } catch (e) {
      err.writeln('error: failed to reach director: $e');
      return 1;
    } finally {
      if (injectedClient == null) client.close();
    }
  }
}

// ===========================================================================
// `prepare` — read scenario YAML from disk and POST to /admin/prepare.
// ===========================================================================
class _PrepareCommand extends _AdminCommand {
  _PrepareCommand({
    required super.out,
    required super.err,
    http.Client? client,
  }) : super(injectedClient: client) {
    argParser.addOption('scenario',
        mandatory: true, help: 'Path to the .scenario.yaml sidecar file.');
  }

  @override
  String get name => 'prepare';

  @override
  String get description =>
      'POST a scenario\'s metadata YAML to a running director\'s /admin/prepare.';

  @override
  Future<int> run() async {
    final a = argResults!;
    final scenarioPath = a['scenario'] as String;
    final f = File(scenarioPath);
    if (!f.existsSync()) {
      err.writeln('error: scenario file not found: $scenarioPath');
      return 66;
    }
    final yamlStr = f.readAsStringSync();
    return postAdmin('/admin/prepare', {
      'test_id': a['test-id'] as String,
      'scenario_yaml': yamlStr,
    });
  }
}

// ===========================================================================
// `begin` — POST /admin/begin.
// ===========================================================================
class _BeginCommand extends _AdminCommand {
  _BeginCommand({
    required super.out,
    required super.err,
    http.Client? client,
  }) : super(injectedClient: client) {
    argParser.addOption('anchor-ms',
        help: 'Anchor wall time in ms; defaults to now.');
  }

  @override
  String get name => 'begin';

  @override
  String get description => 'POST /admin/begin to start a prepared run.';

  @override
  Future<int> run() async {
    final a = argResults!;
    final body = <String, Object?>{'test_id': a['test-id'] as String};
    final anchor = a['anchor-ms'] as String?;
    if (anchor != null && anchor.isNotEmpty) {
      final v = int.tryParse(anchor);
      if (v == null) {
        err.writeln('error: --anchor-ms must be an integer');
        return 64;
      }
      body['anchor_wall_time_ms'] = v;
    }
    return postAdmin('/admin/begin', body);
  }
}

// ===========================================================================
// `end` — POST /admin/end.
// ===========================================================================
class _EndCommand extends _AdminCommand {
  _EndCommand({
    required super.out,
    required super.err,
    http.Client? client,
  }) : super(injectedClient: client);

  @override
  String get name => 'end';

  @override
  String get description => 'POST /admin/end to terminate a run.';

  @override
  Future<int> run() async {
    final a = argResults!;
    return postAdmin('/admin/end', {'test_id': a['test-id'] as String});
  }
}

// ===========================================================================
// `report` — open SQLite directly and render the Markdown report.
//
// Does NOT contact the live director — operates on the per-test DB
// file at rest, so it works for completed runs (and cross-machine if
// the DB file has been copied off).
// ===========================================================================
class _ReportCommand extends Command<int> {
  final IOSink out;
  final IOSink err;

  _ReportCommand({required this.out, required this.err}) {
    argParser
      ..addOption('test-id', mandatory: true, help: 'The run identifier.')
      ..addOption('out',
          mandatory: true,
          help: 'Path to write the Markdown report to.')
      ..addOption('db-dir',
          defaultsTo: 'events',
          help: 'Directory containing events_{test_id}.db files.');
  }

  @override
  String get name => 'report';

  @override
  String get description =>
      'Render the per-test Markdown report from the SQLite DB.';

  @override
  Future<int> run() async {
    final a = argResults!;
    final testId = a['test-id'] as String;
    final dbDir = a['db-dir'] as String;
    final outPath = a['out'] as String;
    final dbPath = '$dbDir/events_$testId.db';
    if (!File(dbPath).existsSync()) {
      err.writeln('error: db file not found: $dbPath');
      return 66;
    }
    final db = sqlite3.open(dbPath);
    try {
      final markdown = await ReportRenderer().render(db, testId);
      File(outPath).writeAsStringSync(markdown);
      out.writeln('wrote report to $outPath');
      return 0;
    } finally {
      db.dispose();
    }
  }
}
