import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../core/settings/app_settings.dart';
import '../domain/bridge_message.dart';
import '../domain/http_models.dart';
import '../domain/request_draft.dart';
import '../domain/scope.dart';
import 'repeater_client.dart';
import 'storage_policy.dart';
import 'web_repository.dart';

enum InterceptStatus { pending, forwarded, dropped, edited, timedOut }

/// A fetch/XHR request paused by the interceptor, waiting for the user.
class PendingIntercept {
  PendingIntercept({
    required this.jsId,
    required this.original,
    required this.receivedAt,
    required this.kind,
    this.bodyEditable = true,
    this.bodyNote,
  });
  final String jsId;
  final RequestDraft original;
  final DateTime receivedAt;
  final String kind;
  final bool bodyEditable;
  final String? bodyNote;
  InterceptStatus status = InterceptStatus.pending;
  RequestDraft? edited;
}

/// Unredacted copies of captured requests kept ONLY in memory, for explicit, temporary
/// inspection during an active authorized session. Never written to disk; cleared when
/// the session stops or the app exits. Bounded to [capacity] entries.
class RawVault {
  RawVault({this.capacity = 200});
  final int capacity;
  final _map = <int, RequestDraft>{};

  void put(int requestId, RequestDraft raw) {
    _map[requestId] = raw;
    while (_map.length > capacity) {
      _map.remove(_map.keys.first);
    }
  }

  RequestDraft? get(int requestId) => _map[requestId];
  void clear() => _map.clear();
  int get length => _map.length;
}

/// Bridges the embedded browser and the database: records navigation / fetch / XHR
/// metadata for the active session, enforces scope, runs the interceptor queue.
class WebCaptureController extends ChangeNotifier {
  WebCaptureController(this.repo, {this.onDataChanged});

  final WebRepository repo;
  final VoidCallback? onDataChanged;
  final vault = RawVault();

  AppSettings settings = const AppSettings();
  WebSession? _session;
  WebSession? get session => _session;
  Scope get scope => _session?.scope ?? Scope.empty;
  bool get capturing => _session?.capturing ?? false;

  /// Executes JS in the current page (set by the browser widget).
  Future<void> Function(String js)? runJs;

  // ---- interceptor ------------------------------------------------------------

  bool _interceptEnabled = false;
  bool get interceptEnabled => _interceptEnabled;
  final List<PendingIntercept> queue = [];
  final List<PendingIntercept> recent = [];
  int forwardedCount = 0, droppedCount = 0, editedCount = 0, timedOutCount = 0, outOfScopeIgnored = 0;
  final Map<String, Timer> _timers = {};

  Iterable<PendingIntercept> get pending => queue.where((p) => p.status == InterceptStatus.pending);

  void setSession(WebSession? s) {
    if (s?.id != _session?.id) vault.clear();
    _session = s;
    if (s == null || !s.capturing) setIntercept(false);
    notifyListeners();
  }

  Future<void> setIntercept(bool on) async {
    if (_interceptEnabled == on) return;
    _interceptEnabled = on && capturing;
    if (!_interceptEnabled) {
      for (final p in pending.toList()) {
        _finish(p, InterceptStatus.forwarded, notifyJs: false);
      }
      await _js('window.__nmp && window.__nmp.releaseAll()');
    }
    await pushConfig();
    notifyListeners();
  }

  Future<void> pushConfig() => _js(
    'window.__nmp && window.__nmp.configure(${_jsLiteral({'intercept': _interceptEnabled, 'timeout': settings.interceptTimeoutSec * 1000, 'maxBody': settings.maxBodyBytes})})',
  );

  Future<void> _js(String code) async {
    try {
      await runJs?.call(code);
    } catch (_) {}
  }

  static String _jsLiteral(Object? v) => jsonEncode(v).replaceAll('\u2028', r'\u2028').replaceAll('\u2029', r'\u2029');

  Future<void> forward(PendingIntercept p) async => _finish(p, InterceptStatus.forwarded);
  Future<void> drop(PendingIntercept p) async => _finish(p, InterceptStatus.dropped);

  /// Releases an edited request. Returns an error message if the edit is not allowed.
  Future<String?> forwardEdited(PendingIntercept p, RequestDraft edited) async {
    final u = Uri.tryParse(edited.url);
    if (u == null || !scope.check(u).inScope) return 'آدرس ویرایش‌شده خارج از محدوده مجاز است';
    if (!RequestDraft.methods.contains(edited.method.toUpperCase())) return 'متد نامعتبر است';
    p.edited = edited;
    _finish(p, InterceptStatus.edited);
    return null;
  }

