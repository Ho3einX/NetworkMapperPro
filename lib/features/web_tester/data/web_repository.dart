import 'package:sqflite/sqflite.dart';

import '../domain/http_models.dart';
import '../domain/passive_analyzer.dart';
import '../domain/scope.dart';

/// History filters (all optional, combined with AND).
class HistoryFilter {
  const HistoryFilter({
    this.sessionId,
    this.methods = const {},
    this.host,
    this.statusClass,
    this.contentType,
    this.search,
    this.source,
  });
  final int? sessionId;

  /// Upper-case methods; `OTHER` matches anything not in the standard list.
  final Set<String> methods;
  final String? host;

  /// 2..5 for 2xx..5xx, 0 for "no response".
  final int? statusClass;
  final String? contentType;
  final String? search;
  final SourceType? source;

  static const standardMethods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'OPTIONS'];

  HistoryFilter copyWith({
    int? sessionId,
    Set<String>? methods,
    String? host,
    int? statusClass,
    String? contentType,
    String? search,
    SourceType? source,
    bool clearHost = false,
    bool clearStatus = false,
    bool clearContentType = false,
    bool clearSource = false,
  }) => HistoryFilter(
    sessionId: sessionId ?? this.sessionId,
    methods: methods ?? this.methods,
    host: clearHost ? null : (host ?? this.host),
    statusClass: clearStatus ? null : (statusClass ?? this.statusClass),
    contentType: clearContentType ? null : (contentType ?? this.contentType),
    search: search ?? this.search,
    source: clearSource ? null : (source ?? this.source),
  );
}

class SessionStats {
  const SessionStats({
    required this.total,
    required this.bySource,
    required this.byStatusClass,
    required this.hosts,
    required this.replays,
    required this.findingsBySeverity,
    required this.outOfScope,
  });
  final int total;
  final Map<String, int> bySource;
  final Map<int, int> byStatusClass;
  final List<String> hosts;
  final int replays;
  final Map<String, int> findingsBySeverity;
  final int outOfScope;
}

class WebRepository {
  WebRepository(this.db);
  final Database db;

  // ---- sessions ---------------------------------------------------------------

  Future<int> createSession(String name, Scope scope, {String? notes, DateTime? now}) =>
      db.insert('web_testing_sessions', {
        'name': name,
        'authorized_domains': scope.toText(),
        'status': SessionStatus.active.name,
        'started_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
        'notes': notes,
      });

