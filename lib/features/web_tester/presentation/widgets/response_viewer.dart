import 'dart:convert';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fmt.dart';
import '../../../../core/widgets/common.dart';
import '../../domain/http_models.dart';
import '../../domain/request_draft.dart';
import 'code_view.dart';
import 'json_tree.dart';

/// Everything the response viewer needs (from a stored record or a live repeater result).
class ResponseView {
  const ResponseView({
    this.statusCode,
    this.statusMessage,
    this.durationMs,
    this.size,
    this.contentType,
    this.headers = const [],
    this.body,
    this.bytes,
    this.error,
    this.truncated = false,
  });

  factory ResponseView.fromRecord(WebResponseRecord r) => ResponseView(
    statusCode: r.statusCode,
    statusMessage: r.statusMessage,
    durationMs: r.durationMs,
    size: r.size,
    contentType: r.contentType ?? HeaderCodec.get(r.headers, 'content-type'),
    headers: r.headers,
    body: r.body,
    error: r.error,
    truncated: r.bodyTruncated,
  );

  final int? statusCode;
  final String? statusMessage;
  final int? durationMs;
  final int? size;
  final String? contentType;
  final List<HttpHeader> headers;
  final String? body;
  final Uint8List? bytes;
  final String? error;
  final bool truncated;
}

enum _Tab { pretty, raw, headers, json, html, preview }

const _labels = {
  _Tab.pretty: 'Pretty',
  _Tab.raw: 'Raw',
  _Tab.headers: 'هدرها',
  _Tab.json: 'JSON',
  _Tab.html: 'HTML',
  _Tab.preview: 'پیش‌نمایش',
};

/// Response viewer. Returned HTML is shown as escaped source text and is never executed in
/// the app's trusted UI; the optional HTML preview runs in a separate WebView with
/// JavaScript disabled and every navigation blocked, and only for in-scope responses.
class ResponseViewer extends StatefulWidget {
  const ResponseViewer({super.key, required this.response, this.allowPreview = false});
  final ResponseView response;
  final bool allowPreview;

  @override
  State<ResponseViewer> createState() => _ResponseViewerState();
}

class _ResponseViewerState extends State<ResponseViewer> {
  _Tab _tab = _Tab.pretty;