  void _finish(PendingIntercept p, InterceptStatus status, {bool notifyJs = true}) {
    if (p.status != InterceptStatus.pending) return;
    p.status = status;
    _timers.remove(p.jsId)?.cancel();
    switch (status) {
      case InterceptStatus.forwarded:
        forwardedCount++;
      case InterceptStatus.dropped:
        droppedCount++;
      case InterceptStatus.edited:
        editedCount++;
      case InterceptStatus.timedOut:
        timedOutCount++;
      case InterceptStatus.pending:
        break;
    }
    queue.remove(p);
    recent.insert(0, p);
    if (recent.length > 50) recent.removeLast();
    if (notifyJs) {
      final decision = switch (status) {
        InterceptStatus.dropped => {'action': 'drop'},
        InterceptStatus.edited => {
          'action': 'edit',
          'method': p.edited!.method.toUpperCase(),
          'url': p.edited!.url,
          'headers': [
            for (final h in p.edited!.headers) [h.name, h.value],
          ],
          'body': p.edited!.body,
        },
        _ => {'action': 'forward'},
      };
      unawaited(_js('window.__nmp && window.__nmp.resolve(${_jsLiteral(p.jsId)}, ${_jsLiteral(decision)})'));
    }
    notifyListeners();
  }

  // ---- bridge messages ---------------------------------------------------------

  final Map<String, Future<int?>> _jsToDb = {};
  final Set<String> _jsDropped = {};

  /// Handles one message from the NMPBridge JavaScript channel.
  Future<void> handleBridgeMessage(String raw, {String? currentPageUrl}) async {
    final m = BridgeMessage.parse(raw);
    if (m == null) return;
    // Ignore messages from pages that are not in scope (the channel exists on every page).
    final page = m.pageUrl ?? currentPageUrl;
    final pageInScope = page != null && scope.check(Uri.tryParse(page)).inScope;
    switch (m.type) {
      case BridgeType.ready:
        await pushConfig();
      case BridgeType.intercept:
        final reqUri = Uri.tryParse(m.url ?? '');
        if (!_interceptEnabled || !pageInScope || !scope.check(reqUri).inScope) {
          outOfScopeIgnored += pageInScope ? 1 : 0;
          await _js('window.__nmp && window.__nmp.resolve(${_jsLiteral(m.id)}, {"action":"forward"})');
          return;
        }
        final p = PendingIntercept(
          jsId: m.id,
          original: RequestDraft(method: m.method ?? 'GET', url: m.url!, headers: m.headers, body: m.body),
          receivedAt: DateTime.now(),
          kind: m.kind ?? 'fetch',
          bodyEditable: m.bodyText,
          bodyNote: m.bodyNote,
        );
        queue.add(p);
        // Dart-side mirror of the JS safety timeout.
        _timers[m.id] = Timer(
          Duration(seconds: settings.interceptTimeoutSec),
          () => _finish(p, InterceptStatus.timedOut, notifyJs: false),
        );
        notifyListeners();
      case BridgeType.request:
        if (!capturing || !pageInScope || m.url == null) return;
        final decision = scope.check(Uri.tryParse(m.url!));
        final interceptAction = m.edited
            ? 'edited'
            : (m.interceptReason == 'timeout'
                  ? 'timeout-forwarded'
                  : (_interceptEnabled && decision.inScope ? 'forwarded' : null));
        final rec = WebRequestRecord.build(
          sessionId: _session!.id,
          sourceType: m.kind == 'xhr' ? SourceType.xhr : SourceType.fetch,
          method: m.method ?? 'GET',
          url: m.url!,
          headers: m.headers,
          body: m.body ?? (m.bodyNote == null ? null : '[${m.bodyNote}]'),
          resourceType: m.kind,
          scope: decision,
          interceptAction: interceptAction,
          wasModified: m.edited,
        );
        _jsToDb[m.id] = _store(rec);
      case BridgeType.dropped:
        _jsDropped.add(m.id);
        if (!capturing || !pageInScope) return;
        final id = await _jsToDb[m.id];
        if (id != null) await repo.setInterceptAction(id, 'dropped');
      case BridgeType.response:
      case BridgeType.error:
        final f = _jsToDb.remove(m.id);
        if (f == null) return;
        final id = await f;
        if (id == null) return;
        await _storeResponse(
          WebResponseRecord(
            requestId: id,
            statusCode: m.status,
            statusMessage: m.statusText,
            headers: m.responseHeaders,
            contentType: HeaderCodec.get(m.responseHeaders, 'content-type'),
            body: m.responseBody,
            bodyTruncated: m.truncated,
            size: m.size,
            durationMs: m.durationMs,
            error: m.type == BridgeType.error ? m.error : null,
            receivedAt: DateTime.now(),
          ),
        );
    }
  }

