import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'http_models.dart';

enum BodyKind {
  none('بدون بدنه'),
  json('JSON'),
  form('فرم (urlencoded)'),
  text('متن'),
  raw('خام');

  const BodyKind(this.label);
  final String label;

  static BodyKind detect(String? contentType, String? body) {
    if (body == null || body.isEmpty) return BodyKind.none;
    final ct = (contentType ?? '').toLowerCase();
    if (ct.contains('json')) return BodyKind.json;
    if (ct.contains('x-www-form-urlencoded')) return BodyKind.form;
    if (ct.startsWith('text/') || ct.contains('xml')) return BodyKind.text;
    final t = body.trimLeft();
    if (t.startsWith('{') || t.startsWith('[')) {
      try {
        jsonDecode(body);
        return BodyKind.json;
      } catch (_) {}
    }
    return BodyKind.raw;
  }
}

/// A query parameter in its raw (still URL-encoded) form, so editing never silently
/// re-encodes values the user did not touch.
@immutable
class QueryParam {
  const QueryParam(this.key, this.value, {this.hasEquals = true});
  final String key;
  final String value;
  final bool hasEquals;

  String get encoded => hasEquals ? '$key=$value' : key;

  QueryParam copyWith({String? key, String? value}) =>
      QueryParam(key ?? this.key, value ?? this.value, hasEquals: true);

  @override
  bool operator ==(Object other) =>
      other is QueryParam && other.key == key && other.value == value && other.hasEquals == hasEquals;
  @override
  int get hashCode => Object.hash(key, value, hasEquals);
}

/// Editable HTTP request used by the Interceptor, Request Editor and Repeater.
/// Immutable: every edit returns a new draft.
@immutable
class RequestDraft {
  const RequestDraft({required this.method, required this.url, this.headers = const [], this.body, this.httpVersion});

  final String method;
  final String url;
  final List<HttpHeader> headers;
  final String? body;

  /// Label only (e.g. "HTTP/1.1"); null when unknown.
  final String? httpVersion;

  static const methods = ['GET', 'POST', 'PUT', 'PATCH', 'DELETE', 'HEAD', 'OPTIONS'];
  static const stateChanging = {'POST', 'PUT', 'PATCH', 'DELETE'};

  bool get isStateChanging => stateChanging.contains(method.toUpperCase());
  String? get contentType => HeaderCodec.get(headers, 'content-type');
  BodyKind get bodyKind => BodyKind.detect(contentType, body);
  Uri? get uri => Uri.tryParse(url);

  factory RequestDraft.fromRecord(WebRequestRecord r) =>
      RequestDraft(method: r.method, url: r.url, headers: r.headers, body: r.body, httpVersion: r.httpVersion);

  RequestDraft copyWith({
    String? method,
    String? url,
    List<HttpHeader>? headers,
    String? body,
    bool clearBody = false,
  }) => RequestDraft(
    method: method ?? this.method,
    url: url ?? this.url,
    headers: headers ?? this.headers,
    body: clearBody ? null : (body ?? this.body),
    httpVersion: httpVersion,
  );

  // ---- headers ----------------------------------------------------------------

  RequestDraft addHeader(String name, String value) => copyWith(headers: [...headers, HttpHeader(name, value)]);

  RequestDraft updateHeader(int i, {String? name, String? value}) {
    final h = [...headers];
    h[i] = h[i].copyWith(name: name, value: value);
    return copyWith(headers: h);
  }

  RequestDraft removeHeader(int i) => copyWith(headers: [...headers]..removeAt(i));

  RequestDraft duplicateHeader(int i) => copyWith(headers: [...headers]..insert(i + 1, headers[i]));

  /// Sets (replaces all occurrences of) a header, or appends it.
  RequestDraft setHeader(String name, String value) {
    final n = name.toLowerCase();
    final idx = headers.indexWhere((h) => h.lower == n);
    if (idx == -1) return addHeader(name, value);
    final h = <HttpHeader>[];
    for (var i = 0; i < headers.length; i++) {
      if (headers[i].lower != n) {
        h.add(headers[i]);
      } else if (i == idx) {
        h.add(HttpHeader(headers[i].name, value));
      }
    }
    return copyWith(headers: h);
  }

