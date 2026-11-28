import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/core/settings/app_settings.dart';
import 'package:network_mapper_pro/features/web_tester/data/web_capture_controller.dart';
import 'package:network_mapper_pro/features/web_tester/data/web_repository.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/request_draft.dart';
import 'package:network_mapper_pro/features/web_tester/domain/scope.dart';

import 'helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late WebRepository repo;
  late WebCaptureController cap;
  final js = <String>[];

  String msg(Map<String, Object?> m) => jsonEncode({'pageUrl': 'https://app.example.com/', ...m});

  setUp(() async {
    db = await openTestDb();
    repo = WebRepository(db.db);
    final id = await repo.createSession('t', Scope.fromText('https://app.example.com'));
    cap = WebCaptureController(repo)
      ..settings = const AppSettings(interceptTimeoutSec: 1)
      ..runJs = ((code) async => js.add(code))
      ..setSession(await repo.session(id));
    js.clear();
  });
  tearDown(() async {
    cap.dispose();
    await db.close();
  });

  test('fetch request + response are persisted for in-scope pages', () async {
    await cap.handleBridgeMessage(
      msg({
        'type': 'request',
        'id': 'a',
        'kind': 'fetch',
        'method': 'POST',
        'url': '/api',
        'headers': [
          ['Content-Type', 'application/json'],
        ],
        'body': '{"password":"x","n":1}',
        'bodyText': true,
      }),
    );
    await cap.handleBridgeMessage(
      msg({
        'type': 'response',
        'id': 'a',
        'status': 200,
        'headers': [
          ['content-type', 'application/json'],
        ],
        'body': '{"ok":true}',
        'duration': 5,
      }),
    );
    final h = await repo.history(const HistoryFilter());
    expect(h.length, 1);
    expect(h.single.request.url, 'https://app.example.com/api');
    expect(h.single.request.sourceType, SourceType.fetch);
    expect(h.single.request.body, contains('[REDACTED]'));
    expect(h.single.response!.statusCode, 200);
    expect(h.single.response!.durationMs, 5);
  });

  test('messages from out-of-scope pages are ignored', () async {
    await cap.handleBridgeMessage(
      jsonEncode({
        'type': 'request',
        'id': 'b',
        'method': 'GET',
        'url': 'https://app.example.com/x',
        'pageUrl': 'https://evil.example.net/',
      }),
    );
    expect(await repo.history(const HistoryFilter()), isEmpty);
  });

  test('cross-origin requests from an in-scope page keep only the origin', () async {
    await cap.handleBridgeMessage(
      msg({
        'type': 'request',
        'id': 'c',
        'method': 'GET',
        'url': 'https://tracker.other.com/p?uid=1',
        'headers': [
          ['X', 'y'],
        ],
      }),
    );
    final h = (await repo.history(const HistoryFilter())).single.request;
    expect(h.url, 'https://tracker.other.com/');
    expect(h.inScope, isFalse);
    expect(h.headers, isEmpty);
  });

  test('paused / stopped sessions capture nothing', () async {
    await repo.setSessionStatus(cap.session!.id, SessionStatus.paused);
    cap.setSession(await repo.session(cap.session!.id));
    await cap.handleBridgeMessage(msg({'type': 'request', 'id': 'd', 'method': 'GET', 'url': '/x'}));
    await cap.recordNavigation('https://app.example.com/', mainFrame: true);
    expect(await repo.history(const HistoryFilter()), isEmpty);
  });

  group('interceptor', () {
    test('in-scope requests are queued and forwarded on demand', () async {
      await cap.setIntercept(true);
      expect(js.last, contains('"intercept":true'));
      await cap.handleBridgeMessage(
        msg({'type': 'intercept', 'id': 'i1', 'kind': 'fetch', 'method': 'GET', 'url': '/api/me', 'bodyText': true}),
      );
      expect(cap.pending.length, 1);
      await cap.forward(cap.pending.first);
      expect(cap.pending, isEmpty);
      expect(js.last, contains('resolve("i1", {"action":"forward"})'));
      expect(cap.forwardedCount, 1);
    });

    test('out-of-scope intercept requests are released immediately', () async {
      await cap.setIntercept(true);
      await cap.handleBridgeMessage(
        msg({'type': 'intercept', 'id': 'i2', 'method': 'GET', 'url': 'https://cdn.other.com/lib.js'}),
      );
      expect(cap.pending, isEmpty);
      expect(js.last, contains('"action":"forward"'));
    });

    test('drop and edit; edits must stay in scope', () async {
      await cap.setIntercept(true);
      await cap.handleBridgeMessage(
        msg({'type': 'intercept', 'id': 'i3', 'method': 'POST', 'url': '/a', 'body': 'x=1', 'bodyText': true}),
      );
      await cap.handleBridgeMessage(
        msg({'type': 'intercept', 'id': 'i4', 'method': 'POST', 'url': '/b', 'body': 'x=1', 'bodyText': true}),
      );
      final p3 = cap.pending.first, p4 = cap.pending.last;
      await cap.drop(p3);
      expect(js.last, contains('"action":"drop"'));
      final err = await cap.forwardEdited(p4, p4.original.copyWith(url: 'https://evil.com/b'));
      expect(err, isNotNull);
      expect(cap.pending.length, 1);
      final ok = await cap.forwardEdited(p4, p4.original.copyWith(body: 'x=2').setHeader('X-Test', '1'));
      expect(ok, isNull);
      final last = js.last;
      expect(last, contains('"action":"edit"'));
      expect(last, contains('"body":"x=2"'));
      expect(last, contains('X-Test'));
      expect(cap.droppedCount, 1);
      expect(cap.editedCount, 1);
    });

    test('safety timeout releases a forgotten request', () async {
      await cap.setIntercept(true);
      await cap.handleBridgeMessage(msg({'type': 'intercept', 'id': 'i5', 'method': 'GET', 'url': '/slow'}));
      expect(cap.pending.length, 1);
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(cap.pending, isEmpty);
      expect(cap.timedOutCount, 1);
    });

    test('turning the interceptor off releases everything', () async {
      await cap.setIntercept(true);
      await cap.handleBridgeMessage(msg({'type': 'intercept', 'id': 'i6', 'method': 'GET', 'url': '/x'}));
      await cap.setIntercept(false);
      expect(cap.pending, isEmpty);
      expect(js.any((c) => c.contains('releaseAll')), isTrue);
    });

    test('cannot be enabled without an active session', () async {
      cap.setSession(null);
      await cap.setIntercept(true);
      expect(cap.interceptEnabled, isFalse);
    });
  });

  test('navigation and HTTP error observations are recorded', () async {
    await cap.recordNavigation('https://app.example.com/home', mainFrame: true);
    await cap.recordHttpError('https://app.example.com/missing.png', 404, {'content-type': 'text/html'});
    await cap.recordResourceError('https://app.example.com/', 'cert expired', 'failedSslHandshake');
    final h = await repo.history(const HistoryFilter());
    expect(h.length, 3);
    expect(h.where((e) => e.request.sourceType == SourceType.navigation).length, 1);
    expect(h.firstWhere((e) => e.response?.statusCode == 404).request.resourceType, 'resource');
    expect(h.firstWhere((e) => e.response?.error != null).response!.error, contains('failedSslHandshake'));
  });

  test('RawVault is bounded', () {
    final v = RawVault(capacity: 2);
    for (var i = 0; i < 5; i++) {
      v.put(i, RequestDraft(method: 'GET', url: 'https://a/$i'));
    }
    expect(v.length, 2);
    expect(v.get(0), isNull);
    expect(v.get(4), isNotNull);
  });
}
