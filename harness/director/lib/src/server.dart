import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:harness_scenarios/scenarios.dart' show scenarioBuilderByName;
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'auth.dart';
import 'bundle/bundle_assembler.dart';
import 'bundle/bundle_manifest.dart';
import 'bundle/bundle_sources.dart';
import 'connection_handler.dart';
import 'dashboard/dashboard_hub.dart';
import 'dashboard/runs_index.dart';
import 'dashboard/scenario_fit.dart';
import 'dashboard/site_snapshot.dart';
import 'orchestration/launch_result.dart';
import 'orchestration/report_renderer.dart';
import 'orchestration/run_coordinator.dart';
import 'orchestration/run_registry.dart';
import 'orchestration/run_request.dart';
import 'orchestration/scenario_loader.dart';
import 'orchestration/scenario_watcher.dart';
import 'sqlite_store.dart';

/// Wraps a [HttpServer] running the director's WebSocket endpoint.
///
/// The server owns a single [RunRegistry] and [RunCoordinator] across
/// all connections — laptops register once, the coordinator addresses
/// them by site, and per-site channels resolve to the live
/// [ConnectionHandler]'s [ConnectionHandler.send]. Handlers add
/// themselves to the per-site map on Register and remove themselves
/// on disconnect.
///
/// In addition to the WebSocket endpoint at `/`, the server exposes a
/// small management HTTP API on the same port (management API) so the
/// director CLI's `prepare` / `begin` / `end` subcommands can drive
/// the live coordinator without holding a WebSocket open:
///
///   POST /admin/prepare  — body: {test_id, scenario_yaml}
///   POST /admin/begin    — body: {test_id, anchor_wall_time_ms?}
///   POST /admin/end      — body: {test_id}
///
/// All three require `Authorization: Bearer <token>` matching the
/// server's [TokenChecker].
class DirectorServer {
  final dynamic _httpServer;

  /// The shared registry and coordinator, exposed for tests and the
  /// management CLI subcommands (management API) that need to issue
  /// PREPARE/BEGIN/END.
  final RunRegistry registry;
  final RunCoordinator coordinator;

  DirectorServer._(this._httpServer, this.registry, this.coordinator);

  int get port => (_httpServer as dynamic).port as int;

