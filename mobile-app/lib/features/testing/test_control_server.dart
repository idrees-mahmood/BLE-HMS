import 'dart:convert';
import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'test_mode_service.dart';

class TestControlServer {
  final dynamic _server;
  TestControlServer._(this._server);
  int get port => (_server as dynamic).port as int;

  /// [deviceId] is echoed by the `/test/ping` liveness probe so
  /// site_runner's PreflightChecker can verify the ADB-forwarded port
  /// reaches the expected phone (and not a different one with the
  /// same port forwarded). Provided at start-time so the route can
  /// answer synchronously.
  static Future<TestControlServer> start({
    required int port,
    required TestModeService service,
    required String deviceId,
  }) async {
    Future<Response> handler(Request req) async {
      switch ('${req.method} ${req.url.path}') {
        case 'POST test/begin':
          final body =
              jsonDecode(await req.readAsString()) as Map<String, Object?>;
          service.begin(
            testId: body['test_id'] as String,
            step: (body['step'] ?? '') as String,
          );
          return Response(204);
        case 'POST test/step':
          final body =
              jsonDecode(await req.readAsString()) as Map<String, Object?>;
          service.updateStep((body['step'] ?? '') as String);
          return Response(204);
        case 'POST test/end':
          service.end();
          return Response(204);
        // Pre-flight liveness probe — site_runner's PreflightChecker
        // GETs this to distinguish "phone present" (ADB lists it,
        // SiteConfig has it) from "phone reachable" (the test-mode
        // HTTP listener responds). Per L8.6.1 of the orchestrator-
        // vision alignment contract: a phone in attachedPhones whose
        // /test/ping fails surfaces as `phone_unreachable` in the
        // preflight result, not `missing_phone`.
        //
        // Returns 200 with the device id (echoed so the caller can
        // verify it actually reached the right phone — important
        // when ADB forwarding to multiple phones uses different
        // local ports).
        case 'GET test/ping':
          return Response.ok(
            jsonEncode({'ok': true, 'device_id': deviceId}),
            headers: const {'content-type': 'application/json'},
          );
        default:
          return Response.notFound('not found');
      }
    }

    final server = await shelf_io.serve(handler, '127.0.0.1', port);
    return TestControlServer._(server);
  }

  Future<void> close() async => (_server as dynamic).close(force: true);
}
