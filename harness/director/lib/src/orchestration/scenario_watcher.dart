import 'dart:async';
import 'dart:io';

import 'scenario_loader.dart';

sealed class ScenarioEntry {
  String get filePath;
  DateTime get observedMtime;
}

class ScenarioReady extends ScenarioEntry {
  @override
  final String filePath;
  @override
  final DateTime observedMtime;
  final ScenarioMetadata metadata;
  ScenarioReady({
    required this.filePath,
    required this.observedMtime,
    required this.metadata,
  });
}

class ScenarioError extends ScenarioEntry {
  @override
  final String filePath;
  @override
  final DateTime observedMtime;
  final String errorFirstLine;
  ScenarioError({
    required this.filePath,
    required this.observedMtime,
    required this.errorFirstLine,
  });
}

class ScenarioWatcher {
  final Directory scenariosDir;
  final Future<ProcessResult> Function(String filePath) _spawnRun;
  final Map<String, ScenarioEntry> _byPath = {};

  /// Notify callback fired after each `refresh()` completes (whether or
  /// not entries actually changed — the watcher always pings). Public
  /// so the dashboard hub can late-bind after construction; see
  /// [RunRegistry.onChanged] for the same pattern.
  void Function()? onChanged;

  ScenarioWatcher({
    required this.scenariosDir,
    Future<ProcessResult> Function(String filePath)? spawnRun,
    this.onChanged,
  }) : _spawnRun = spawnRun ?? _defaultSpawn;

  static Future<ProcessResult> _defaultSpawn(String filePath) async {
    final process =
        await Process.start('dart', ['run', filePath, '--metadata-only']);
    final stdoutFuture =
        process.stdout.transform(systemEncoding.decoder).join();
    final stderrFuture =
        process.stderr.transform(systemEncoding.decoder).join();
    // Race the exit code against a 10s timeout. If timeout wins, kill
    // the process and surface a stable error string the watcher will
    // wrap into a ScenarioError.
    int exitCode;
    try {
      exitCode = await process.exitCode.timeout(const Duration(seconds: 10));
    } on TimeoutException {
      process.kill(ProcessSignal.sigterm);
      // Give it a beat to clean up, then escalate if still alive.
      await Future<void>.delayed(const Duration(milliseconds: 200));
      process.kill(ProcessSignal.sigkill);
      rethrow;
    }
    final out = await stdoutFuture;
    final err = await stderrFuture;
    return ProcessResult(process.pid, exitCode, out, err);
  }

  Future<void> refresh() async {
    if (!scenariosDir.existsSync()) {
      onChanged?.call();
      return;
    }
    // Recursive scan so scenarios organised into subdirs (e.g.
    // `evaluation/12-record-late-join.dart`) are picked up. Without
    // this, anything not in the top-level scenarios dir is invisible
    // to the dashboard. Pruning still works because we still compare
    // against the full discovered path set.
    final files = scenariosDir
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();
    final currentPaths = files.map((f) => f.path).toSet();
    for (final file in files) {
      final mtime = file.lastModifiedSync();
      final cached = _byPath[file.path];
      if (cached != null && cached.observedMtime == mtime) continue;
      _byPath[file.path] = await _ingest(file.path, mtime);
    }
    // Prune entries for files that have been deleted since the last
    // refresh — without this, _byPath grows indefinitely across the
    // server's lifetime.
    _byPath.removeWhere((path, _) => !currentPaths.contains(path));
    onChanged?.call();
  }

  Future<ScenarioEntry> _ingest(String path, DateTime mtime) async {
    try {
      final result = await _spawnRun(path).timeout(const Duration(seconds: 10));
      if (result.exitCode != 0) {
        return ScenarioError(
          filePath: path,
          observedMtime: mtime,
          errorFirstLine: _firstNonEmptyLine(result.stderr.toString()),
        );
      }
      try {
        final metadata =
            ScenarioLoader.fromJsonString(result.stdout.toString());
        return ScenarioReady(
          filePath: path,
          observedMtime: mtime,
          metadata: metadata,
        );
      } on FormatException catch (e) {
        return ScenarioError(
          filePath: path,
          observedMtime: mtime,
          errorFirstLine: 'invalid metadata json: ${e.message}',
        );
      }
    } on TimeoutException {
      return ScenarioError(
        filePath: path,
        observedMtime: mtime,
        errorFirstLine: '--metadata-only timed out after 10s',
      );
    }
  }

  List<ScenarioEntry> entries() => List.unmodifiable(_byPath.values);

  ScenarioEntry? byName(String name) {
    for (final e in _byPath.values) {
      if (e is ScenarioReady && e.metadata.name == name) return e;
    }
    return null;
  }
}

String _firstNonEmptyLine(String raw) {
  for (final line in raw.split('\n')) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) return trimmed;
  }
  return '<empty>';
}