  Future<int?> _store(WebRequestRecord raw) async {
    if (!capturing) return null;
    final stored = StoragePolicy(settings).request(raw);
    final id = await repo.insertRequest(stored);
    if (raw.inScope && stored.redacted) vault.put(id, RequestDraft.fromRecord(raw));
    onDataChanged?.call();
    return id;
  }

  Future<void> _storeResponse(WebResponseRecord raw) async {
    await repo.insertResponse(StoragePolicy(settings).response(raw));
    onDataChanged?.call();
  }

  // ---- WebView navigation observations ----------------------------------------------

  Future<void> recordNavigation(String url, {required bool mainFrame}) async {
    if (!capturing) return;
    final d = scope.check(Uri.tryParse(url));
    await _store(
      WebRequestRecord.build(
        sessionId: _session!.id,
        sourceType: SourceType.navigation,
        method: 'GET',
        url: url,
        resourceType: mainFrame ? 'document' : 'subframe',
        scope: d,
      ),
    );
  }

  /// HTTP error responses (4xx/5xx) the WebView reports for any resource, with headers.
  Future<void> recordHttpError(String url, int status, Map<String, String> headers) async {
    if (!capturing) return;
    final d = scope.check(Uri.tryParse(url));
    final id = await _store(
      WebRequestRecord.build(
        sessionId: _session!.id,
        sourceType: SourceType.resourceError,
        method: 'GET',
        url: url,
        resourceType: 'resource',
        scope: d,
      ),
    );
    if (id == null || !d.inScope) return;
    final h = [for (final e in headers.entries) HttpHeader(e.key, e.value)];
    await _storeResponse(
      WebResponseRecord(
        requestId: id,
        statusCode: status,
        headers: h,
        contentType: HeaderCodec.get(h, 'content-type'),
        receivedAt: DateTime.now(),
      ),
    );
  }

  /// Load failures, including TLS errors (which are never bypassed).
  Future<void> recordResourceError(String? url, String description, String? type) async {
    if (!capturing || url == null) return;
    final d = scope.check(Uri.tryParse(url));
    final id = await _store(
      WebRequestRecord.build(
        sessionId: _session!.id,
        sourceType: SourceType.resourceError,
        method: 'GET',
        url: url,
        resourceType: type ?? 'error',
        scope: d,
      ),
    );
    if (id == null || !d.inScope) return;
    await _storeResponse(WebResponseRecord(requestId: id, error: '$type: $description', receivedAt: DateTime.now()));
  }

  // ---- repeater persistence ----------------------------------------------------------

  /// Stores one replay as its own record (request + response), linked to its parent.
  Future<int?> storeReplay(
    RequestDraft sent,
    RepeaterResult r, {
    int? parentRequestId,
    List<HttpHeader>? sentHeaders,
  }) async {
    if (_session == null) return null;
    final decision = scope.check(Uri.tryParse(sent.url));
    final raw = WebRequestRecord.build(
      sessionId: _session!.id,
      parentRequestId: parentRequestId,
      sourceType: SourceType.repeater,
      method: sent.method,
      url: sent.url,
      headers: sentHeaders ?? sent.headers,
      body: sent.body,
      scope: decision,
      wasModified: parentRequestId != null,
      httpVersion: 'HTTP/1.1',
    );
    final stored = StoragePolicy(settings).request(raw);
    final id = await repo.insertRequest(stored);
    if (stored.redacted) vault.put(id, RequestDraft.fromRecord(raw));
    await repo.insertResponse(
      StoragePolicy(settings).response(
        WebResponseRecord(
          requestId: id,
          statusCode: r.statusCode,
          statusMessage: r.statusMessage,
          headers: r.headers,
          contentType: r.contentType,
          body: r.text ?? (r.bytes == null ? null : '[binary ${r.size} bytes]'),
          size: r.size,
          durationMs: r.duration.inMilliseconds,
          error: r.error,
          receivedAt: DateTime.now(),
        ),
      ),
    );
    onDataChanged?.call();
    return id;
  }

  @override
  void dispose() {
    for (final t in _timers.values) {
      t.cancel();
    }
    vault.clear();
    super.dispose();
  }
}
