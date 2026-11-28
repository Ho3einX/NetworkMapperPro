import 'dart:convert';

import 'http_models.dart';

/// Removes credentials and session secrets before anything is stored or exported.
///
/// Applied by default to every captured / replayed record. Users can turn it off in
/// settings, but exports always redact unless the user explicitly opts out per export.
class Redactor {
  const Redactor({this.storeCookies = false});

  /// When false, Cookie headers are dropped entirely. Set-Cookie always keeps only the cookie
  /// name and attributes (never the value) so cookie flags can still be reviewed.
  final bool storeCookies;

  static const placeholder = '[REDACTED]';

  static const sensitiveHeaders = {
    'authorization',
    'proxy-authorization',
    'cookie',
    'set-cookie',
    'x-api-key',
    'api-key',
    'x-auth-token',
    'x-access-token',
    'x-refresh-token',
    'x-csrf-token',
    'x-xsrf-token',
    'x-amz-security-token',
    'x-goog-api-key',
  };

  static const _exactKeys = {
    'password',
    'passwd',
    'pwd',
    'pass',
    'passphrase',
    'secret',
    'token',
    'accesstoken',
    'refreshtoken',
    'idtoken',
    'apikey',
    'clientsecret',
    'session',
    'sessionid',
    'sid',
    'auth',
    'authorization',
    'otp',
    'pin',
    'cvv',
    'cvc',
    'credential',
    'credentials',
    'privatekey',
    'jwt',
    'bearer',
    'csrf',
    'csrftoken',
    'xsrftoken',
    'signature',
  };

  /// True for parameter / JSON keys that usually carry credentials or tokens.
  static bool isSensitiveKey(String key) {
    final n = key.toLowerCase().replaceAll(RegExp(r'[-_.\s\[\]]'), '');
    if (n.isEmpty) return false;
    return _exactKeys.contains(n) ||
        n.contains('password') ||
        n.contains('passwd') ||
        n.contains('secret') ||
        n.endsWith('token') ||
        n.contains('apikey') ||
        n.endsWith('sessionid');
  }

  static bool isSensitiveHeader(String name) => sensitiveHeaders.contains(name.toLowerCase());

  static final _jwt = RegExp(r'eyJ[A-Za-z0-9_-]{5,}\.eyJ[A-Za-z0-9_-]{5,}\.[A-Za-z0-9_-]*');
  static final _bearer = RegExp(r'(Bearer|Basic)\s+[A-Za-z0-9._~+/=-]{8,}', caseSensitive: false);

  /// Returns the redacted headers and whether anything changed.
  (List<HttpHeader>, bool) headers(List<HttpHeader> input) {
    var changed = false;
    final out = <HttpHeader>[];
    for (final h in input) {
      final n = h.lower;
      if (n == 'cookie' && !storeCookies) {
        changed = true;
        continue; // not stored at all
      }
      if (n == 'set-cookie') {
        out.add(HttpHeader(h.name, redactSetCookie(h.value)));
        changed = true;
        continue;
      }
      if (isSensitiveHeader(n)) {
        out.add(HttpHeader(h.name, _keepScheme(h.value)));
        changed = true;
        continue;
      }
      final v = _scrubFreeText(h.value);
      if (v != h.value) changed = true;
      out.add(HttpHeader(h.name, v));
    }
    return (out, changed);
  }

  /// `Bearer abc…` → `Bearer [REDACTED]` (the scheme is useful, the credential is not).
  static String _keepScheme(String v) {
    final m = RegExp(r'^(Bearer|Basic|Digest|Token|ApiKey)\s+', caseSensitive: false).firstMatch(v);
    return m == null ? placeholder : '${m.group(0)}$placeholder';
  }

  /// `sid=abc; Path=/; Secure; HttpOnly` → `sid=[REDACTED]; Path=/; Secure; HttpOnly`.
  /// Attributes are kept so passive analysis can still review cookie flags.
  static String redactSetCookie(String v, {bool keepName = true}) {
    final parts = v.split(';');
    final first = parts.first;
    final eq = first.indexOf('=');
    final name = eq == -1 ? first.trim() : first.substring(0, eq).trim();
    final head = keepName ? '$name=$placeholder' : placeholder;
    return [head, ...parts.skip(1).map((e) => e.trim())].join('; ');
  }

