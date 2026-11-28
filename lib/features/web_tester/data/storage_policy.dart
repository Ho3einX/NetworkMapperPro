import '../../../core/settings/app_settings.dart';
import '../domain/http_models.dart';
import '../domain/redaction.dart';

/// Applies the user's storage settings before anything hits SQLite:
/// body storage on/off, body size cap, cookie storage, and redaction (on by default).
class StoragePolicy {
  const StoragePolicy(this.settings);
  final AppSettings settings;

  Redactor get _redactor => Redactor(storeCookies: settings.storeCookies);

  String? _cap(String? s) {
    if (s == null) return null;
    final max = settings.maxBodyBytes;
    return s.length > max ? s.substring(0, max) : s;
  }

  WebRequestRecord request(WebRequestRecord r) {
    if (!r.inScope) return minimizeOutOfScope(r);
    var out = WebRequestRecord(
      sessionId: r.sessionId,
      parentRequestId: r.parentRequestId,
      sourceType: r.sourceType,
      method: r.method,
      url: r.url,
      host: r.host,
      path: r.path,
      query: r.query,
      headers: settings.storeCookies ? r.headers : r.headers.where((h) => h.lower != 'cookie').toList(),
      contentType: r.contentType,
      body: settings.saveRequestBodies ? _cap(r.body) : null,
      resourceType: r.resourceType,
      timestamp: r.timestamp,
      scopeResult: r.scopeResult,
      interceptAction: r.interceptAction,
      wasModified: r.wasModified,
      redacted: false,
      httpVersion: r.httpVersion,
    );
    if (settings.redactSensitive) out = _redactor.request(out);
    return out;
  }

  WebResponseRecord response(WebResponseRecord r) {
    final body = settings.saveResponseBodies ? _cap(r.body) : null;
    var out = WebResponseRecord(
      requestId: r.requestId,
      statusCode: r.statusCode,
      statusMessage: r.statusMessage,
      headers: settings.storeCookies
          ? r.headers
          : [
              for (final h in r.headers)
                h.lower == 'set-cookie' ? HttpHeader(h.name, Redactor.redactSetCookie(h.value, keepName: false)) : h,
            ],
      contentType: r.contentType,
      body: body,
      bodyTruncated: r.bodyTruncated || (body != null && r.body != null && body.length < r.body!.length),
      size: r.size,
      durationMs: r.durationMs,
      error: r.error,
      receivedAt: r.receivedAt,
    );
    if (settings.redactSensitive) out = _redactor.response(out);
    return out;
  }

  /// Out-of-scope traffic is recorded only as "something was requested from this
  /// origin": no path, query, headers or body are kept.
  static WebRequestRecord minimizeOutOfScope(WebRequestRecord r) {
    final u = Uri.tryParse(r.url);
    final origin = u == null || u.host.isEmpty
        ? '(نامعتبر)'
        : '${u.scheme}://${u.host}${u.hasPort ? ':${u.port}' : ''}/';
    return WebRequestRecord(
      sessionId: r.sessionId,
      sourceType: r.sourceType,
      method: r.method,
      url: origin,
      host: r.host,
      path: null,
      query: null,
      headers: const [],
      body: null,
      resourceType: r.resourceType,
      timestamp: r.timestamp,
      scopeResult: 'out_of_scope',
      redacted: true,
    );
  }
}