  @override
  Widget build(BuildContext context) {
    final r = widget.response;
    final ct = (r.contentType ?? '').toLowerCase();
    Object? json;
    var isJson = false;
    if ((r.body ?? '').isNotEmpty &&
        (ct.contains('json') || r.body!.trimLeft().startsWith('{') || r.body!.trimLeft().startsWith('['))) {
      try {
        json = jsonDecode(r.body!);
        isJson = true;
      } catch (_) {}
    }
    final isHtml = ct.contains('html') || (r.body ?? '').trimLeft().toLowerCase().startsWith('<!doctype html');
    final isImage = ct.startsWith('image/') && r.bytes != null && !ct.contains('svg');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            StatusPill(r.statusCode),
            if (r.statusMessage != null) Text(r.statusMessage!, textDirection: TextDirection.ltr),
            Pill(Fmt.ms(r.durationMs), color: AppColors.muted),
            Pill(Fmt.bytes(r.size ?? r.bytes?.length ?? r.body?.length), color: AppColors.muted),
            if (r.contentType != null) Pill(r.contentType!.split(';').first, color: AppColors.blue, mono: true),
            if (r.truncated) const Pill('بدنه کوتاه شده', color: AppColors.warning),
          ],
        ),
        if (r.error != null) ...[
          const SizedBox(height: 8),
          Banner2(text: r.error!, color: AppColors.danger, icon: Icons.error_outline),
        ],
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final t in _Tab.values)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: ChoiceChip(
                    label: Text(_labels[t]!),
                    selected: _tab == t,
                    onSelected: (_) => setState(() => _tab = t),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        switch (_tab) {
          _Tab.pretty =>
            r.body == null || r.body!.isEmpty
                ? _empty(r)
                : isJson
                ? CodeBlock(const JsonEncoder.withIndent('  ').convert(json), json: true)
                : CodeBlock(r.body!),
          _Tab.raw => CodeBlock(_raw(r)),
          _Tab.headers => HeadersTable(r.headers),
          _Tab.json =>
            isJson
                ? JsonTreeView(data: json)
                : const Text('بدنه JSON معتبر نیست.', style: TextStyle(color: AppColors.muted)),
          _Tab.html =>
            isHtml ? CodeBlock(r.body ?? '') : const Text('پاسخ HTML نیست.', style: TextStyle(color: AppColors.muted)),
          _Tab.preview => _preview(context, r, isImage, isHtml),
        },
        if (_tab == _Tab.pretty || _tab == _Tab.raw)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('کپی بدنه'),
              onPressed: () => copyToClipboard(
                context,
                isJson && _tab == _Tab.pretty ? (RequestDraft.prettyJson(r.body) ?? r.body ?? '') : (r.body ?? ''),
              ),
            ),
          ),
      ],
    );
  }

  Widget _empty(ResponseView r) => Text(
    r.body == null ? 'بدنه ذخیره نشده یا در دسترس نیست (تنظیمات ذخیره‌سازی یا محدودیت مرورگر).' : 'بدنه خالی است.',
    style: const TextStyle(color: AppColors.muted),
  );

  static String _raw(ResponseView r) {
    final b = StringBuffer('HTTP ${r.statusCode ?? '-'} ${r.statusMessage ?? ''}\n');
    for (final h in r.headers) {
      b.writeln('${h.name}: ${h.value}');
    }
    b
      ..writeln()
      ..write(r.body ?? '');
    return b.toString();
  }

  Widget _preview(BuildContext context, ResponseView r, bool isImage, bool isHtml) {
    if (isImage) {
      return ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Image.memory(
          r.bytes!,
          fit: BoxFit.contain,
          errorBuilder: (_, _, _) => const Text('تصویر قابل نمایش نیست'),
        ),
      );
    }
    if (isHtml && (r.body?.isNotEmpty ?? false)) {
      if (!widget.allowPreview) {
        return const Text(
          'پیش‌نمایش HTML فقط برای پاسخ‌های داخل محدوده مجاز فعال است.',
          style: TextStyle(color: AppColors.muted),
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Banner2(
            color: AppColors.cyan,
            text: 'پیش‌نمایش در یک WebView جداگانه با جاوااسکریپت خاموش و ناوبری مسدود اجرا می‌شود.',
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.visibility_outlined),
            label: const Text('نمایش پیش‌نمایش ایزوله'),
            onPressed: () =>
                Navigator.push(context, MaterialPageRoute(builder: (_) => IsolatedHtmlPreview(html: r.body!))),
          ),
        ],
      );
    }
    if ((r.body ?? '').isNotEmpty) return CodeBlock(r.body!);
    return const Text('پیش‌نمایشی برای این نوع محتوا پشتیبانی نمی‌شود.', style: TextStyle(color: AppColors.muted));
  }
}

/// Renders untrusted HTML with JavaScript disabled and all navigation (including
/// sub-resource-triggered navigations) prevented. Network sub-resources such as images
/// may still be fetched by the WebView engine.
class IsolatedHtmlPreview extends StatefulWidget {
  const IsolatedHtmlPreview({super.key, required this.html});
  final String html;
  @override
  State<IsolatedHtmlPreview> createState() => _IsolatedHtmlPreviewState();
}

class _IsolatedHtmlPreviewState extends State<IsolatedHtmlPreview> {
  late final WebViewController _c;

  @override
  void initState() {
    super.initState();
    var loaded = false;
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled)
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: (req) {
            if (!loaded) {
              loaded = true;
              return NavigationDecision.navigate; // the initial loadHtmlString document
            }
            return NavigationDecision.prevent;
          },
        ),
      )
      ..loadHtmlString(widget.html);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('پیش‌نمایش ایزوله (بدون JS)')),
    body: WebViewWidget(controller: _c),
  );
}
