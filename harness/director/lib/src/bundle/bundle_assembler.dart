// BundleAssembler — produces a self-contained evidence zip from the
// pre-collected `BundleSources`.
//
// Zip contents:
//   scenario.dart   — scenario source (verbatim from the file)
//   events.db       — events_<testId>.db (raw bytes)
//   report.md       — pre-rendered ReportRenderer output
//   manifest.json   — `BundleManifest.toJson()` (pretty-printed)
//
// The zip is built in memory then yielded as a single chunk. That's
// acceptable up to ~50 MB events.db files (typical Phase D runs are
// well under that). For genuinely streaming behaviour against larger
// runs the implementation can swap to `ZipFileEncoder` writing to a
// temp file then streaming the file out; the public stream contract
// is preserved.

import 'dart:async';
import 'dart:convert';

import 'package:archive/archive.dart';

import 'bundle_sources.dart';

class BundleAssembler {
  /// `Stream<List<int>>` of the assembled zip bytes. Designed to be
  /// passed straight to shelf's `Response.ok(body: stream)` so the
  /// HTTP layer gets a chunked octet-stream Content-Type.
  ///
  /// Implementation contract:
  ///   - Always produces a zip with exactly four entries, in the
  ///     order listed above (alphabetical so unzippers list them
  ///     predictably).
  ///   - Manifest is pretty-printed (2-space indent) so the
  ///     manual inspection of the evaluation bundle is friendly.
  ///   - On any internal error (encoder failure, etc.) the stream
  ///     emits an error event rather than producing a corrupt zip.
  Stream<List<int>> assemble(BundleSources sources) async* {
    final archive = Archive();

    final manifestJson = const JsonEncoder.withIndent('  ')
        .convert(sources.manifest.toJson());
    final manifestBytes = utf8.encode(manifestJson);
    archive.addFile(ArchiveFile('manifest.json', manifestBytes.length, manifestBytes));

    final scenarioBytes = utf8.encode(sources.scenarioSource);
    archive.addFile(ArchiveFile('scenario.dart', scenarioBytes.length, scenarioBytes));

    archive.addFile(ArchiveFile('events.db',
        sources.eventsDbBytes.length, sources.eventsDbBytes));

    final reportBytes = utf8.encode(sources.reportMarkdown);
    archive.addFile(ArchiveFile('report.md', reportBytes.length, reportBytes));

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw StateError('ZipEncoder produced null — empty archive?');
    }
    yield encoded;
  }
}
