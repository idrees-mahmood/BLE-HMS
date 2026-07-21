import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_shared/shared.dart';

/// Sink callback used by [LogBuffer.flush]. Receives a batch of events
/// (in enqueue order) and must return `true` if they were durably handled
/// (and may be dropped from the buffer), or `false` if delivery failed
/// (and the events should remain on disk).
typedef LogBufferSink = Future<bool> Function(List<Event> batch);

/// Disk-backed bounded JSONL queue used by the site runner to persist
/// events until they are accepted by the home-PC director. Survives
/// instance restarts: each enqueued event is appended (and fsync'd) to
/// `<dir>/<site>-<testId>.jsonl.buf` as a single newline-terminated JSON
/// line.
///
/// On [flush] the buffer reads pending events and feeds them to a
/// [LogBufferSink]. If the sink returns false (e.g. a transient WebSocket
/// failure) the events stay on disk and the next flush retries them.
///
/// Backed by a 64 MiB cap. When an enqueue would exceed the cap, the
/// oldest complete lines are dropped until the buffer fits.
///
/// All operations are serialised through an internal async lock so
/// concurrent enqueue/flush calls behave deterministically.
class LogBuffer {
  /// Default cap: 64 MiB.
  static const int defaultMaxBytes = 64 * 1024 * 1024;

  /// Directory the buffer file lives in.
  final Directory dir;

  /// Logical site identifier (used to scope the on-disk file name).
  final String site;

  /// Test id this buffer is associated with. The file is `<site>-<testId>.jsonl.buf`.
  final String testId;

  /// Soft cap in bytes; oldest complete lines are dropped on overflow.
  final int maxBytes;

  /// Serialises enqueue/flush operations.
  Future<void> _lock = Future<void>.value();

  LogBuffer({
    required this.dir,
    required this.site,
    required this.testId,
    this.maxBytes = defaultMaxBytes,
  });

  /// Path of the on-disk buffer file.
  File get file => File('${dir.path}/$site-$testId.jsonl.buf');

  Future<T> _serialize<T>(Future<T> Function() body) {
    final completer = Completer<T>();
    final prev = _lock;
    _lock = prev.then((_) async {
      try {
        final result = await body();
        completer.complete(result);
      } catch (e, st) {
        completer.completeError(e, st);
      }
    });
    return completer.future;
  }

  /// Append [event] to the buffer. Truncates oldest complete entries if
  /// the resulting file would exceed [maxBytes].
  Future<void> enqueue(Event event) {
    return _serialize(() async {
      final line = encodeJsonLine(event);
      final bytes = utf8.encode(line);
      await dir.create(recursive: true);
      final f = file;
      final currentLen = await f.exists() ? await f.length() : 0;
      if (bytes.length > maxBytes) {
        // The single line is bigger than the cap. Rather than throw,
        // drop everything older and persist this single line; if even a
        // single line is too big the cap is misconfigured but we keep
        // the most recent event for diagnostic value.
        await f.writeAsBytes(bytes, flush: true);
        return;
      }
      if (currentLen + bytes.length > maxBytes) {
        await _truncateToFit(bytes.length);
      }
      // Append + fsync so an instance restart does not lose accepted writes.
      final sink = f.openWrite(mode: FileMode.append);
      sink.add(bytes);
      await sink.flush();
      await sink.close();
    });
  }

  /// Read all pending events, hand them to [sink], and on success drop
  /// the buffer file. If [sink] returns false (or throws), the events
  /// remain on disk for the next flush.
  ///
  /// A no-op when the buffer is empty (returns 0).
  ///
  /// Returns the number of events delivered to the sink.
  Future<int> flush(LogBufferSink sink) {
    return _serialize(() async {
      final f = file;
      if (!await f.exists()) return 0;
      final raw = await f.readAsBytes();
      if (raw.isEmpty) return 0;
      final events = _parseLines(raw);
      if (events.isEmpty) {
        // File contained only a partial trailing line (e.g. crashed
        // mid-write). Treat as empty and drop the corrupt fragment.
        await f.delete();
        return 0;
      }
      bool ok;
      try {
        ok = await sink(events);
      } catch (_) {
        ok = false;
      }
      if (ok) {
        // Delete only after the sink has acknowledged durable handoff.
        await f.delete();
        return events.length;
      }
      return 0;
    });
  }

  /// Returns the on-disk byte count of the buffer (0 if missing).
  Future<int> currentSize() {
    return _serialize(() async {
      final f = file;
      if (!await f.exists()) return 0;
      return f.length();
    });
  }

  /// Read every complete line (lines terminated by `\n`) and decode it.
  /// A trailing partial line is silently dropped — this is what makes
  /// the buffer crash-safe.
  List<Event> _parseLines(List<int> raw) {
    final out = <Event>[];
    var start = 0;
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] == 0x0A /* \n */) {
        final lineBytes = raw.sublist(start, i);
        start = i + 1;
        if (lineBytes.isEmpty) continue;
        final line = utf8.decode(lineBytes);
        try {
          out.add(decodeJsonLine(line));
        } on FormatException {
          // Skip corrupt lines but keep going — be liberal in what we accept.
          continue;
        }
      }
    }
    return out;
  }

  /// Drop oldest complete lines until [incomingBytes] would fit under
  /// [maxBytes]. Rewrites the file in place.
  Future<void> _truncateToFit(int incomingBytes) async {
    final f = file;
    if (!await f.exists()) return;
    final raw = await f.readAsBytes();
    // Indices of every '\n' — each marks the end of a complete line.
    final lineEnds = <int>[];
    for (var i = 0; i < raw.length; i++) {
      if (raw[i] == 0x0A) lineEnds.add(i);
    }
    // Find the smallest cut-point such that (raw.length - cut) + incoming <= maxBytes.
    final budget = maxBytes - incomingBytes;
    var keepFrom = 0;
    for (final end in lineEnds) {
      if (raw.length - (end + 1) <= budget) {
        keepFrom = end + 1;
        break;
      }
    }
    if (keepFrom == 0 && raw.length > budget) {
      // Could not fit even after dropping every complete line — wipe the file.
      await f.writeAsBytes(const [], flush: true);
      return;
    }
    final kept = raw.sublist(keepFrom);
    await f.writeAsBytes(kept, flush: true);
  }
}
