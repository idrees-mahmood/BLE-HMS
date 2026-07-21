// harness/director/test/server_dashboard_html_test.dart
import 'dart:io';

import 'package:harness_director/src/server.dart';
import 'package:http/http.dart' as http;
import 'package:test/test.dart';

void main() {
  group('GET /dashboard (static page)', () {
    late DirectorServer server;
    late String url;

    setUp(() async {
      server = await DirectorServer.start(
        port: 0,
        dbDir: Directory.systemTemp.createTempSync().path,
        token: 'k',
      );
      url = 'http://127.0.0.1:${server.port}';
    });

    tearDown(() async {
      await server.close();
    });

    test('GET /dashboard returns 200 + HTML', () async {
      final r = await http.get(Uri.parse('$url/dashboard'));
      expect(r.statusCode, 200);
      expect(r.headers['content-type'], contains('text/html'));
      expect(r.body, contains('<title>HMS Director Dashboard'));
      // Sanity: four panel container ids present.
      expect(r.body, contains('id="sites-panel"'));
      expect(r.body, contains('id="scenarios-panel"'));
      expect(r.body, contains('id="run-panel"'));
      expect(r.body, contains('id="history-panel"'));
    });

    test('GET /dashboard.css returns 200 + CSS', () async {
      final r = await http.get(Uri.parse('$url/dashboard.css'));
      expect(r.statusCode, 200);
      expect(r.headers['content-type'], contains('text/css'));
    });

    test('static assets do NOT require auth', () async {
      // The HTML page itself bootstraps the WS connection which then
      // gates on the token. The asset routes are intentionally
      // unauthenticated so the page can load before the user enters
      // their token.
      final r1 = await http.get(Uri.parse('$url/dashboard'));
      final r2 = await http.get(Uri.parse('$url/dashboard.css'));
      expect(r1.statusCode, 200);
      expect(r2.statusCode, 200);
    });
  });
}
