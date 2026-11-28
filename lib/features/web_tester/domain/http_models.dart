import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'scope.dart';

/// One header line. Order and duplicates are preserved (HTTP allows both).
@immutable
class HttpHeader {
  const HttpHeader(this.name, this.value);
  final String name;
  final String value;

  String get lower => name.toLowerCase();
  HttpHeader copyWith({String? name, String? value}) => HttpHeader(name ?? this.name, value ?? this.value);

  @override
  bool operator ==(Object other) => other is HttpHeader && other.name == name && other.value == value;
  @override
  int get hashCode => Object.hash(name, value);
  @override
  String toString() => '$name: $value';
}

class HeaderCodec {
  HeaderCodec._();

  static String encode(List<HttpHeader> h) => jsonEncode([
    for (final x in h) [x.name, x.value],
  ]);

  static List<HttpHeader> decode(String? s) {
    if (s == null || s.isEmpty) return const [];
    try {
      final v = jsonDecode(s);
      if (v is! List) return const [];
      return [
        for (final e in v)
          if (e is List && e.length == 2) HttpHeader('${e[0]}', '${e[1]}'),
      ];
    } catch (_) {
      return const [];
    }
  }

  /// Parses XHR's getAllResponseHeaders() / raw header blocks.
  static List<HttpHeader> parseRaw(String raw) {
    final out = <HttpHeader>[];
    for (final line in raw.split(RegExp(r'\r?\n'))) {
      final i = line.indexOf(':');
      if (i <= 0) continue;
      out.add(HttpHeader(line.substring(0, i).trim(), line.substring(i + 1).trim()));
    }
    return out;
  }

  static String? get(List<HttpHeader> h, String name) {
    final n = name.toLowerCase();
    for (final x in h) {
      if (x.lower == n) return x.value;
    }
    return null;
  }

  static List<String> getAll(List<HttpHeader> h, String name) {
    final n = name.toLowerCase();
    return [
      for (final x in h)
        if (x.lower == n) x.value,
    ];
  }
}

enum SourceType {
  navigation('ناوبری'),
  fetch('fetch'),
  xhr('XHR'),
  resourceError('خطای منبع'),
  repeater('ریپیتر'),
  manual('دستی');

  const SourceType(this.label);
  final String label;
  static SourceType parse(String? s) =>
      SourceType.values.firstWhere((e) => e.name == s, orElse: () => SourceType.manual);
}

@immutable
class WebRequestRecord {
  const WebRequestRecord({
    this.id,
    this.sessionId,
    this.parentRequestId,
    required this.sourceType,
    required this.method,
    required this.url,
    required this.host,
    this.path,
    this.query,
    this.headers = const [],
    this.contentType,
    this.body,
    this.resourceType,
    required this.timestamp,
    required this.scopeResult,
    this.interceptAction,
    this.wasModified = false,
    this.redacted = false,
    this.httpVersion,
  });

  final int? id;
  final int? sessionId;
  final int? parentRequestId;
  final SourceType sourceType;
  final String method;
  final String url;
  final String host;
  final String? path;
  final String? query;
  final List<HttpHeader> headers;
  final String? contentType;
  final String? body;
  final String? resourceType;
  final DateTime timestamp;
  final String scopeResult;
  final String? interceptAction;
  final bool wasModified;
  final bool redacted;
  final String? httpVersion;

  bool get inScope => scopeResult == 'in_scope';

  factory WebRequestRecord.build({
    int? sessionId,
    int? parentRequestId,
    required SourceType sourceType,
    required String method,
    required String url,
    List<HttpHeader> headers = const [],
    String? body,
    String? resourceType,
    DateTime? timestamp,
    required ScopeDecision scope,
    String? interceptAction,
    bool wasModified = false,
    bool redacted = false,
    String? httpVersion,
  }) {
    final u = Uri.tryParse(url);
    return WebRequestRecord(
      sessionId: sessionId,
      parentRequestId: parentRequestId,
      sourceType: sourceType,
      method: method.toUpperCase(),
      url: url,
      host: u?.host ?? '',
      path: u?.path,
      query: (u?.hasQuery ?? false) ? u!.query : null,
      headers: headers,
      contentType: HeaderCodec.get(headers, 'content-type'),
      body: body,
      resourceType: resourceType,
      timestamp: timestamp ?? DateTime.now(),
      scopeResult: scope.dbValue,
      interceptAction: interceptAction,
      wasModified: wasModified,
      redacted: redacted,
      httpVersion: httpVersion,
    );
  }

  Map<String, Object?> toMap() => {
    'id': ?id,
    'session_id': sessionId,
    'parent_request_id': parentRequestId,
    'source_type': sourceType.name,
    'method': method,
    'url': url,
    'host': host,
    'path': path,
    'query': query,
    'request_headers': HeaderCodec.encode(headers),
    'content_type': contentType,
    'body': body,
    'resource_type': resourceType,
    'timestamp': timestamp.millisecondsSinceEpoch,
    'scope_result': scopeResult,
    'intercept_action': interceptAction,
    'was_modified': wasModified ? 1 : 0,
    'redacted': redacted ? 1 : 0,
    'http_version': httpVersion,
  };