  /// Indices of headers whose name or value contains [query] (case-insensitive).
  List<int> searchHeaders(String query) {
    final q = query.toLowerCase();
    return [
      for (var i = 0; i < headers.length; i++)
        if (headers[i].lower.contains(q) || headers[i].value.toLowerCase().contains(q)) i,
    ];
  }

  // ---- query parameters -------------------------------------------------------

  (String base, String query, String fragment) _splitUrl() {
    var rest = url;
    var fragment = '';
    final h = rest.indexOf('#');
    if (h != -1) {
      fragment = rest.substring(h);
      rest = rest.substring(0, h);
    }
    final q = rest.indexOf('?');
    if (q == -1) return (rest, '', fragment);
    return (rest.substring(0, q), rest.substring(q + 1), fragment);
  }

  List<QueryParam> get queryParams {
    final (_, q, _) = _splitUrl();
    if (q.isEmpty) return const [];
    return [
      for (final p in q.split('&'))
        if (p.isNotEmpty)
          p.contains('=')
              ? QueryParam(p.substring(0, p.indexOf('=')), p.substring(p.indexOf('=') + 1))
              : QueryParam(p, '', hasEquals: false),
    ];
  }

  RequestDraft withQueryParams(List<QueryParam> params) {
    final (base, _, fragment) = _splitUrl();
    final q = params.map((p) => p.encoded).join('&');
    return copyWith(url: q.isEmpty ? '$base$fragment' : '$base?$q$fragment');
  }

  static String encodeComponent(String s) => Uri.encodeQueryComponent(s);

  static String decodeComponent(String s) {
    try {
      return Uri.decodeQueryComponent(s);
    } catch (_) {
      return s;
    }
  }

  // ---- body -------------------------------------------------------------------

  /// Parses an x-www-form-urlencoded body into decoded key/value pairs.
  static List<(String, String)> parseForm(String? body) {
    if (body == null || body.isEmpty) return const [];
    return [
      for (final p in body.split('&'))
        if (p.isNotEmpty)
          (
            decodeComponent(p.contains('=') ? p.substring(0, p.indexOf('=')) : p),
            decodeComponent(p.contains('=') ? p.substring(p.indexOf('=') + 1) : ''),
          ),
    ];
  }

  static String encodeForm(List<(String, String)> fields) =>
      fields.map((f) => '${encodeComponent(f.$1)}=${encodeComponent(f.$2)}').join('&');

  /// Pretty-prints a JSON body; returns null when the body is not valid JSON.
  static String? prettyJson(String? body) {
    if (body == null) return null;
    try {
      return const JsonEncoder.withIndent('  ').convert(jsonDecode(body));
    } catch (_) {
      return null;
    }
  }

  static String? minifyJson(String? body) {
    if (body == null) return null;
    try {
      return jsonEncode(jsonDecode(body));
    } catch (_) {
      return null;
    }
  }

  // ---- change tracking --------------------------------------------------------

  /// Human-readable list of differences from [original] (empty = identical).
  List<String> diff(RequestDraft original) {
    final out = <String>[];
    if (method.toUpperCase() != original.method.toUpperCase()) out.add('متد: ${original.method} ← $method');
    if (url != original.url) out.add('آدرس تغییر کرده است');
    final oh = original.headers.map((h) => '${h.lower}:${h.value}').toList();
    final nh = headers.map((h) => '${h.lower}:${h.value}').toList();
    final added = nh.where((h) => !oh.contains(h)).length;
    final removed = oh.where((h) => !nh.contains(h)).length;
    if (added > 0 || removed > 0) out.add('هدرها: $added افزوده/تغییر، $removed حذف/تغییر');
    if ((body ?? '') != (original.body ?? '')) out.add('بدنه تغییر کرده است');
    return out;
  }

  bool differsFrom(RequestDraft original) => diff(original).isNotEmpty;

  Map<String, Object?> toJson() => {
    'method': method,
    'url': url,
    'headers': [
      for (final h in headers) [h.name, h.value],
    ],
    'body': body,
  };
}
