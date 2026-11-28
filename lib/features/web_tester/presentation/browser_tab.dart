import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../data/instrumentation_script.dart';
import '../data/web_capture_controller.dart';

/// Embedded browser (Android System WebView). Observes navigation through
/// NavigationDelegate and, on IN-SCOPE pages only, injects the fetch/XHR
/// instrumentation script. TLS errors are always cancelled, never bypassed.
class BrowserTab extends ConsumerStatefulWidget {
  const BrowserTab({super.key, required this.capture});
  final WebCaptureController capture;

  @override
  ConsumerState<BrowserTab> createState() => _BrowserTabState();
}

class _BrowserTabState extends ConsumerState<BrowserTab> with AutomaticKeepAliveClientMixin {
  late final WebViewController _c;
  final _urlCtl = TextEditingController();
  final _navHistory = <(String, DateTime)>[];
  String _url = '';
  int _progress = 100;
  bool _canBack = false, _canFwd = false;
  String? _tlsError;
  bool _instrumented = false;

  WebCaptureController get cap => widget.capture;

  @override
  bool get wantKeepAlive => true;

  @override
  void initState() {
    super.initState();
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..addJavaScriptChannel(
        'NMPBridge',
        onMessageReceived: (m) => cap.handleBridgeMessage(m.message, currentPageUrl: _url),
      )
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) {
            final u = Uri.tryParse(req.url);
            final scheme = u?.scheme ?? '';
            if (!{'http', 'https', 'about', 'data', 'blob'}.contains(scheme)) {
              if (mounted) showSnack(context, 'باز کردن آدرس با طرح «$scheme» در مرورگر داخلی مجاز نیست', error: true);
              return NavigationDecision.prevent;
            }
            if (scheme == 'http' || scheme == 'https') cap.recordNavigation(req.url, mainFrame: req.isMainFrame);
            return NavigationDecision.navigate;
          },
          onPageStarted: (url) {
            _setUrl(url);
            _tlsError = null;
            _inject(url);
          },
          onPageFinished: (url) async {
            _setUrl(url);
            await _inject(url);
            await _refreshNav();
          },
          onProgress: (p) => mounted ? setState(() => _progress = p) : null,
          onUrlChange: (c) {
            if (c.url != null) _setUrl(c.url!);
          },
          onHttpError: (e) {
            final uri = e.request?.uri ?? e.response?.uri;
            if (uri != null && e.response != null) {
              cap.recordHttpError(uri.toString(), e.response!.statusCode, e.response!.headers);
            }
          },
          onWebResourceError: (e) {
            cap.recordResourceError(e.url, e.description, e.errorType?.name);
            if (e.errorType == WebResourceErrorType.failedSslHandshake && (e.isForMainFrame ?? true) && mounted) {
              setState(() => _tlsError = e.description);
            }
          },
          onSslAuthError: (err) async {
            // Never proceed past an invalid certificate.
            await err.cancel();
            cap.recordResourceError(_url, 'TLS certificate error (cancelled, not bypassed)', 'tls');
            if (mounted) setState(() => _tlsError = 'گواهی TLS نامعتبر است؛ اتصال لغو شد (دور زدن پشتیبانی نمی‌شود).');
          },
        ),
      );
    cap.runJs = _c.runJavaScript;
    cap.addListener(_onCaptureChanged);
    final home = _homeUrl();
    if (home != null) _load(home);
  }

  /// Session/scope/interceptor changed: refresh indicators and (re)instrument the page.
  void _onCaptureChanged() {
    if (!mounted) return;
    setState(() {});
    if (_url.isNotEmpty && !_instrumented && cap.capturing) _inject(_url);
  }

  @override
  void dispose() {
    cap.removeListener(_onCaptureChanged);
    if (cap.runJs == _c.runJavaScript) cap.runJs = null;
    _urlCtl.dispose();
    super.dispose();
  }

  String? _homeUrl() {
    final h = ref.read(effectiveSettingsProvider).homeUrl;
    if (h.isNotEmpty) return h;
    final r = cap.scope.rules.firstOrNull;
    if (r == null) return null;
    return '${r.scheme ?? 'https'}://${r.host}${r.port != null ? ':${r.port}' : ''}/';
  }

  void _setUrl(String url) {
    if (!mounted) return;
    final changed = url != _url;
    setState(() => _url = url);
    if (changed) {
      _urlCtl.text = url;
      if (_navHistory.isEmpty || _navHistory.last.$1 != url) _navHistory.add((url, DateTime.now()));
      if (_navHistory.length > 200) _navHistory.removeAt(0);
    }
  }

  Future<void> _inject(String url) async {
    final inScope = cap.scope.check(Uri.tryParse(url)).inScope;
    if (!inScope || !cap.capturing) {
      if (mounted) setState(() => _instrumented = false);
      return;
    }
    try {
      await _c.runJavaScript(instrumentationScript);
      await cap.pushConfig();
      if (mounted) setState(() => _instrumented = true);
    } catch (_) {
      if (mounted) setState(() => _instrumented = false);
    }
  }

  Future<void> _refreshNav() async {
    final b = await _c.canGoBack(), f = await _c.canGoForward();
    if (mounted) {
      setState(() {
        _canBack = b;
        _canFwd = f;
      });
    }
  }

  void _load(String input) {
    var s = input.trim();
    if (s.isEmpty) return;
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    if (u == null || (u.scheme != 'http' && u.scheme != 'https') || u.host.isEmpty) {
      showSnack(context, 'آدرس نامعتبر است', error: true);
      return;
    }
    _c.loadRequest(u);
  }

  Future<void> _clearData() async {
    if (!await confirmDialog(
      context,
      title: 'پاک کردن داده‌های مرورگر',
      message: 'کوکی‌ها، کش و localStorage مرورگر داخلی پاک می‌شود.',
      confirm: 'پاک کن',
    )) {
      return;
    }
    await WebViewCookieManager().clearCookies();
    await _c.clearCache();
    await _c.clearLocalStorage();
    if (mounted) showSnack(context, 'داده‌های مرورگر پاک شد');
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final uri = Uri.tryParse(_url);
    final isWeb = uri != null && (uri.scheme == 'http' || uri.scheme == 'https');
    final https = uri?.scheme == 'https';
    final scope = cap.scope.check(uri);
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 6, 8, 4),
          child: Row(
            children: [
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'عقب',
                onPressed: _canBack ? () => _c.goBack() : null,
                icon: const Icon(Icons.arrow_back),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'جلو',
                onPressed: _canFwd ? () => _c.goForward() : null,
                icon: const Icon(Icons.arrow_forward),
              ),
              Expanded(
                child: TextField(
                  controller: _urlCtl,
                  textDirection: TextDirection.ltr,
                  keyboardType: TextInputType.url,
                  style: AppTheme.mono,
                  textInputAction: TextInputAction.go,
                  onSubmitted: _load,
                  decoration: InputDecoration(
                    hintText: 'https://example.com',
                    prefixIcon: Icon(
                      !isWeb ? Icons.public : (https ? Icons.lock : Icons.lock_open),
                      size: 18,
                      color: !isWeb ? AppColors.muted : (https ? AppColors.success : AppColors.danger),
                    ),
                  ),
                ),
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: _progress < 100 ? 'توقف' : 'بارگذاری مجدد',
                onPressed: () => _progress < 100 ? _c.runJavaScript('window.stop()') : _c.reload(),
                icon: Icon(_progress < 100 ? Icons.close : Icons.refresh),
              ),
              PopupMenuButton<String>(
                onSelected: (v) {
                  switch (v) {
                    case 'home':
                      final h = _homeUrl();
                      if (h != null) _load(h);
                    case 'history':
                      _showHistory();
                    case 'clear':
                      _clearData();
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'home', child: Text('خانه')),
                  PopupMenuItem(value: 'history', child: Text('تاریخچه ناوبری')),
                  PopupMenuItem(value: 'clear', child: Text('پاک کردن داده‌های مرورگر')),
                ],
              ),
            ],
          ),
        ),
        if (_progress < 100) LinearProgressIndicator(value: _progress / 100, minHeight: 2),
        if (isWeb)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                MonoText(uri.host, selectable: false, maxLines: 1, style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(width: 8),
                if (scope.inScope)
                  const Pill('در محدوده', color: AppColors.success, icon: Icons.verified)
                else
                  const Pill('خارج از محدوده', color: AppColors.warning, icon: Icons.block),
                const SizedBox(width: 6),
                if (_instrumented) const Pill('fetch/XHR ابزارگذاری شد', color: AppColors.cyan),
                if (cap.interceptEnabled) ...[
                  const SizedBox(width: 6),
                  const Pill('اینترسپتور روشن', color: AppColors.danger),
                ],
              ],
            ),
          ),
        if (isWeb && !scope.inScope)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Banner2(
              color: AppColors.warning,
              icon: Icons.gpp_maybe_outlined,
              text: cap.session == null
                  ? 'هیچ جلسه آزمونی فعال نیست؛ ترافیک ثبت نمی‌شود. از تب «جلسات» یک جلسه با دامنه‌های مجاز بسازید.'
                  : 'این سایت در محدوده مجاز جلسه نیست. فقط مبدأ آن (بدون مسیر، هدر یا بدنه) ثبت می‌شود و رهگیری/بازپخش غیرفعال است.',
            ),
          ),
        if (_tlsError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            child: Banner2(color: AppColors.danger, icon: Icons.https, text: 'خطای TLS: $_tlsError'),
          ),
        Expanded(
          child: _url.isEmpty
              ? const EmptyState(
                  icon: Icons.travel_explore,
                  title: 'مرورگر آزمون',
                  message: 'آدرس سایتی را وارد کنید که مالک آن هستید یا مجوز آزمون آن را دارید.\nبرای ثبت ترافیک، دامنه را در جلسه آزمون به محدوده مجاز اضافه کنید.',
                )
              : WebViewWidget(controller: _c),
        ),
      ],
    );
  }

  void _showHistory() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: _navHistory.isEmpty
            ? const Padding(padding: EdgeInsets.all(24), child: Text('تاریخچه‌ای وجود ندارد'))
            : ListView(
                children: [
                  for (final (u, t) in _navHistory.reversed)
                    ListTile(
                      title: MonoText(u, selectable: false, maxLines: 2),
                      subtitle: Text(Fmt.time(t)),
                      onTap: () {
                        Navigator.pop(ctx);
                        _load(u);
                      },
                    ),
                ],
              ),
      ),
    );
  }
}
