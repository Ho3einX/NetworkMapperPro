import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../domain/http_models.dart';
import '../domain/redaction.dart';
import '../domain/request_draft.dart';
import '../domain/scope.dart';
import '../domain/url_validation.dart';

/// Why a send was refused before any byte left the device.
class RepeaterBlocked implements Exception {
  RepeaterBlocked(this.message);
  final String message;
  @override
  String toString() => message;
}

class RepeaterResult {
  const RepeaterResult({
    this.statusCode,
    this.statusMessage,
    this.headers = const [],
    this.bytes,
    this.text,
    this.contentType,
    required this.duration,
    this.error,
    this.errorKind,
    this.sentHeaders = const [],
    this.strippedHeaders = const [],
  });

  final int? statusCode;
  final String? statusMessage;
  final List<HttpHeader> headers;
  final Uint8List? bytes;
  final String? text;
  final String? contentType;
  final Duration duration;
  final String? error;

  /// timeout / tls / connection / cancelled / other
  final String? errorKind;

  /// Headers actually sent (after cross-origin credential stripping).
  final List<HttpHeader> sentHeaders;
  final List<String> strippedHeaders;

  int get size => bytes?.length ?? 0;
  bool get ok => error == null;
  bool get isText => text != null;
}

/// Pre-flight result shown to the user in the confirmation dialog.
class SendPlan {
  const SendPlan({required this.uri, required this.headers, required this.stripped, required this.warnings});
  final Uri uri;
  final List<HttpHeader> headers;
  final List<String> stripped;
  final List<String> warnings;
}

/// App-owned HTTP client for manual replay. Standard TLS validation (system trust store
/// only), redirects are NOT followed automatically, no cookie jar, and credentials are
/// never carried to a different origin.
class RepeaterClient {
  RepeaterClient({Dio? dio}) : _dio = dio ?? Dio();
  final Dio _dio;

  static const credentialHeaders = {'cookie', 'authorization', 'proxy-authorization'};
  static const _hopByHop = {
    'content-length',
    'connection',
    'keep-alive',
    'transfer-encoding',
    'upgrade',
    'te',
    'trailer',
  };

  /// Validates and prepares a send. Throws [RepeaterBlocked] when it must not be sent.
  ///
  /// * URL must be well-formed http(s) without user-info and inside [scope].
  /// * If the destination origin differs from [originalUrl]'s origin, Cookie /
  ///   Authorization / Proxy-Authorization are removed.
  /// * Redaction placeholders may not be sent (they would leak "[REDACTED]" and break auth).
  SendPlan plan(RequestDraft draft, {required Scope scope, String? originalUrl}) {
    final v = validateRequestUrl(draft.url, scope: scope);
    if (!v.ok) throw RepeaterBlocked(v.error!);
    if (!RequestDraft.methods.contains(draft.method.toUpperCase())) {
      throw RepeaterBlocked('متد ${draft.method} پشتیبانی نمی‌شود');
    }
    for (final h in draft.headers) {
      if (!RegExp(r"^[!#$%&'*+.^_`|~0-9A-Za-z-]+$").hasMatch(h.name)) {
        throw RepeaterBlocked('نام هدر نامعتبر: ${h.name}');
      }
      if (h.value.contains('\n') || h.value.contains('\r')) {
        throw RepeaterBlocked('مقدار هدر ${h.name} شامل خط جدید است');
      }
    }
    if (draft.headers.any((h) => Redactor.containsPlaceholder(h.value)) ||
        Redactor.containsPlaceholder(draft.body) ||
        Redactor.containsPlaceholder(draft.url)) {
      throw RepeaterBlocked(
        'درخواست شامل مقدار ${Redactor.placeholder} است. مقدار واقعی را وارد کنید یا آن هدر/فیلد را حذف کنید.',
      );
    }
    final warnings = <String>[];
    var headers = draft.headers.where((h) => !_hopByHop.contains(h.lower)).toList();
    final stripped = <String>[];
    final orig = originalUrl == null ? null : Uri.tryParse(originalUrl);
    if (orig != null && !_sameOrigin(orig, v.uri!)) {
      headers = headers.where((h) {
        if (credentialHeaders.contains(h.lower)) {
          stripped.add(h.name);
          return false;
        }
        return true;
      }).toList();
      if (stripped.isNotEmpty) {
        warnings.add('مقصد با مبدأ اصلی متفاوت است؛ هدرهای اعتبارنامه حذف شدند: ${stripped.join(', ')}');
      }
    }
    if (v.uri!.scheme == 'http') warnings.add('اتصال رمزنشده (HTTP) است.');
    final host = HeaderCodec.get(headers, 'host');
    if (host != null && host.split(':').first.toLowerCase() != v.uri!.host.toLowerCase()) {
      warnings.add('هدر Host ($host) با میزبان آدرس متفاوت است.');
    }
    if (draft.isStateChanging) warnings.add('متد ${draft.method} ممکن است وضعیت سرور را تغییر دهد.');
    return SendPlan(uri: v.uri!, headers: headers, stripped: stripped, warnings: warnings);
  }