  /// Start a director on [port] (use 0 for an OS-assigned port).
  ///
  /// Each connecting WebSocket gets a fresh [ConnectionHandler]
  /// configured against [token] and [dbDir], and sharing the
  /// server-level [registry]/[coordinator].
  static Future<DirectorServer> start({
    required int port,
    required String dbDir,
    required String token,
    String? scenariosDir,
    Future<ProcessResult> Function(String filePath)? scenarioSpawnOverride,
  }) async {
    final checker = TokenChecker(expected: token);
    final registry = RunRegistry();

    // Build the optional scenario watcher first so we can hand a
    // byName closure to RunCoordinator.launch.
    ScenarioWatcher? scenarioWatcher;
    if (scenariosDir != null) {
      scenarioWatcher = ScenarioWatcher(
        scenariosDir: Directory(scenariosDir),
        spawnRun: scenarioSpawnOverride,
      );
      await scenarioWatcher.refresh();
    }

    // Per-site channel map — populated/cleared by the on-(un)register
    // callbacks below. The coordinator reads through this map every
    // time it pages a laptop, so updates made here are visible to it
    // immediately.
    final channels = <String, LaptopChannel>{};
    final coordinator = RunCoordinator(
      registry: registry,
      channels: channels,
      scenarioLookup:
          scenarioWatcher != null ? scenarioWatcher.byName : (_) => null,
      // Wire the in-process scenario builder registry so the
      // ActionScheduler can actually dispatch action timelines for
      // registered scenarios (V1: 12-record-late-join only). Without
      // this the scheduler is dormant and no WsActionRequests fire.
      scenarioBuilderLookup: scenarioBuilderByName,
      dbDir: dbDir,
    );

    // Build the dashboard hub + runs-index after registry/watcher/
    // coordinator exist, then late-bind its notify methods to each
    // component's `onChanged` / `onRunStateChange` field. The hub
    // can't be constructed first because it needs `registry` to build
    // initial snapshots; the components can't take the hub at
    // construction because it doesn't exist yet — public mutable
    // callback fields resolve the chicken-and-egg cleanly.
    final runsIndex = RunsIndex(dbDir: dbDir);
    final dashboardHub = DashboardHub(
      registry: registry,
      runsIndex: runsIndex,
      scenariosJsonProvider: () =>
          scenarioWatcher
              ?.entries()
              .whereType<ScenarioReady>()
              .map((e) => _metadataToJson(e.metadata))
              .toList() ??
          const [],
    );
    registry.onChanged = () {
      dashboardHub.notifySitesChanged();
      // markRunActive/markRunEnded mutate metadata that the history
      // view derives from; ping that side too so the dashboard's
      // "active run" row updates without waiting for a refresh.
      dashboardHub.notifyHistoryChanged();
    };
    scenarioWatcher?.onChanged = dashboardHub.notifyScenariosChanged;
    coordinator.onRunStateChange = dashboardHub.notifyRunState;

    final laptopWsHandler =
        webSocketHandler(pingInterval: const Duration(seconds: 25),
            (WebSocketChannel ws, String? subproto) {
      final handler = ConnectionHandler(
        token: checker,
        dbDir: dbDir,
        registry: registry,
        onRegistered: (site, h) {
          // Route this site's outbound coordinator commands back
          // through the live handler. We intentionally fire-and-forget
          // the returned Future — the underlying WebSocket sink
          // buffers as needed and a serialisation error is fatal to
          // the connection anyway.
          channels[site] = (msg) {
            unawaited(h.send(msg));
          };
        },
        onUnregistered: (site, h) {
          // Only drop the channel if it still points at *this*
          // handler. A reconnect from the same site may have already
          // installed a fresh entry.
          final current = channels[site];
          if (current != null) {
            channels.remove(site);
          }
        },
        onPrepareResult: coordinator.handlePrepareResult,
        onActionResponse: coordinator.onActionResponse,
        onQueryResponse: coordinator.onQueryResponse,
        onRoleJoined: coordinator.onRoleJoined,
        onDigestPersisted: coordinator.onDigestPersisted,
        onRoleLeft: (msg) {
          // A role leaving mid-run is a failure mode — flip aborted=true
          // so the assertion runner records FAIL (or at least flags the
          // run as aborted) rather than producing a false PASS verdict.
          coordinator.end(
            msg.testId,
            aborted: true,
            abortReason: 'role ${msg.roleId} left: ${msg.reason}',
          );
        },
      );
      // Map the channel's bytes/text frames to a String stream.
      final incoming = ws.stream.map(
          (frame) => frame is String ? frame : utf8.decode(frame as List<int>));
      handler
          .run(
            incoming: incoming,
            send: ws.sink.add,
          )
          .whenComplete(() => ws.sink.close());
    });

    // Dashboard WS: query-string token auth gate (browsers can't set
    // custom headers on WebSocket upgrades without a proxy library;
    // The query token is the browser-compatible authentication mechanism.
    // The gate runs before the upgrade so a bad token returns 403 on
    // the HTTP response rather than letting the socket open and then
    // closing it from the application layer.
    final dashboardWsHandler =
        webSocketHandler(pingInterval: const Duration(seconds: 25),
            (WebSocketChannel ws, String? subproto) {
      void sink(String frame) => ws.sink.add(frame);
      dashboardHub.subscribe(sink);
      ws.stream.listen(
        (_) {
          // Dashboard is read-only in v1 — ignore any inbound frames.
        },
        onDone: () => dashboardHub.unsubscribe(sink),
        onError: (_) => dashboardHub.unsubscribe(sink),
      );
    });

    final adminRoutes = _adminRoutes(
      checker: checker,
      coordinator: coordinator,
      dbDir: dbDir,
      scenarioWatcher: scenarioWatcher,
      registry: registry,
    );

    final pipeline = const Pipeline()
        .addMiddleware(_healthRoute)
        .addMiddleware(_dashboardStaticRoutes())
        .addMiddleware(adminRoutes)
        .addMiddleware(_apiRoutes(
          checker: checker,
          watcher: scenarioWatcher,
          coordinator: coordinator,
          registry: registry,
        ))
        .addMiddleware(_dashboardWsAuthGate(checker))
        .addMiddleware(_wsRouter(
          laptopWsHandler: laptopWsHandler,
          dashboardWsHandler: dashboardWsHandler,
        ))
        .addHandler((Request r) => Response.notFound('not found'));

    final server = await shelf_io.serve(pipeline, '0.0.0.0', port);
    return DirectorServer._(server, registry, coordinator);
  }