  Future<void> setSessionStatus(int id, SessionStatus status, {DateTime? now}) => db.update(
    'web_testing_sessions',
    {
      'status': status.name,
      if (status == SessionStatus.stopped) 'ended_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
    },
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<void> updateSession(int id, {String? name, Scope? scope, String? notes}) => db.update(
    'web_testing_sessions',
    {'name': ?name, if (scope != null) 'authorized_domains': scope.toText(), 'notes': ?notes},
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<List<WebSession>> sessions() async {
    final rows = await db.query('web_testing_sessions', orderBy: 'started_at DESC');
    return rows.map(WebSession.fromMap).toList();
  }

  Future<WebSession?> session(int id) async {
    final r = await db.query('web_testing_sessions', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : WebSession.fromMap(r.first);
  }

  /// The session currently active or paused (at most one is open at a time).
  Future<WebSession?> openSession() async {
    final r = await db.query(
      'web_testing_sessions',
      where: "status != 'stopped'",
      orderBy: 'started_at DESC',
      limit: 1,
    );
    return r.isEmpty ? null : WebSession.fromMap(r.first);
  }

  Future<void> deleteSession(int id) => db.delete('web_testing_sessions', where: 'id = ?', whereArgs: [id]);

  // ---- requests / responses ----------------------------------------------------

  Future<int> insertRequest(WebRequestRecord r) => db.insert('web_requests', r.toMap()..remove('id'));

  Future<int> insertResponse(WebResponseRecord r) =>
      db.insert('web_responses', r.toMap()..remove('id'), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> setInterceptAction(int requestId, String action) =>
      db.update('web_requests', {'intercept_action': action}, where: 'id = ?', whereArgs: [requestId]);

  Future<Exchange?> exchange(int requestId) async {
    final r = await db.query('web_requests', where: 'id = ?', whereArgs: [requestId]);
    if (r.isEmpty) return null;
    final s = await db.query('web_responses', where: 'request_id = ?', whereArgs: [requestId]);
    return Exchange(WebRequestRecord.fromMap(r.first), s.isEmpty ? null : WebResponseRecord.fromMap(s.first));
  }

  Future<List<Exchange>> history(HistoryFilter f, {int limit = 500, int offset = 0}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (f.sessionId != null) {
      where.add('q.session_id = ?');
      args.add(f.sessionId);
    }
    if (f.methods.isNotEmpty) {
      final std = f.methods.where((m) => m != 'OTHER').toList();
      final parts = <String>[];
      if (std.isNotEmpty) {
        parts.add('q.method IN (${List.filled(std.length, '?').join(',')})');
        args.addAll(std);
      }
      if (f.methods.contains('OTHER')) {
        parts.add('q.method NOT IN (${List.filled(HistoryFilter.standardMethods.length, '?').join(',')})');
        args.addAll(HistoryFilter.standardMethods);
      }
      where.add('(${parts.join(' OR ')})');
    }
    if (f.host != null && f.host!.isNotEmpty) {
      where.add('q.host = ?');
      args.add(f.host);
    }
    if (f.statusClass != null) {
      if (f.statusClass == 0) {
        where.add('(s.status_code IS NULL OR s.status_code = 0)');
      } else {
        where.add('s.status_code >= ? AND s.status_code < ?');
        args
          ..add(f.statusClass! * 100)
          ..add(f.statusClass! * 100 + 100);
      }
    }
    if (f.contentType != null && f.contentType!.isNotEmpty) {
      where.add('LOWER(COALESCE(s.content_type, q.content_type, \'\')) LIKE ?');
      args.add('%${f.contentType!.toLowerCase()}%');
    }
    if (f.search != null && f.search!.trim().isNotEmpty) {
      where.add('q.url LIKE ?');
      args.add('%${f.search!.trim()}%');
    }
    if (f.source != null) {
      where.add('q.source_type = ?');
      args.add(f.source!.name);
    }
    final sql =
        '''
      SELECT q.*, s.id AS r_id, s.status_code, s.status_message, s.headers AS r_headers, s.content_type AS r_content_type,
             s.body AS r_body, s.body_truncated, s.size, s.duration_ms, s.error, s.received_at
      FROM web_requests q LEFT JOIN web_responses s ON s.request_id = q.id
      ${where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}'}
      ORDER BY q.timestamp DESC, q.id DESC LIMIT ? OFFSET ?''';
    final rows = await db.rawQuery(sql, [...args, limit, offset]);
    return rows.map((m) {
      final req = WebRequestRecord.fromMap(m);
      final res = m['r_id'] == null
          ? null
          : WebResponseRecord.fromMap({
              'id': m['r_id'],
              'request_id': req.id,
              'status_code': m['status_code'],
              'status_message': m['status_message'],
              'headers': m['r_headers'],
              'content_type': m['r_content_type'],
              'body': m['r_body'],
              'body_truncated': m['body_truncated'],
              'size': m['size'],
              'duration_ms': m['duration_ms'],
              'error': m['error'],
              'received_at': m['received_at'],
            });
      return Exchange(req, res);
    }).toList();
  }

  Future<List<String>> hosts({int? sessionId}) async {
    final rows = await db.rawQuery(
      'SELECT DISTINCT host FROM web_requests ${sessionId == null ? '' : 'WHERE session_id = ?'} ORDER BY host',
      [?sessionId],
    );
    return rows.map((r) => r['host'] as String).where((h) => h.isNotEmpty).toList();
  }

  /// Replays of [requestId] (newest first).
  Future<List<Exchange>> replaysOf(int requestId) async {
    final rows = await db.query(
      'web_requests',
      columns: ['id'],
      where: 'parent_request_id = ?',
      whereArgs: [requestId],
      orderBy: 'timestamp DESC',
    );
    final out = <Exchange>[];
    for (final r in rows) {
      final e = await exchange(r['id'] as int);
      if (e != null) out.add(e);
    }
    return out;
  }

  Future<void> deleteRequest(int id) => db.delete('web_requests', where: 'id = ?', whereArgs: [id]);

  Future<void> deleteRequests(Iterable<int> ids) async {
    final batch = db.batch();
    for (final id in ids) {
      batch.delete('web_requests', where: 'id = ?', whereArgs: [id]);
    }
    await batch.commit(noResult: true);
  }

  // ---- findings ------------------------------------------------------------------

  Future<void> saveFindings(List<Finding> findings) async {
    final batch = db.batch();
    for (final f in findings) {
      batch.insert('security_findings', f.toMap(), conflictAlgorithm: ConflictAlgorithm.ignore);
    }
    await batch.commit(noResult: true);
  }

  Future<List<Finding>> findings({int? sessionId, int? requestId}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (sessionId != null) {
      where.add('session_id = ?');
      args.add(sessionId);
    }
    if (requestId != null) {
      where.add('request_id = ?');
      args.add(requestId);
    }
    final rows = await db.query(
      'security_findings',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'created_at DESC',
    );
    return rows.map(Finding.fromMap).toList();
  }

  // ---- stats ----------------------------------------------------------------------

  Future<SessionStats> stats(int sessionId) async {
    final total =
        Sqflite.firstIntValue(
          await db.rawQuery('SELECT COUNT(*) FROM web_requests WHERE session_id = ?', [sessionId]),
        ) ??
        0;
    final src = await db.rawQuery(
      'SELECT source_type, COUNT(*) c FROM web_requests WHERE session_id = ? GROUP BY source_type',
      [sessionId],
    );
    final st = await db.rawQuery(
      'SELECT COALESCE(s.status_code / 100, 0) k, COUNT(*) c FROM web_requests q LEFT JOIN web_responses s ON s.request_id = q.id WHERE q.session_id = ? GROUP BY k',
      [sessionId],
    );
    final fs = await db.rawQuery(
      'SELECT severity, COUNT(*) c FROM security_findings WHERE session_id = ? GROUP BY severity',
      [sessionId],
    );
    final oos =
        Sqflite.firstIntValue(
          await db.rawQuery("SELECT COUNT(*) FROM web_requests WHERE session_id = ? AND scope_result != 'in_scope'", [
            sessionId,
          ]),
        ) ??
        0;
    return SessionStats(
      total: total,
      bySource: {for (final r in src) r['source_type'] as String: r['c'] as int},
      byStatusClass: {for (final r in st) (r['k'] as int?) ?? 0: r['c'] as int},
      hosts: await hosts(sessionId: sessionId),
      replays: {for (final r in src) r['source_type'] as String: r['c'] as int}[SourceType.repeater.name] ?? 0,
      findingsBySeverity: {for (final r in fs) r['severity'] as String: r['c'] as int},
      outOfScope: oos,
    );
  }

  // ---- collections & saved requests ---------------------------------------------

  Future<int> createCollection(String name, {String? notes}) => db.insert('request_collections', {
    'name': name,
    'notes': notes,
    'created_at': DateTime.now().millisecondsSinceEpoch,
  });

  Future<void> renameCollection(int id, String name) =>
      db.update('request_collections', {'name': name}, where: 'id = ?', whereArgs: [id]);

  Future<void> updateCollectionNotes(int id, String notes) =>
      db.update('request_collections', {'notes': notes}, where: 'id = ?', whereArgs: [id]);

  Future<void> deleteCollection(int id) => db.delete('request_collections', where: 'id = ?', whereArgs: [id]);

  Future<List<RequestCollection>> collections() async {
    final rows = await db.rawQuery('''
      SELECT c.*, (SELECT COUNT(*) FROM saved_requests r WHERE r.collection_id = c.id) AS cnt
      FROM request_collections c ORDER BY c.created_at DESC''');
    return [
      for (final r in rows)
        RequestCollection(
          id: r['id'] as int,
          name: r['name'] as String,
          notes: r['notes'] as String?,
          createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
          count: r['cnt'] as int,
        ),
    ];
  }

  Future<int> saveRequest({
    int? collectionId,
    int? sourceRequestId,
    required String name,
    required String method,
    required String url,
    List<HttpHeader> headers = const [],
    String? body,
    String? notes,
  }) {
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.insert('saved_requests', {
      'collection_id': collectionId,
      'source_request_id': sourceRequestId,
      'name': name,
      'method': method,
      'url': url,
      'headers': HeaderCodec.encode(headers),
      'body': body,
      'notes': notes,
      'created_at': now,
      'updated_at': now,
    });
  }

  Future<void> updateSavedRequest(int id, {String? name, String? notes, int? collectionId}) => db.update(
    'saved_requests',
    {
      'name': ?name,
      'notes': ?notes,
      'collection_id': ?collectionId,
      'updated_at': DateTime.now().millisecondsSinceEpoch,
    },
    where: 'id = ?',
    whereArgs: [id],
  );

  Future<int> duplicateSavedRequest(int id) async {
    final r = (await db.query('saved_requests', where: 'id = ?', whereArgs: [id])).first;
    final now = DateTime.now().millisecondsSinceEpoch;
    return db.insert(
      'saved_requests',
      {...r, 'id': null, 'name': '${r['name']} (کپی)', 'created_at': now, 'updated_at': now}..remove('id'),
    );
  }

  Future<void> deleteSavedRequest(int id) => db.delete('saved_requests', where: 'id = ?', whereArgs: [id]);

  Future<List<SavedRequest>> savedRequests({int? collectionId, String? search}) async {
    final where = <String>[];
    final args = <Object?>[];
    if (collectionId != null) {
      where.add('collection_id = ?');
      args.add(collectionId);
    }
    if (search != null && search.isNotEmpty) {
      where.add('(name LIKE ? OR url LIKE ?)');
      args
        ..add('%$search%')
        ..add('%$search%');
    }
    final rows = await db.query(
      'saved_requests',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'updated_at DESC',
    );
    return rows.map(SavedRequest.fromMap).toList();
  }

  /// One-click wipe of every Web Tester table.
  Future<void> deleteAll() async {
    await db.transaction((txn) async {
      await txn.delete('security_findings');
      await txn.delete('saved_requests');
      await txn.delete('request_collections');
      await txn.delete('web_responses');
      await txn.delete('web_requests');
      await txn.delete('web_testing_sessions');
    });
  }
}
