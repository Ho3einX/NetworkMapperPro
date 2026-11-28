import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/features/web_tester/data/web_repository.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/passive_analyzer.dart';
import 'package:network_mapper_pro/features/web_tester/domain/scope.dart';

import 'helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late WebRepository repo;
  final scope = Scope.fromText('https://ex.com\n*.api.ex.com');

  setUp(() async {
    db = await openTestDb();
    repo = WebRepository(db.db);
  });
  tearDown(() => db.close());

  Future<int> add(
    int sid,
    String method,
    String url, {
    int? status,
    String? ct,
    SourceType src = SourceType.fetch,
  }) async {
    final id = await repo.insertRequest(
      WebRequestRecord.build(
        sessionId: sid,
        sourceType: src,
        method: method,
        url: url,
        scope: scope.check(Uri.parse(url)),
      ),
    );
    if (status != null) {
      await repo.insertResponse(
        WebResponseRecord(requestId: id, statusCode: status, contentType: ct, receivedAt: DateTime.now()),
      );
    }
    return id;
  }

  test('session persistence: create, pause, resume, stop; history preserved', () async {
    final id = await repo.createSession('Audit', scope, notes: 'n');
    expect((await repo.openSession())!.id, id);
    await repo.setSessionStatus(id, SessionStatus.paused);
    expect((await repo.session(id))!.status, SessionStatus.paused);
    expect((await repo.openSession())!.id, id, reason: 'paused sessions are still open');
    await add(id, 'GET', 'https://ex.com/');
    await repo.setSessionStatus(id, SessionStatus.stopped);
    final s = (await repo.session(id))!;
    expect(s.status, SessionStatus.stopped);
    expect(s.endedAt, isNotNull);
    expect(s.scope.rules.map((r) => r.display), ['https://ex.com', '*.api.ex.com']);
    expect(await repo.openSession(), isNull);
    expect((await repo.history(HistoryFilter(sessionId: id))).length, 1);
  });

  test('history filters: method (incl. other), host, status class, content type, search, source', () async {
    final sid = await repo.createSession('s', scope);
    await add(sid, 'GET', 'https://ex.com/a', status: 200, ct: 'application/json');
    await add(sid, 'POST', 'https://v1.api.ex.com/login', status: 401, ct: 'text/html');
    await add(sid, 'PROPFIND', 'https://ex.com/dav');
    await add(sid, 'DELETE', 'https://ex.com/item/1', status: 500, src: SourceType.repeater);

    Future<List<String>> urls(HistoryFilter f) async => (await repo.history(f)).map((e) => e.request.url).toList();
    expect((await urls(const HistoryFilter())).length, 4);
    expect(await urls(const HistoryFilter(methods: {'POST'})), ['https://v1.api.ex.com/login']);
    expect(await urls(const HistoryFilter(methods: {'OTHER'})), ['https://ex.com/dav']);
    expect((await urls(const HistoryFilter(host: 'ex.com'))).length, 3);
    expect(await urls(const HistoryFilter(statusClass: 4)), ['https://v1.api.ex.com/login']);
    expect(await urls(const HistoryFilter(statusClass: 0)), ['https://ex.com/dav']);
    expect(await urls(const HistoryFilter(contentType: 'json')), ['https://ex.com/a']);
    expect(await urls(const HistoryFilter(search: 'item')), ['https://ex.com/item/1']);
    expect(await urls(const HistoryFilter(source: SourceType.repeater)), ['https://ex.com/item/1']);
    expect(await repo.hosts(sessionId: sid), ['ex.com', 'v1.api.ex.com']);

    final st = await repo.stats(sid);
    expect(st.total, 4);
    expect(st.replays, 1);
    expect(st.byStatusClass[2], 1);
    expect(st.byStatusClass[0], 1);
  });

  test('findings are de-duplicated per request+rule+evidence', () async {
    final sid = await repo.createSession('s', scope);
    final rid = await add(sid, 'GET', 'http://ex.com/', status: 200);
    const f = Finding(
      ruleId: 'insecure-http',
      severity: Severity.low,
      title: 't',
      description: 'd',
      verification: 'v',
      evidence: 'e',
    );
    await repo.saveFindings([f.attach(rid, sid), f.attach(rid, sid)]);
    expect((await repo.findings(sessionId: sid)).length, 1);
  });

  test('collections: create, save, rename, duplicate, delete', () async {
    final c = await repo.createCollection('Login flow');
    final r = await repo.saveRequest(
      collectionId: c,
      name: 'login',
      method: 'POST',
      url: 'https://ex.com/login',
      headers: const [HttpHeader('A', '1')],
      body: 'x',
    );
    await repo.updateSavedRequest(r, name: 'login v2', notes: 'note');
    final dup = await repo.duplicateSavedRequest(r);
    await repo.renameCollection(c, 'Auth');
    final cols = await repo.collections();
    expect(cols.single.name, 'Auth');
    expect(cols.single.count, 2);
    final items = await repo.savedRequests(collectionId: c);
    expect(items.map((e) => e.name), containsAll(['login v2', 'login v2 (کپی)']));
    expect(items.firstWhere((e) => e.id == dup).headers.single.value, '1');
    expect((await repo.savedRequests(search: 'login')).length, 2);
    await repo.deleteCollection(c);
    expect(await repo.savedRequests(), isEmpty);
  });

  test('deleteAll wipes every Web Tester table', () async {
    final sid = await repo.createSession('s', scope);
    await add(sid, 'GET', 'https://ex.com/', status: 200);
    await repo.createCollection('c');
    await repo.deleteAll();
    expect(await repo.sessions(), isEmpty);
    expect(await repo.history(const HistoryFilter()), isEmpty);
    expect(await repo.collections(), isEmpty);
  });

  test('deleting a session cascades to its requests and responses', () async {
    final sid = await repo.createSession('s', scope);
    await add(sid, 'GET', 'https://ex.com/', status: 200);
    await repo.deleteSession(sid);
    expect(await db.db.query('web_requests'), isEmpty);
    expect(await db.db.query('web_responses'), isEmpty);
  });
}