  Future<void> close() async {
    await (_httpServer as dynamic).close(force: true);
  }
}

/// Token-gate the dashboard WebSocket upgrade. Browsers can't set
/// `Authorization` headers on WebSocket upgrades without a proxy
/// library, so the dashboard authenticates via `?token=…` on the
/// upgrade URL. Wrong / missing → 403.
///
/// This must be wired BEFORE the WS upgrade so the bad token is
/// rejected at the HTTP layer rather than after the socket opens.
/// The laptop WS at `/` uses a different scheme (first-frame
/// `WsRegister` with embedded token); this gate is dashboard-only.
Middleware _dashboardWsAuthGate(TokenChecker checker) {
  return (Handler inner) {
    return (Request request) async {
      if (request.url.path == 'dashboard/ws') {
        final token = request.url.queryParameters['token'];
        if (!checker.accept(token)) {
          return Response.forbidden('invalid or missing token');
        }
      }
      return inner(request);
    };
  };
}

/// Dispatches WebSocket upgrades to the appropriate handler based on
/// path. The laptop WS lives at `/` (legacy — site-runner connects
/// there); the dashboard WS lives at `/dashboard/ws`. Anything else
/// falls through to the 404 fallback handler.
Middleware _wsRouter({
  required Handler laptopWsHandler,
  required Handler dashboardWsHandler,
}) {
  return (Handler inner) {
    return (Request request) async {
      final path = request.url.path;
      if (path == 'dashboard/ws') return dashboardWsHandler(request);
      if (path.isEmpty || path == 'ws') return laptopWsHandler(request);
      return inner(request);
    };
  };
}

/// Locate the web dir relative to the package — works for dev (where
/// the cwd is harness/director/) and for the binary if it's run from
/// elsewhere (we look up via Platform.script).
String _resolveWebPath(String filename) {
  // Try multiple candidates.
  final candidates = [
    'web/$filename', // cwd = harness/director/
    'harness/director/web/$filename', // cwd = repo root
    '${File.fromUri(Platform.script).parent.path}/../web/$filename', // binary case
  ];
  for (final p in candidates) {
    if (File(p).existsSync()) return p;
  }
  return candidates.first; // best-effort, will 404 below
}

Handler _dashboardStaticHandler(String path, String contentType) {
  return (Request req) async {
    final filePath = _resolveWebPath(path);
    final f = File(filePath);
    if (!f.existsSync()) {
      return Response.notFound('not found: $path');
    }
    final bytes = await f.readAsBytes();
    return Response.ok(bytes, headers: {
      'content-type': contentType,
      'cache-control': 'no-cache, no-store, must-revalidate',
    });
  };
}

// In the pipeline:
// Match /dashboard (no extension) → serve dashboard.html
// Match /dashboard.html, /dashboard.css, /dashboard.js → serve those files
Middleware _dashboardStaticRoutes() => (Handler inner) {
      return (Request req) async {
        final path = req.url.path;
        if (path == 'dashboard') {
          return _dashboardStaticHandler(
              'dashboard.html', 'text/html; charset=utf-8')(req);
        }
        if (path == 'dashboard.html') {
          return _dashboardStaticHandler(
              'dashboard.html', 'text/html; charset=utf-8')(req);
        }
        if (path == 'dashboard.css') {
          return _dashboardStaticHandler(
              'dashboard.css', 'text/css; charset=utf-8')(req);
        }
        if (path == 'dashboard.js') {
          return _dashboardStaticHandler(
              'dashboard.js', 'application/javascript; charset=utf-8')(req);
        }
        return inner(req);
      };
    };

/// Adds a tiny health route at GET `/health` for sanity testing.
Middleware get _healthRoute => (Handler inner) {
      return (Request request) async {
        if (request.method == 'GET' && request.url.path == 'health') {
          return Response.ok('ok');
        }
        return inner(request);
      };
    };