  /// Redacts sensitive query parameter values; keeps everything else byte-for-byte.
  (String, bool) url(String url) {
    final q = url.indexOf('?');
    if (q == -1) return (url, false);
    final hash = url.indexOf('#', q);
    final query = hash == -1 ? url.substring(q + 1) : url.substring(q + 1, hash);
    final (rq, changed) = formEncoded(query);
    if (!changed) return (url, false);
    return ('${url.substring(0, q + 1)}$rq${hash == -1 ? '' : url.substring(hash)}', true);
  }

  /// `a=1&password=x` → `a=1&password=[REDACTED]`.
  (String, bool) formEncoded(String s) {
    var changed = false;
    final parts = s.split('&').map((p) {
      final i = p.indexOf('=');
      if (i == -1) return p;
      String key;
      try {
        key = Uri.decodeQueryComponent(p.substring(0, i));
      } catch (_) {
        key = p.substring(0, i);
      }
      if (isSensitiveKey(key)) {
        changed = true;
        return '${p.substring(0, i)}=$placeholder';
      }
      final v = p.substring(i + 1);
      final scrubbed = _scrubFreeText(v);
      if (scrubbed != v) changed = true;
      return '${p.substring(0, i)}=$scrubbed';
    }).toList();
    return (parts.join('&'), changed);
  }

  /// Redacts a body according to its content type (JSON walk, form fields, or token patterns).
  (String?, bool) body(String? body, String? contentType) {
    if (body == null || body.isEmpty) return (body, false);
    final ct = (contentType ?? '').toLowerCase();
    final trimmed = body.trimLeft();
    if (ct.contains('json') || trimmed.startsWith('{') || trimmed.startsWith('[')) {
      try {
        final decoded = jsonDecode(body);
        var changed = false;
        Object? walk(Object? v) {
          if (v is Map) {
            return {
              for (final e in v.entries)
                e.key: () {
                  if (isSensitiveKey('${e.key}') && e.value != null && e.value is! Map && e.value is! List) {
                    changed = true;
                    return placeholder;
                  }
                  return walk(e.value);
                }(),
            };
          }
          if (v is List) return v.map(walk).toList();
          if (v is String) {
            final s = _scrubFreeText(v);
            if (s != v) changed = true;
            return s;
          }
          return v;
        }

        final out = walk(decoded);
        return changed ? (jsonEncode(out), true) : (body, false);
      } catch (_) {
        // fall through to text handling
      }
    }
    if (ct.contains('x-www-form-urlencoded')) return formEncoded(body);
    final s = _scrubFreeText(body);
    return (s, s != body);
  }

  static String _scrubFreeText(String s) =>
      s.replaceAllMapped(_bearer, (m) => '${m.group(1)} $placeholder').replaceAll(_jwt, placeholder);

  static bool containsPlaceholder(String? s) => s != null && s.contains(placeholder);

  /// Applies the full policy to a request record.
  WebRequestRecord request(WebRequestRecord r) {
    final (h, hc) = headers(r.headers);
    final (u, uc) = url(r.url);
    final (b, bc) = body(r.body, r.contentType);
    final changed = hc || uc || bc;
    if (!changed) return r;
    final uri = Uri.tryParse(u);
    return WebRequestRecord(
      id: r.id,
      sessionId: r.sessionId,
      parentRequestId: r.parentRequestId,
      sourceType: r.sourceType,
      method: r.method,
      url: u,
      host: r.host,
      path: r.path,
      query: (uri?.hasQuery ?? false) ? uri!.query : r.query,
      headers: h,
      contentType: r.contentType,
      body: b,
      resourceType: r.resourceType,
      timestamp: r.timestamp,
      scopeResult: r.scopeResult,
      interceptAction: r.interceptAction,
      wasModified: r.wasModified,
      redacted: true,
      httpVersion: r.httpVersion,
    );
  }

  WebResponseRecord response(WebResponseRecord r) {
    final (h, _) = headers(r.headers);
    final (b, _) = body(r.body, r.contentType);
    return WebResponseRecord(
      id: r.id,
      requestId: r.requestId,
      statusCode: r.statusCode,
      statusMessage: r.statusMessage,
      headers: h,
      contentType: r.contentType,
      body: b,
      bodyTruncated: r.bodyTruncated,
      size: r.size,
      durationMs: r.durationMs,
      error: r.error,
      receivedAt: r.receivedAt,
    );
  }
}