  static bool _sameOrigin(Uri a, Uri b) =>
      a.scheme == b.scheme && a.host.toLowerCase() == b.host.toLowerCase() && _port(a) == _port(b);
  static int _port(Uri u) => u.hasPort ? u.port : (u.scheme == 'https' ? 443 : 80);

  /// Sends a request prepared by [plan]. Never call without explicit user confirmation.
  Future<RepeaterResult> send(
    RequestDraft draft,
    SendPlan plan, {
    Duration timeout = const Duration(seconds: 20),
    CancelToken? cancel,
  }) async {
    final sw = Stopwatch()..start();
    final headerMap = <String, String>{};
    for (final h in plan.headers) {
      final k = h.name;
      headerMap[k] = headerMap.containsKey(k)
          ? '${headerMap[k]}${h.lower == 'cookie' ? '; ' : ', '}${h.value}'
          : h.value;
    }
    final method = draft.method.toUpperCase();
    final sendBody = method != 'GET' && method != 'HEAD' && (draft.body?.isNotEmpty ?? false);
    _dio.options.connectTimeout = timeout;
    try {
      final res = await _dio.requestUri<List<int>>(
        plan.uri,
        data: sendBody ? utf8.encode(draft.body!) : null,
        cancelToken: cancel,
        options: Options(
          method: method,
          headers: headerMap,
          responseType: ResponseType.bytes,
          followRedirects: false,
          validateStatus: (_) => true,
          sendTimeout: timeout,
          receiveTimeout: timeout,
          receiveDataWhenStatusError: true,
          // Keep header names exactly as the user typed them.
          preserveHeaderCase: true,
        ),
      );
      sw.stop();
      final bytes = Uint8List.fromList(res.data ?? const []);
      final headers = <HttpHeader>[];
      res.headers.forEach((name, values) {
        for (final v in values) {
          headers.add(HttpHeader(name, v));
        }
      });
      final ct = HeaderCodec.get(headers, 'content-type');
      return RepeaterResult(
        statusCode: res.statusCode,
        statusMessage: res.statusMessage,
        headers: headers,
        bytes: bytes,
        text: decodeText(bytes, ct),
        contentType: ct,
        duration: sw.elapsed,
        sentHeaders: plan.headers,
        strippedHeaders: plan.stripped,
      );
    } on DioException catch (e) {
      sw.stop();
      final (kind, msg) = _classify(e);
      return RepeaterResult(
        duration: sw.elapsed,
        error: msg,
        errorKind: kind,
        sentHeaders: plan.headers,
        strippedHeaders: plan.stripped,
      );
    }
  }

  static (String, String) _classify(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.transformTimeout:
        return ('timeout', 'مهلت درخواست به پایان رسید');
      case DioExceptionType.badCertificate:
        return ('tls', 'TLS certificate validation failed (گواهی نامعتبر؛ اتصال برقرار نشد)');
      case DioExceptionType.cancel:
        return ('cancelled', 'درخواست لغو شد');
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
      case DioExceptionType.badResponse:
        final err = e.error;
        if (err is HandshakeException || err is TlsException) return ('tls', 'TLS handshake failed: ${err.toString()}');
        if (err is SocketException) return ('connection', 'خطای اتصال: ${err.message}');
        return ('other', e.message ?? '$err');
    }
  }

  /// UTF-8 text when the content type is textual or the bytes decode cleanly; null for binary.
  static String? decodeText(Uint8List bytes, String? contentType) {
    if (bytes.isEmpty) return '';
    final ct = (contentType ?? '').toLowerCase();
    final textual =
        ct.startsWith('text/') ||
        ct.contains('json') ||
        ct.contains('xml') ||
        ct.contains('javascript') ||
        ct.contains('x-www-form-urlencoded');
    if (!textual &&
        (ct.startsWith('image/') ||
            ct.startsWith('audio/') ||
            ct.startsWith('video/') ||
            ct.contains('octet-stream') ||
            ct.contains('pdf') ||
            ct.contains('zip'))) {
      return null;
    }
    try {
      return utf8.decode(bytes);
    } catch (_) {
      return textual ? utf8.decode(bytes, allowMalformed: true) : null;
    }
  }
}