/// Adds the management API routes used by the `prepare` / `begin` /
/// `end` CLI subcommands, plus the bundle-download endpoint. All
/// routes require an `Authorization: Bearer <token>` header
/// matching [checker].
///
/// Routes:
///   POST /admin/prepare  body: {"test_id": "...", "scenario_yaml": "..."}
///   POST /admin/begin    body: {"test_id": "...", "anchor_wall_time_ms": 123}
///   POST /admin/end      body: {"test_id": "..."}
///   GET  /admin/runs/<test_id>/bundle.zip  — evidence bundle download
Middleware _adminRoutes({
  required TokenChecker checker,
  required RunCoordinator coordinator,
  required String dbDir,
  required ScenarioWatcher? scenarioWatcher,
  required RunRegistry registry,
}) {
  return (Handler inner) {
    return (Request request) async {
      final path = request.url.path;
      if (!path.startsWith('admin/')) return inner(request);

      // Bearer token auth (shared by all admin routes).
      final auth = request.headers['authorization'];
      String? token;
      if (auth != null && auth.startsWith('Bearer ')) {
        token = auth.substring('Bearer '.length).trim();
      }
      if (!checker.accept(token)) {
        return Response.forbidden('invalid token');
      }

      // GET /admin/runs/<testId>/bundle.zip — bundle download
      if (request.method == 'GET' && _isBundleRoute(path)) {
        final testId =
            _extractBundleTestId(path)!; // safe: _isBundleRoute matched
        return _handleBundleDownload(
          testId,
          dbDir: dbDir,
          scenarioWatcher: scenarioWatcher,
          registry: registry,
        );
      }

      if (request.method != 'POST') {
        return Response(405, body: 'method not allowed');
      }

      // POST /admin/runs/<testId>/abort — operator-triggered abort.
      // Body is optional; the testId is in the URL path so the
      // dashboard fires a no-body POST. Treat empty body as `{}`
      // rather than 400.
      if (_isAbortRoute(path)) {
        final testId = _extractAbortTestId(path)!;
        stderr.writeln(
            '[director] abort requested via /admin/runs/$testId/abort');
        coordinator.end(
          testId,
          aborted: true,
          abortReason: 'operator aborted via dashboard',
        );
        return Response.ok(
          jsonEncode({'ok': true, 'test_id': testId, 'aborted': true}),
          headers: {'content-type': 'application/json'},
        );
      }

      Map<String, Object?> body;
      try {
        final raw = await request.readAsString();
        if (raw.isEmpty) {
          body = const <String, Object?>{};
        } else {
          body = (jsonDecode(raw) as Map).cast<String, Object?>();
        }
      } catch (e) {
        return Response.badRequest(body: 'invalid json: $e');
      }

      switch (path) {
        case 'admin/prepare':
          return _handlePrepare(body, coordinator);
        case 'admin/begin':
          return _handleBegin(body, coordinator);
        case 'admin/end':
          return _handleEnd(body, coordinator);
        default:
          return Response.notFound('unknown admin route: $path');
      }
    };
  };
}

bool _isAbortRoute(String path) =>
    RegExp(r'^admin/runs/[^/]+/abort$').hasMatch(path);

String? _extractAbortTestId(String path) {
  final m = RegExp(r'^admin/runs/([^/]+)/abort$').firstMatch(path);
  return m?.group(1);
}

bool _isInspectRoute(String path) =>
    RegExp(r'^api/runs/[^/]+/inspect/[^/?]+$').hasMatch(path);

/// Matches `admin/runs/<test_id>/bundle.zip` where test_id is any
/// non-empty path segment (dashes, underscores, colons, dots allowed).
bool _isBundleRoute(String path) =>
    RegExp(r'^admin/runs/[^/]+/bundle\.zip$').hasMatch(path);

String? _extractBundleTestId(String path) {
  final m = RegExp(r'^admin/runs/([^/]+)/bundle\.zip$').firstMatch(path);
  return m?.group(1);
}

