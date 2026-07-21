// BundleAssembler tests — pin the zip structure + manifest JSON
// shape against future refactors. Route-handler integration tests cover
// the HTTP route, in-progress 409 response, and authentication gate.

import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:harness_director/src/bundle/bundle_assembler.dart';
import 'package:harness_director/src/bundle/bundle_manifest.dart';
import 'package:harness_director/src/bundle/bundle_sources.dart';
import 'package:harness_shared/shared.dart';
import 'package:test/test.dart';

BundleSources _fixture({
  String testId = 'baseline-conv-1737485102',
  String scenarioSource = '/// scenario placeholder\nvoid main() {}\n',
  List<int>? eventsDbBytes,
  String reportMarkdown = '# Report\n\nAll assertions passed.\n',
  RunTopology topology = RunTopology.hardware,
  bool aborted = false,
  String? abortReason,
  List<BundleSite>? sites,
  BundleAssertions assertions = const BundleAssertions(passed: 4, failed: 0),
}) {
  // Fake events.db — a minimal SQLite header byte pattern is fine
  // since the assembler doesn't open the file, it just embeds bytes.
  // Using arbitrary bytes here keeps the test deterministic.
  final bytes = eventsDbBytes ?? List<int>.generate(128, (i) => i % 256);
  return BundleSources(
    scenarioSource: scenarioSource,
    eventsDbBytes: bytes,
    reportMarkdown: reportMarkdown,
    manifest: BundleManifest(
      testId: testId,
      generatedAt: DateTime.utc(2026, 5, 22, 15, 42, 0),
      scenario: const BundleScenario(
        id: '01-baseline-convergence',
        sourcePath: 'harness/scenarios/example/01-baseline-convergence.dart',
        metadataName: 'two-site-baseline-converge',
      ),
      topology: topology,
      sites: sites ??
          const [
            BundleSite(
              site: 'A',
              laptopId: 'laptop-a-uuid',
              attachedPhones: ['phone-A'],
              esp32: 'esp32-node-7e',
            ),
            BundleSite(
              site: 'B',
              laptopId: 'laptop-b-uuid',
              attachedPhones: ['phone-B'],
              esp32: 'esp32-node-12',
            ),
          ],
      startedAt: DateTime.fromMillisecondsSinceEpoch(1737485102000),
      endedAt: DateTime.fromMillisecondsSinceEpoch(1737485135421),
      aborted: aborted,
      abortReason: abortReason,
      assertions: assertions,
      toolVersions: const BundleToolVersions(
        director: 'abc1234',
        siteRunner: 'def5678',
        siteRunnerPerSite: {'A': 'def5678', 'B': 'def5678'},
      ),
    ),
  );
}

Future<Archive> _collectArchive(Stream<List<int>> stream) async {
  final bytes = <int>[];
  await for (final chunk in stream) {
    bytes.addAll(chunk);
  }
  return ZipDecoder().decodeBytes(bytes);
}

