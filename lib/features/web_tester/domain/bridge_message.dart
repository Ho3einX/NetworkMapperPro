import 'dart:convert';

import 'http_models.dart';

enum BridgeType { ready, request, intercept, response, error, dropped }

/// A message posted by the injected instrumentation script through the
/// `NMPBridge` JavaScript channel. Parsed defensively: the page could be hostile,
/// so every field is type-checked and size-capped.
class BridgeMessage {
  BridgeMessage._({
    required this.type,
    required this.id,
    this.kind,
    this.method,
    this.url,
    this.headers = const [],
    this.body,
    this.bodyNote,
    this.bodyText = false,
    this.edited = false,
    this.interceptReason,
    this.status,
    this.statusText,
    this.responseHeaders = const [],
    this.responseBody,
    this.truncated = false,
    this.size,
    this.durationMs,
    this.error,
    this.pageUrl,
  });

  final BridgeType type;
  final String id;
  final String? kind;
  final String? method;
  final String? url;
  final List<HttpHeader> headers;
  final String? body;
  final String? bodyNote;
  final bool bodyText;
  final bool edited;
  final String? interceptReason;
  final int? status;
  final String? statusText;
  final List<HttpHeader> responseHeaders;
  final String? responseBody;
  final bool truncated;
  final int? size;
  final int? durationMs;
  final String? error;
  final String? pageUrl;

  static const maxMessageChars = 2 * 1024 * 1024;

  static BridgeMessage? parse(String raw) {
    if (raw.length > maxMessageChars) return null;
    Object? v;
    try {
      v = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (v is! Map) return null;
    final Map<Object?, Object?> v0 = v;
    final type = BridgeType.values.where((t) => t.name == v0['type']).firstOrNull;
    if (type == null) return null;
    final id = v0['id'];
    if (type != BridgeType.ready && (id is! String || id.isEmpty || id.length > 64)) return null;

    String? str(String k, [int max = 1 << 20]) {
      final x = v0[k];
      if (x is! String) return null;
      return x.length > max ? x.substring(0, max) : x;
    }

    int? integer(String k) {
      final x = v0[k];
      if (x is int) return x;
      if (x is double) return x.toInt();
      return null;
    }

    List<HttpHeader> headers(Object? h) {
      if (h is! List) return const [];
      return [
        for (final e in h.take(200))
          if (e is List && e.length == 2 && e[0] is String && e[1] is String)
            HttpHeader(e[0] as String, e[1] as String),
      ];
    }

    final pageUrl = str('pageUrl', 8192);
    var url = str('url', 8192);
    if (url != null && pageUrl != null) {
      final base = Uri.tryParse(pageUrl);
      final u = Uri.tryParse(url);
      if (base != null && u != null && !u.hasScheme) url = base.resolveUri(u).toString();
    }
    final method = str('method', 16)?.toUpperCase();
    if (method != null && !RegExp(r'^[A-Z]+$').hasMatch(method)) return null;

    var respHeaders = headers(v0['headers']);
    final rawHeaders = str('rawHeaders', 65536);
    if (type == BridgeType.response && rawHeaders != null) respHeaders = HeaderCodec.parseRaw(rawHeaders);

    final isResp = type == BridgeType.response;
    return BridgeMessage._(
      type: type,
      id: id is String ? id : '',
      kind: str('kind', 16),
      method: method,
      url: url,
      headers: isResp ? const [] : headers(v0['headers']),
      body: isResp ? null : str('body'),
      bodyNote: str('bodyNote', 200),
      bodyText: v0['bodyText'] == true,
      edited: v0['edited'] == true,
      interceptReason: str('interceptReason', 64),
      status: integer('status'),
      statusText: str('statusText', 200),
      responseHeaders: isResp ? respHeaders : const [],
      responseBody: isResp ? str('body') : null,
      truncated: v0['truncated'] == true,
      size: integer('size'),
      durationMs: integer('duration'),
      error: str('error', 500),
      pageUrl: pageUrl,
    );
  }
}