Future<Response> _handleBundleDownload(
  String testId, {
  required String dbDir,
  required ScenarioWatcher? scenarioWatcher,
  required RunRegistry registry,
}) async {
  final dbPath = '$dbDir/events_$testId.db';
  final dbFile = File(dbPath);
  if (!dbFile.existsSync()) {
    return Response.notFound(
      jsonEncode({'error': 'no_such_run', 'test_id': testId}),
      headers: {'content-type': 'application/json'},
    );
  }

  SqliteStore? store;
  try {
    store = SqliteStore.openForTest(testId, dbDir: dbDir);
    final meta = store.readRunMetadata();
    if (meta == null) {
      return Response.notFound(
        jsonEncode({
          'error': 'no_such_run',
          'test_id': testId,
          'reason': 'no run_metadata row',
        }),
        headers: {'content-type': 'application/json'},
      );
    }
    if (meta.endedAtMs == null) {
      return Response(
        409,
        body: jsonEncode({'error': 'run_in_progress', 'test_id': testId}),
        headers: {'content-type': 'application/json'},
      );
    }

    // Look up the scenario source path. If the scenarioWatcher doesn't
    // have it (e.g. file moved/deleted since the run), the manifest's
    // source_path field will be '<unknown>' but the bundle still ships.
    final scenarioEntry = scenarioWatcher?.byName(meta.scenarioId);
    String scenarioSource =
        '// scenario source not available — file moved or deleted since the run';
    String? scenarioSourcePath;
    if (scenarioEntry is ScenarioReady) {
      scenarioSourcePath = scenarioEntry.filePath;
      final scenarioFile = File(scenarioEntry.filePath);
      if (scenarioFile.existsSync()) {
        scenarioSource = await scenarioFile.readAsString();
      }
    }

    // Render the report.
    final reportMd = await ReportRenderer().render(store.rawDb, testId);

    // Read events DB bytes.
    final eventsBytes = await dbFile.readAsBytes();

    // Build the manifest.
    final manifest = BundleManifest(
      testId: testId,
      generatedAt: DateTime.now().toUtc(),
      scenario: BundleScenario(
        id: meta.scenarioId,
        sourcePath: scenarioSourcePath ?? '<unknown>',
        metadataName: scenarioEntry is ScenarioReady
            ? scenarioEntry.metadata.name
            : meta.scenarioId,
      ),
      topology: meta.topology,
      sites: _sitesForManifest(registry, scenarioEntry),
      startedAt:
          DateTime.fromMillisecondsSinceEpoch(meta.startedAtMs, isUtc: true),
      endedAt:
          DateTime.fromMillisecondsSinceEpoch(meta.endedAtMs!, isUtc: true),
      aborted: meta.aborted,
      abortReason: meta.abortReason,
      assertions: _countAssertions(store.rawDb, testId),
      toolVersions: _toolVersions(registry),
    );

    final sources = BundleSources(
      scenarioSource: scenarioSource,
      eventsDbBytes: eventsBytes,
      reportMarkdown: reportMd,
      manifest: manifest,
    );

    final stream = BundleAssembler().assemble(sources);
    return Response.ok(
      stream,
      headers: {
        'content-type': 'application/zip',
        'content-disposition': 'attachment; filename="$testId.zip"',
      },
    );
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({'error': 'internal_error', 'message': e.toString()}),
      headers: {'content-type': 'application/json'},
    );
  } finally {
    store?.close();
  }
}

/// Best-effort: enumerate sites the scenario expects; for each, look
/// up the currently-registered laptop (if any) to populate
/// attached_phones. Fields that can't be resolved post-hoc are left
/// null. The manifest still ships.
List<BundleSite> _sitesForManifest(
    RunRegistry registry, ScenarioEntry? scenarioEntry) {
  if (scenarioEntry is! ScenarioReady) return const [];
  final perSite = <String, List<int>>{};
  for (final r in scenarioEntry.metadata.roles) {
    perSite.putIfAbsent(r.site, () => []).add(r.id);
  }
  final sites = <BundleSite>[];
  for (final siteLabel in perSite.keys) {
    final laptop = registry.laptopFor(siteLabel);
    sites.add(BundleSite(
      site: siteLabel,
      laptopId: laptop != null ? siteLabel : null,
      attachedPhones: laptop?.attachedPhones.toList() ?? const [],
      esp32: null, // not exposed on RegisteredLaptop yet
    ));
  }
  return sites;
}