  factory WebRequestRecord.fromMap(Map<String, Object?> m) => WebRequestRecord(
    id: m['id'] as int?,
    sessionId: m['session_id'] as int?,
    parentRequestId: m['parent_request_id'] as int?,
    sourceType: SourceType.parse(m['source_type'] as String?),
    method: m['method'] as String,
    url: m['url'] as String,
    host: m['host'] as String,
    path: m['path'] as String?,
    query: m['query'] as String?,
    headers: HeaderCodec.decode(m['request_headers'] as String?),
    contentType: m['content_type'] as String?,
    body: m['body'] as String?,
    resourceType: m['resource_type'] as String?,
    timestamp: DateTime.fromMillisecondsSinceEpoch(m['timestamp'] as int),
    scopeResult: m['scope_result'] as String,
    interceptAction: m['intercept_action'] as String?,
    wasModified: (m['was_modified'] as int? ?? 0) == 1,
    redacted: (m['redacted'] as int? ?? 0) == 1,
    httpVersion: m['http_version'] as String?,
  );
}

@immutable
class WebResponseRecord {
  const WebResponseRecord({
    this.id,
    required this.requestId,
    this.statusCode,
    this.statusMessage,
    this.headers = const [],
    this.contentType,
    this.body,
    this.bodyTruncated = false,
    this.size,
    this.durationMs,
    this.error,
    required this.receivedAt,
  });

  final int? id;
  final int requestId;
  final int? statusCode;
  final String? statusMessage;
  final List<HttpHeader> headers;
  final String? contentType;
  final String? body;
  final bool bodyTruncated;
  final int? size;
  final int? durationMs;
  final String? error;
  final DateTime receivedAt;

  Map<String, Object?> toMap() => {
    'id': ?id,
    'request_id': requestId,
    'status_code': statusCode,
    'status_message': statusMessage,
    'headers': HeaderCodec.encode(headers),
    'content_type': contentType,
    'body': body,
    'body_truncated': bodyTruncated ? 1 : 0,
    'size': size,
    'duration_ms': durationMs,
    'error': error,
    'received_at': receivedAt.millisecondsSinceEpoch,
  };

  factory WebResponseRecord.fromMap(Map<String, Object?> m) => WebResponseRecord(
    id: m['id'] as int?,
    requestId: m['request_id'] as int,
    statusCode: m['status_code'] as int?,
    statusMessage: m['status_message'] as String?,
    headers: HeaderCodec.decode(m['headers'] as String?),
    contentType: m['content_type'] as String?,
    body: m['body'] as String?,
    bodyTruncated: (m['body_truncated'] as int? ?? 0) == 1,
    size: m['size'] as int?,
    durationMs: m['duration_ms'] as int?,
    error: m['error'] as String?,
    receivedAt: DateTime.fromMillisecondsSinceEpoch(m['received_at'] as int),
  );
}

/// Request + optional response, as shown in the history list.
@immutable
class Exchange {
  const Exchange(this.request, this.response);
  final WebRequestRecord request;
  final WebResponseRecord? response;
}

enum SessionStatus {
  active('فعال'),
  paused('متوقف موقت'),
  stopped('پایان‌یافته');

  const SessionStatus(this.label);
  final String label;
  static SessionStatus parse(String? s) =>
      SessionStatus.values.firstWhere((e) => e.name == s, orElse: () => SessionStatus.stopped);
}

@immutable
class WebSession {
  const WebSession({
    required this.id,
    required this.name,
    required this.scope,
    required this.status,
    required this.startedAt,
    this.endedAt,
    this.notes,
  });

  final int id;
  final String name;
  final Scope scope;
  final SessionStatus status;
  final DateTime startedAt;
  final DateTime? endedAt;
  final String? notes;

  bool get capturing => status == SessionStatus.active;

  factory WebSession.fromMap(Map<String, Object?> m) {
    Scope scope;
    try {
      scope = Scope.fromText(m['authorized_domains'] as String);
    } catch (_) {
      scope = Scope.empty;
    }
    return WebSession(
      id: m['id'] as int,
      name: m['name'] as String,
      scope: scope,
      status: SessionStatus.parse(m['status'] as String?),
      startedAt: DateTime.fromMillisecondsSinceEpoch(m['started_at'] as int),
      endedAt: m['ended_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['ended_at'] as int),
      notes: m['notes'] as String?,
    );
  }
}

@immutable
class RequestCollection {
  const RequestCollection({required this.id, required this.name, this.notes, required this.createdAt, this.count = 0});
  final int id;
  final String name;
  final String? notes;
  final DateTime createdAt;
  final int count;
}

@immutable
class SavedRequest {
  const SavedRequest({
    required this.id,
    this.collectionId,
    this.sourceRequestId,
    required this.name,
    required this.method,
    required this.url,
    this.headers = const [],
    this.body,
    this.notes,
    required this.createdAt,
    required this.updatedAt,
  });

  final int id;
  final int? collectionId;
  final int? sourceRequestId;
  final String name;
  final String method;
  final String url;
  final List<HttpHeader> headers;
  final String? body;
  final String? notes;
  final DateTime createdAt;
  final DateTime updatedAt;

  factory SavedRequest.fromMap(Map<String, Object?> m) => SavedRequest(
    id: m['id'] as int,
    collectionId: m['collection_id'] as int?,
    sourceRequestId: m['source_request_id'] as int?,
    name: m['name'] as String,
    method: m['method'] as String,
    url: m['url'] as String,
    headers: HeaderCodec.decode(m['headers'] as String?),
    body: m['body'] as String?,
    notes: m['notes'] as String?,
    createdAt: DateTime.fromMillisecondsSinceEpoch(m['created_at'] as int),
    updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updated_at'] as int),
  );
}
