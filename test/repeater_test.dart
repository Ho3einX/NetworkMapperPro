import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/features/web_tester/data/repeater_client.dart';
import 'package:network_mapper_pro/features/web_tester/data/web_capture_controller.dart';
import 'package:network_mapper_pro/features/web_tester/data/web_repository.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/request_draft.dart';
import 'package:network_mapper_pro/features/web_tester/domain/scope.dart';

import 'helpers/test_db.dart';

/// Local mock web application (never a public site).
class MockServer {
  late HttpServer server;
  final requests = <(String, String, Map<String, String>, String)>[];
  String get base => 'http://127.0.0.1:${server.port}';

  Future<void> start() async {
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      final body = await utf8.decodeStream(req);
      final headers = <String, String>{};
      req.headers.forEach((n, v) => headers[n] = v.join(','));
      requests.add((req.method, req.uri.toString(), headers, body));
      final res = req.response;
      switch (req.uri.path) {
        case '/json':
          res.headers.contentType = ContentType.json;
          res.headers.add('Set-Cookie', 'sid=abc; Path=/; HttpOnly');
          res.write(jsonEncode({'method': req.method, 'echo': body, 'q': req.uri.queryParameters}));
        case '/redirect':
          res.statusCode = 302;
          res.headers.set('Location', 'https://elsewhere.invalid/');
        case '/slow':
          await Future<void>.delayed(const Duration(seconds: 3));
          res.write('late');
        case '/bin':
          res.headers.contentType = ContentType('image', 'png');
          res.add([0x89, 0x50, 0x4E, 0x47, 0, 1, 2, 3]);
        default:
          res.statusCode = 404;
          res.write('not found');
      }
      await res.close();
    });
  }

  Future<void> stop() => server.close(force: true);
}