/// Best-effort: count assertion event rows by event_type='assertion'.
/// Payload JSON is parsed for a 'pass' boolean (matches the
/// assertion_runner convention). If the payload is malformed, the
/// assertion is counted as failed.
BundleAssertions _countAssertions(Database db, String testId) {
  final rows = db.select(
    "SELECT payload FROM events WHERE test_id = ? AND event_type = 'assertion'",
    [testId],
  );
  var passed = 0;
  var failed = 0;
  for (final row in rows) {
    final raw = row['payload'] as String;
    try {
      final p = jsonDecode(raw) as Map<String, Object?>;
      if (p['pass'] == true) {
        passed++;
      } else {
        failed++;
      }
    } catch (_) {
      failed++;
    }
  }
  return BundleAssertions(passed: passed, failed: failed);
}

/// Tool versions: director SHA from environment (best-effort).
/// toolVersion is not yet wired on RegisteredLaptop so defaults to 'unknown'.
BundleToolVersions _toolVersions(RunRegistry registry) {
  const directorSha = String.fromEnvironment(
    'DIRECTOR_VERSION',
    defaultValue: 'unknown',
  );
  return BundleToolVersions(
    director: directorSha,
    siteRunner: 'unknown',
    siteRunnerPerSite: const {},
  );
}

Response _handlePrepare(Map<String, Object?> body, RunCoordinator coordinator) {
  final testId = body['test_id'];
  final scenarioYaml = body['scenario_yaml'];
  if (testId is! String || scenarioYaml is! String) {
    return Response.badRequest(
        body: 'prepare requires test_id (string) and scenario_yaml (string)');
  }
  ScenarioMetadata metadata;
  try {
    metadata = ScenarioLoader.fromYamlString(scenarioYaml);
  } on FormatException catch (e) {
    return Response.badRequest(body: 'invalid scenario yaml: ${e.message}');
  }
  final result = coordinator.prepare(testId, metadata);
  return Response.ok(
    jsonEncode({
      'ok': result.ok,
      'missing_sites': result.missingSites,
      'not_ready_sites': result.notReadySites,
    }),
    headers: {'content-type': 'application/json'},
  );
}

Response _handleBegin(Map<String, Object?> body, RunCoordinator coordinator) {
  final testId = body['test_id'];
  if (testId is! String) {
    return Response.badRequest(body: 'begin requires test_id (string)');
  }
  final anchorRaw = body['anchor_wall_time_ms'];
  final anchor = anchorRaw is int
      ? anchorRaw
      : DateTime.now().toUtc().millisecondsSinceEpoch;
  try {
    coordinator.begin(testId, anchor);
  } on StateError catch (e) {
    return Response(409, body: e.message);
  }
  return Response.ok(
    jsonEncode({'ok': true, 'anchor_wall_time_ms': anchor}),
    headers: {'content-type': 'application/json'},
  );
}

Response _handleEnd(Map<String, Object?> body, RunCoordinator coordinator) {
  final testId = body['test_id'];
  if (testId is! String) {
    return Response.badRequest(body: 'end requires test_id (string)');
  }
  coordinator.end(testId);
  return Response.ok(
    jsonEncode({'ok': true}),
    headers: {'content-type': 'application/json'},
  );
}