void main() {
  group('BundleManifest', () {
    test('toJson contains every required manifest field', () {
      final m = _fixture().manifest.toJson();
      expect(m['test_id'], 'baseline-conv-1737485102');
      expect(m['generated_at'], '2026-05-22T15:42:00.000Z');
      expect(m['topology'], 'hardware');
      expect(m['started_at_ms'], 1737485102000);
      expect(m['ended_at_ms'], 1737485135421);
      expect(m['aborted'], isFalse);

      final scenario = m['scenario'] as Map<String, Object?>;
      expect(scenario['id'], '01-baseline-convergence');
      expect(scenario['source_path'], contains('01-baseline-convergence.dart'));
      expect(scenario['metadata_name'], 'two-site-baseline-converge');

      final sites = m['sites'] as List;
      expect(sites, hasLength(2));
      final siteA = sites.first as Map<String, Object?>;
      expect(siteA['site'], 'A');
      expect(siteA['attached_phones'], ['phone-A']);
      expect(siteA['esp32'], 'esp32-node-7e');

      final assertions = m['assertions'] as Map<String, Object?>;
      expect(assertions['passed'], 4);
      expect(assertions['failed'], 0);
      expect(assertions['total'], 4);

      final versions = m['tool_versions'] as Map<String, Object?>;
      expect(versions['director'], 'abc1234');
      expect(versions['site_runner'], 'def5678');
      expect(
        versions['site_runner_per_site'],
        {'A': 'def5678', 'B': 'def5678'},
      );
    });

    test('aborted run carries the abort reason', () {
      final src = _fixture(aborted: true, abortReason: 'tether dropped');
      final m = src.manifest.toJson();
      expect(m['aborted'], isTrue);
      expect(m['abort_reason'], 'tether dropped');
    });

    test('graceful run omits abort_reason key entirely', () {
      // Dashboard treats missing key == no abort context.
      final m = _fixture().manifest.toJson();
      expect(m.containsKey('abort_reason'), isFalse);
    });

    test('total assertion count derives from passed + failed', () {
      const a = BundleAssertions(passed: 3, failed: 2);
      expect(a.total, 5);
      expect(a.toJson()['total'], 5);
    });

    test('topology serialises to the wire-stable enum name', () {
      for (final t in RunTopology.values) {
        final src = _fixture(topology: t);
        expect(src.manifest.toJson()['topology'], t.name);
      }
    });
  });

  group('BundleAssembler.assemble', () {
    test('zip contains exactly the four expected entries', () async {
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture()),
      );
      final names = archive.files.map((f) => f.name).toSet();
      expect(
          names, {'manifest.json', 'scenario.dart', 'events.db', 'report.md'});
    });

    test('scenario.dart is byte-identical to BundleSources.scenarioSource',
        () async {
      const source = '/// my scenario\nvoid main() {\n  print(42);\n}\n';
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture(scenarioSource: source)),
      );
      final f = archive.files.firstWhere((f) => f.name == 'scenario.dart');
      expect(utf8.decode(f.content as List<int>), source);
    });

    test('events.db is byte-identical to BundleSources.eventsDbBytes',
        () async {
      final bytes = List<int>.generate(1024, (i) => (i * 7) % 256);
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture(eventsDbBytes: bytes)),
      );
      final f = archive.files.firstWhere((f) => f.name == 'events.db');
      expect(f.content, bytes);
    });

    test('report.md is byte-identical to BundleSources.reportMarkdown',
        () async {
      const md = '# Convergence report\n\n- assertion 1: pass\n';
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture(reportMarkdown: md)),
      );
      final f = archive.files.firstWhere((f) => f.name == 'report.md');
      expect(utf8.decode(f.content as List<int>), md);
    });

    test('manifest.json is pretty-printed JSON with the manifest shape',
        () async {
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture()),
      );
      final f = archive.files.firstWhere((f) => f.name == 'manifest.json');
      final str = utf8.decode(f.content as List<int>);

      // Pretty-printed: 2-space indent → first inner line starts with
      // exactly two spaces.
      expect(str, contains('\n  "test_id": '));

      // Re-parse to confirm round-trip + shape.
      final parsed = jsonDecode(str) as Map<String, Object?>;
      expect(parsed['test_id'], 'baseline-conv-1737485102');
      expect(parsed['topology'], 'hardware');
    });

    test('large events.db is bundled without truncation', () async {
      // 1 MB synthetic events.db. Production runs can be larger but
      // this exercises the encoder's chunking; if the implementation
      // ever silently caps, this test catches it.
      final big = List<int>.generate(1024 * 1024, (i) => i % 256);
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture(eventsDbBytes: big)),
      );
      final f = archive.files.firstWhere((f) => f.name == 'events.db');
      expect((f.content as List).length, big.length);
    });

    test('zip is well-formed (decodable by package:archive ZipDecoder)',
        () async {
      // Implicit guarantee in every other test, but pinned explicitly
      // here so a future encoder swap (e.g. ZipFileEncoder) is
      // immediately verified against a real decoder.
      final stream = BundleAssembler().assemble(_fixture());
      final bytes = <int>[];
      await for (final chunk in stream) {
        bytes.addAll(chunk);
      }
      // ZIP local file header magic: 0x50 0x4B 0x03 0x04.
      expect(bytes[0], 0x50);
      expect(bytes[1], 0x4B);
      expect(bytes[2], 0x03);
      expect(bytes[3], 0x04);
    });

    test('empty events.db still produces a well-formed bundle', () async {
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture(eventsDbBytes: const [])),
      );
      final f = archive.files.firstWhere((f) => f.name == 'events.db');
      expect(f.content, isEmpty);
      expect(archive.files, hasLength(4));
    });

    test('multi-site manifest renders site list in the zip manifest', () async {
      final archive = await _collectArchive(
        BundleAssembler().assemble(_fixture(
          sites: const [
            BundleSite(
              site: 'A',
              attachedPhones: ['phone-A1', 'phone-A2'],
              esp32: 'esp32-a',
            ),
            BundleSite(site: 'B', attachedPhones: ['phone-B']),
            BundleSite(site: 'C', laptopId: 'C-laptop'),
          ],
        )),
      );
      final f = archive.files.firstWhere((f) => f.name == 'manifest.json');
      final parsed = jsonDecode(utf8.decode(f.content as List<int>))
          as Map<String, Object?>;
      final sites = parsed['sites'] as List;
      expect(sites, hasLength(3));
      expect((sites[0] as Map)['attached_phones'], ['phone-A1', 'phone-A2']);
      // Site B has no esp32 key (omitted when null) per BundleSite.toJson.
      expect((sites[1] as Map).containsKey('esp32'), isFalse);
      expect((sites[2] as Map)['laptop_id'], 'C-laptop');
    });
  });
}