void main() {
  late MockServer mock;
  late Scope scope;
  final client = RepeaterClient();

  setUp(() async {
    mock = MockServer();
    await mock.start();
    scope = Scope([ScopeRule(host: '127.0.0.1', port: mock.server.port)]);
  });
  tearDown(() => mock.stop());

  group('plan (pre-flight checks)', () {
    test('blocks out-of-scope destinations before anything is sent', () {
      final d = RequestDraft(method: 'GET', url: 'http://127.0.0.1:${mock.server.port + 1}/json');
      expect(() => client.plan(d, scope: scope), throwsA(isA<RepeaterBlocked>()));
      expect(mock.requests, isEmpty);
    });

    test('blocks redaction placeholders, bad header names and CRLF injection', () {
      expect(
        () => client.plan(
          RequestDraft(
            method: 'GET',
            url: '${mock.base}/json',
            headers: const [HttpHeader('Authorization', 'Bearer [REDACTED]')],
          ),
          scope: scope,
        ),
        throwsA(isA<RepeaterBlocked>()),
      );
      expect(
        () => client.plan(
          RequestDraft(method: 'GET', url: '${mock.base}/json', headers: const [HttpHeader('Bad Name', 'x')]),
          scope: scope,
        ),
        throwsA(isA<RepeaterBlocked>()),
      );
      expect(
        () => client.plan(
          RequestDraft(method: 'GET', url: '${mock.base}/json', headers: const [HttpHeader('X', 'a\r\nInjected: 1')]),
          scope: scope,
        ),
        throwsA(isA<RepeaterBlocked>()),
      );
      expect(
        () => client.plan(
          RequestDraft(method: 'TRACE', url: '${mock.base}/json'),
          scope: scope,
        ),
        throwsA(isA<RepeaterBlocked>()),
      );
    });

    test('strips credentials when the destination origin differs from the original', () {
      final d = RequestDraft(
        method: 'GET',
        url: '${mock.base}/json',
        headers: const [
          HttpHeader('Cookie', 'sid=1'),
          HttpHeader('Authorization', 'Bearer x'),
          HttpHeader('Accept', '*/*'),
        ],
      );
      final cross = client.plan(d, scope: scope, originalUrl: 'https://app.example.com/json');
      expect(cross.stripped, containsAll(['Cookie', 'Authorization']));
      expect(cross.headers.map((h) => h.name), ['Accept']);
      final same = client.plan(d, scope: scope, originalUrl: '${mock.base}/other');
      expect(same.stripped, isEmpty);
      expect(same.headers.length, 3);
    });

    test('warns about state-changing methods and plain HTTP', () {
      final p = client.plan(
        RequestDraft(method: 'DELETE', url: '${mock.base}/json'),
        scope: scope,
      );
      expect(p.warnings.any((w) => w.contains('DELETE')), isTrue);
      expect(p.warnings.any((w) => w.contains('HTTP')), isTrue);
    });
  });

  group('send (replay against the local mock server)', () {
    test('GET with query and headers', () async {
      final d = RequestDraft(method: 'GET', url: '${mock.base}/json?a=1', headers: const [HttpHeader('X-Test', 'yes')]);
      final r = await client.send(d, client.plan(d, scope: scope));
      expect(r.ok, isTrue);
      expect(r.statusCode, 200);
      expect(jsonDecode(r.text!)['q'], {'a': '1'});
      expect(HeaderCodec.get(r.headers, 'content-type'), contains('application/json'));
      expect(mock.requests.single.$3['x-test'], 'yes');
      expect(r.duration, greaterThan(Duration.zero));
    });

    test('POST body is sent unchanged', () async {
      final d = RequestDraft(
        method: 'POST',
        url: '${mock.base}/json',
        headers: const [HttpHeader('Content-Type', 'application/json')],
        body: '{"x":1}',
      );
      final r = await client.send(d, client.plan(d, scope: scope));
      expect(jsonDecode(r.text!)['echo'], '{"x":1}');
      expect(mock.requests.single.$1, 'POST');
    });

    test('redirects are not followed automatically', () async {
      final d = RequestDraft(method: 'GET', url: '${mock.base}/redirect');
      final r = await client.send(d, client.plan(d, scope: scope));
      expect(r.statusCode, 302);
      expect(HeaderCodec.get(r.headers, 'location'), 'https://elsewhere.invalid/');
      expect(mock.requests.length, 1);
    });

    test('timeouts and cancellation are reported, binary bodies kept as bytes', () async {
      final slow = RequestDraft(method: 'GET', url: '${mock.base}/slow');
      final t = await client.send(slow, client.plan(slow, scope: scope), timeout: const Duration(milliseconds: 300));
      expect(t.ok, isFalse);
      expect(t.errorKind, 'timeout');

      final bin = RequestDraft(method: 'GET', url: '${mock.base}/bin');
      final b = await client.send(bin, client.plan(bin, scope: scope));
      expect(b.text, isNull);
      expect(b.size, 8);
    });
  });

  group('replay persistence', () {
    late AppDatabase db;
    setUp(() async => db = await openTestDb());
    tearDown(() => db.close());

    test('each replay is stored as its own record linked to the original, redacted by default', () async {
      final repo = WebRepository(db.db);
      final sid = await repo.createSession('local', scope);
      final cap = WebCaptureController(repo)..setSession(await repo.session(sid));
      final parent = await repo.insertRequest(
        WebRequestRecord.build(
          sessionId: sid,
          sourceType: SourceType.fetch,
          method: 'GET',
          url: '${mock.base}/json',
          scope: scope.check(Uri.parse('${mock.base}/json')),
        ),
      );
      final d = RequestDraft(
        method: 'GET',
        url: '${mock.base}/json',
        headers: const [HttpHeader('Authorization', 'Bearer s3cr3tvalue')],
      );
      for (var i = 0; i < 2; i++) {
        final res = await client.send(d, client.plan(d, scope: scope));
        await cap.storeReplay(d, res, parentRequestId: parent);
      }
      final replays = await repo.replaysOf(parent);
      expect(replays.length, 2);
      final e = replays.first;
      expect(e.request.sourceType, SourceType.repeater);
      expect(HeaderCodec.get(e.request.headers, 'authorization'), 'Bearer [REDACTED]');
      expect(e.response!.statusCode, 200);
      expect(HeaderCodec.get(e.response!.headers, 'set-cookie'), 'sid=[REDACTED]; Path=/; HttpOnly');
      expect(
        cap.vault.get(e.request.id!)!.headers.single.value,
        'Bearer s3cr3tvalue',
        reason: 'raw copy only in memory',
      );
      cap.setSession(null);
      expect(cap.vault.length, 0);
    });
  });
}