/// Adds the API routes used by external clients to discover scenarios
/// and launch runs. All routes require an `Authorization: Bearer <token>`
/// header matching [checker].
///
/// Routes:
///   GET /api/scenarios — returns the full catalogue as JSON
///   POST /api/runs — launches a run via RunCoordinator.launch
Middleware _apiRoutes({
  required TokenChecker checker,
  required ScenarioWatcher? watcher,
  required RunCoordinator coordinator,
  required RunRegistry registry,
}) {
  return (Handler inner) {
    return (Request request) async {
      final path = request.url.path;
      if (!path.startsWith('api/')) return inner(request);

      // Bearer token auth.
      final auth = request.headers['authorization'];
      String? token;
      if (auth != null && auth.startsWith('Bearer ')) {
        token = auth.substring('Bearer '.length).trim();
      }
      if (!checker.accept(token)) {
        return Response.forbidden('invalid token');
      }

      if (request.method == 'GET' && path == 'api/scenarios') {
        if (watcher == null) {
          return Response.ok(jsonEncode(const <Object>[]),
              headers: {'content-type': 'application/json'});
        }
        // Build a one-shot snapshot map of every connected site so
        // every scenario in the catalogue can be annotated with its
        // current fit. Connection-state mirrors DashboardHub: any
        // registered laptop counts as connected.
        final snapshots = <String, SiteSnapshot>{};
        for (final site in registry.registeredSites) {
          final laptop = registry.laptopFor(site)!;
          snapshots[site] = SiteSnapshot(
            site: site,
            connected: true,
            simSlots: laptop.simSlots,
            attachedPhones: laptop.attachedPhones,
            availableEsps: laptop.availableEsps,
          );
        }
        final body = watcher.entries().map((e) {
          final base = _entryToJson(e);
          // Only annotate ready scenarios — errored ones don't have a
          // role list to compute fit against.
          if (e is ScenarioReady) {
            final roles = e.metadata.roles
                .map((r) => {'site': r.site, 'kind': r.kind.name})
                .toList();
            final fit = computeFit(roles: roles, snapshots: snapshots);
            base['fit'] = fit.toJson();
          }
          return base;
        }).toList();
        return Response.ok(jsonEncode(body),
            headers: {'content-type': 'application/json'});
      }

      if (request.method == 'POST' && path == 'api/runs') {
        return _handleApiRuns(request, coordinator);
      }

      // GET /api/runs/<testId>/inspect/<deviceId>?kind=<Kind>[&...]
      // Dashboard DB Inspector entry point. Fires a WsQueryRequest
      // through the per-test QueryDispatcher and returns the result
      // as JSON. 503 when no active run has a dispatcher (legacy
      // scenarios or run already ended), 504 on timeout.
      if (request.method == 'GET' && _isInspectRoute(path)) {
        final m =
            RegExp(r'^api/runs/([^/]+)/inspect/([^/?]+)$').firstMatch(path)!;
        final testId = m.group(1)!;
        final deviceId = m.group(2)!;
        final kind = request.url.queryParameters['kind'];
        if (kind == null || kind.isEmpty) {
          return Response.badRequest(body: 'kind query param required');
        }
        final params = <String, Object?>{};
        for (final e in request.url.queryParameters.entries) {
          if (e.key == 'kind') continue;
          params[e.key] = e.value;
        }
        final qd = coordinator.queryDispatcherFor(testId);
        if (qd == null) {
          return Response(
            503,
            body: jsonEncode({
              'error': 'no_active_dispatcher',
              'test_id': testId,
            }),
            headers: {'content-type': 'application/json'},
          );
        }
        try {
          final res = await qd.sendQuery(
            targetDeviceId: deviceId,
            kind: kind,
            params: params,
          );
          return Response.ok(
            jsonEncode({
              'ok': res.ok,
              if (res.result != null) 'result': res.result,
              if (res.error != null) 'error': res.error!.toJson(),
            }),
            headers: {'content-type': 'application/json'},
          );
        } on TimeoutException {
          return Response(
            504,
            body: jsonEncode({
              'error': 'query_timeout',
              'kind': kind,
              'device_id': deviceId,
            }),
            headers: {'content-type': 'application/json'},
          );
        } on StateError catch (e) {
          // QueryDispatcher.dispose() completes in-flight Completers
          // with StateError when the run ends mid-query — return 503
          // so the dashboard surfaces a clean "run already ended"
          // instead of a generic 500.
          return Response(
            503,
            body: jsonEncode({
              'error': 'dispatcher_disposed',
              'message': e.message,
            }),
            headers: {'content-type': 'application/json'},
          );
        }
      }

      return Response.notFound('unknown api route: $path');
    };
  };
}

Map<String, Object?> _entryToJson(ScenarioEntry e) => switch (e) {
      ScenarioReady r => {
          'file_path': r.filePath,
          'status': 'ready',
          'metadata': _metadataToJson(r.metadata),
        },
      ScenarioError err => {
          'file_path': err.filePath,
          'status': 'error',
          'error_first_line': err.errorFirstLine,
        },
    };

Map<String, Object?> _metadataToJson(ScenarioMetadata m) => {
      'name': m.name,
      'description': m.description,
      'duration_seconds': m.durationSeconds,
      'roles': m.roles
          .map((r) => {
                'id': r.id,
                'site': r.site,
                'kind': r.kind.name,
                if (r.deviceId != null) 'device_id': r.deviceId,
              })
          .toList(),
      'fault_plan': m.faultPlan
          .map((f) => {
                'at_seconds': f.atSeconds,
                'kind': f.kind,
                'params': f.params,
              })
          .toList(),
      'seed_plan': m.seedPlan
          .map((s) => {
                'role_id': s.roleId,
                'kind': s.kind,
                'params': s.params,
              })
          .toList(),
      'expected_assertions': m.expectedAssertions
          .map((a) => {
                'primitive': a.primitive,
                'params': a.params,
              })
          .toList(),
      'budgets': {
        if (m.budgets.messagesMax != null)
          'messages_max': m.budgets.messagesMax,
        if (m.budgets.e2eP99Ms != null) 'e2e_p99_ms': m.budgets.e2eP99Ms,
      },
    };

Future<Response> _handleApiRuns(
  Request request,
  RunCoordinator coordinator,
) async {
  RunRequest req;
  try {
    final bodyText = await request.readAsString();
    final bodyJson = jsonDecode(bodyText) as Map<String, Object?>;
    req = RunRequest.fromJson(bodyJson);
  } on FormatException catch (e) {
    return Response.badRequest(
      body: jsonEncode({'error': 'bad_request', 'message': e.message}),
      headers: {'content-type': 'application/json'},
    );
  } catch (e) {
    return Response.badRequest(
      body: jsonEncode({'error': 'bad_request', 'message': 'invalid JSON: $e'}),
      headers: {'content-type': 'application/json'},
    );
  }

  try {
    final result = await coordinator.launch(
      req.scenarioId,
      req.topology,
      idempotencyKey: req.idempotencyKey,
    );
    return switch (result) {
      LaunchLaunched(:final testId, :final sites) => Response(
          202,
          body: jsonEncode({
            'test_id': testId,
            'sites': sites
                .map((s) => {'site': s.site, 'role_count': s.roleCount})
                .toList(),
          }),
          headers: {'content-type': 'application/json'},
        ),
      LaunchNotFound(:final scenarioId) => (() {
          stderr.writeln(
              '[director] LAUNCH REFUSED 404 no_such_scenario: "$scenarioId"');
          return Response(
            404,
            body: jsonEncode({
              'error': 'no_such_scenario',
              'scenario_id': scenarioId,
            }),
            headers: {'content-type': 'application/json'},
          );
        })(),
      LaunchNoSiteAvailable(:final missing, :final availableSites) => (() {
          stderr.writeln('[director] LAUNCH REFUSED 409 no_site_available for '
              'scenario="${req.scenarioId}": missing='
              '${missing.map((m) => m.toJson()).toList()}, '
              'availableSites=$availableSites');
          return Response(
            409,
            body: jsonEncode({
              'error': 'no_site_available',
              'missing': missing.map((m) => m.toJson()).toList(),
              'available_sites': availableSites,
            }),
            headers: {'content-type': 'application/json'},
          );
        })(),
      LaunchNoCapacity(:final shortfalls, :final availableSites) => (() {
          stderr.writeln('[director] LAUNCH REFUSED 409 no_capacity for '
              'scenario="${req.scenarioId}": shortfalls='
              '${shortfalls.map((s) => s.toJson()).toList()}, '
              'availableSites=$availableSites');
          return Response(
            409,
            body: jsonEncode({
              'error': 'no_capacity',
              'shortfalls': shortfalls.map((s) => s.toJson()).toList(),
              'available_sites': availableSites,
            }),
            headers: {'content-type': 'application/json'},
          );
        })(),
      LaunchConflict(:final activeTestId) => Response(
          409,
          body: jsonEncode({
            'error': 'run_in_progress',
            'active_test_id': activeTestId,
          }),
          headers: {'content-type': 'application/json'},
        ),
      LaunchAborted(:final testId, :final failedSites) => Response(
          412,
          body: jsonEncode({
            'test_id': testId,
            'error': 'preflight_failed',
            'failed_sites': failedSites
                .map((f) => {
                      'site': f.site,
                      'errors': f.errors.map((e) => e.toJson()).toList(),
                      'devices': f.devices.map((d) => d.toJson()).toList(),
                    })
                .toList(),
          }),
          headers: {'content-type': 'application/json'},
        ),
    };
  } catch (e) {
    return Response.internalServerError(
      body: jsonEncode({
        'error': 'internal_error',
        'message': e.toString(),
      }),
      headers: {'content-type': 'application/json'},
    );
  }
}
