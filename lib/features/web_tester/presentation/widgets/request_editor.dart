import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/fmt.dart';
import '../../../../core/widgets/common.dart';
import '../../domain/http_models.dart';
import '../../domain/request_draft.dart';
import 'code_view.dart';

/// Full request editor: request line, headers (add/edit/delete/duplicate/search),
/// query parameters (with URL encode/decode), and body editors for JSON, text and
/// x-www-form-urlencoded. Nothing is modified silently: a banner lists every
/// difference from the original request.
class RequestEditor extends StatefulWidget {
  const RequestEditor({
    super.key,
    required this.draft,
    required this.original,
    required this.onChanged,
    this.bodyEditable = true,
    this.bodyNote,
  });
  final RequestDraft draft;
  final RequestDraft original;
  final ValueChanged<RequestDraft> onChanged;
  final bool bodyEditable;
  final String? bodyNote;

  @override
  State<RequestEditor> createState() => _RequestEditorState();
}

class _RequestEditorState extends State<RequestEditor> {
  late final TextEditingController _url = TextEditingController(text: widget.draft.url);
  late final TextEditingController _body = TextEditingController(text: widget.draft.body ?? '');
  String _headerQuery = '';
  bool _jsonFormatted = false;
  late BodyKind _kind = widget.draft.bodyKind == BodyKind.none ? BodyKind.text : widget.draft.bodyKind;

  RequestDraft get d => widget.draft;

  @override
  void didUpdateWidget(RequestEditor old) {
    super.didUpdateWidget(old);
    if (_url.text != d.url) _url.text = d.url;
    if (_body.text != (d.body ?? '')) _body.text = d.body ?? '';
  }

  @override
  void dispose() {
    _url.dispose();
    _body.dispose();
    super.dispose();
  }

  void _emit(RequestDraft n) => widget.onChanged(n);

  Future<HttpHeader?> _editHeader([HttpHeader? h]) async {
    final n = TextEditingController(text: h?.name), v = TextEditingController(text: h?.value);
    final r = await showDialog<HttpHeader>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(h == null ? 'افزودن هدر' : 'ویرایش هدر'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: n,
              textDirection: TextDirection.ltr,
              style: AppTheme.mono,
              decoration: const InputDecoration(labelText: 'نام'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: v,
              textDirection: TextDirection.ltr,
              style: AppTheme.mono,
              maxLines: 4,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'مقدار'),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          FilledButton(
            onPressed: () => n.text.trim().isEmpty ? null : Navigator.pop(ctx, HttpHeader(n.text.trim(), v.text)),
            child: const Text('ذخیره'),
          ),
        ],
      ),
    );
    return r;
  }

  Future<QueryParam?> _editParam([QueryParam? p]) async {
    final k = TextEditingController(text: p?.key), v = TextEditingController(text: p?.value);
    return showDialog<QueryParam>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p == null ? 'افزودن پارامتر' : 'ویرایش پارامتر'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'مقادیر به شکل خام (URL-encoded) نگه داشته می‌شوند.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: k,
              textDirection: TextDirection.ltr,
              style: AppTheme.mono,
              decoration: const InputDecoration(labelText: 'کلید'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: v,
              textDirection: TextDirection.ltr,
              style: AppTheme.mono,
              maxLines: 3,
              minLines: 1,
              decoration: const InputDecoration(labelText: 'مقدار'),
            ),
            Row(
              children: [
                TextButton(
                  onPressed: () => v.text = RequestDraft.encodeComponent(v.text),
                  child: const Text('URL encode'),
                ),
                TextButton(
                  onPressed: () => v.text = RequestDraft.decodeComponent(v.text),
                  child: const Text('URL decode'),
                ),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, QueryParam(k.text, v.text)), child: const Text('ذخیره')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final diffs = d.diff(widget.original);
    final headerIdx = _headerQuery.isEmpty ? List.generate(d.headers.length, (i) => i) : d.searchHeaders(_headerQuery);
    final params = d.queryParams;
    final jsonError =
        _kind == BodyKind.json && (d.body?.isNotEmpty ?? false) && RequestDraft.prettyJson(d.body) == null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (diffs.isNotEmpty) ...[
          Banner2(
            color: AppColors.warning,
            icon: Icons.edit_note,
            text: 'این درخواست با نسخه اصلی تفاوت دارد:\n• ${diffs.join('\n• ')}',
            action: TextButton(onPressed: () => _emit(widget.original), child: const Text('بازگردانی')),
          ),
          const SizedBox(height: 10),
        ],
        // ---- request line ----
        _title(context, 'خط درخواست'),
        Row(
          children: [
            DropdownButton<String>(
              value: RequestDraft.methods.contains(d.method.toUpperCase()) ? d.method.toUpperCase() : null,
              hint: Text(d.method),
              items: [
                for (final m in RequestDraft.methods)
                  DropdownMenuItem(
                    value: m,
                    child: Text(
                      m,
                      style: AppTheme.mono.copyWith(color: AppColors.method(m), fontWeight: FontWeight.w700),
                    ),
                  ),
              ],
              onChanged: (m) => _emit(d.copyWith(method: m)),
            ),
            const SizedBox(width: 8),
            if (d.httpVersion != null) Pill(d.httpVersion!, color: AppColors.muted, mono: true),
          ],
        ),
        TextField(
          controller: _url,
          textDirection: TextDirection.ltr,
          style: AppTheme.mono,
          maxLines: 3,
          minLines: 1,
          decoration: const InputDecoration(labelText: 'URL'),
          onChanged: (v) => _emit(d.copyWith(url: v)),
        ),
        const SizedBox(height: 14),
        // ---- headers ----
        Row(
          children: [
            Expanded(child: _title(context, 'هدرها (${Fmt.fa(d.headers.length)})')),
            IconButton(
              tooltip: 'افزودن هدر',
              icon: const Icon(Icons.add),
              onPressed: () async {
                final h = await _editHeader();
                if (h != null) _emit(d.addHeader(h.name, h.value));
              },
            ),
          ],
        ),
        if (d.headers.length > 4)
          TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جستجو در هدرها'),
            onChanged: (v) => setState(() => _headerQuery = v.trim()),
          ),
        for (final i in headerIdx)
          Directionality(
            textDirection: TextDirection.ltr,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(
                d.headers[i].name,
                style: AppTheme.mono.copyWith(color: AppColors.cyan, fontWeight: FontWeight.w700),
              ),
              subtitle: Text(d.headers[i].value, style: AppTheme.mono, maxLines: 3, overflow: TextOverflow.ellipsis),
              onTap: () async {
                final h = await _editHeader(d.headers[i]);
                if (h != null) _emit(d.updateHeader(i, name: h.name, value: h.value));
              },
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'تکثیر',
                    icon: const Icon(Icons.copy_all, size: 18),
                    onPressed: () => _emit(d.duplicateHeader(i)),
                  ),
                  IconButton(
                    tooltip: 'حذف',
                    icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                    onPressed: () => _emit(d.removeHeader(i)),
                  ),
                ],
              ),
            ),
          ),
        const SizedBox(height: 10),
        // ---- query ----
        Row(
          children: [
            Expanded(child: _title(context, 'پارامترهای Query (${Fmt.fa(params.length)})')),
            IconButton(
              tooltip: 'افزودن پارامتر',
              icon: const Icon(Icons.add),
              onPressed: () async {
                final p = await _editParam();
                if (p != null) _emit(d.withQueryParams([...params, p]));
              },
            ),
          ],
        ),
        for (var i = 0; i < params.length; i++)
          Directionality(
            textDirection: TextDirection.ltr,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(params[i].key, style: AppTheme.mono.copyWith(color: AppColors.cyan)),
              subtitle: Text(
                '${params[i].value}\n↳ ${RequestDraft.decodeComponent(params[i].value)}',
                style: AppTheme.mono,
                maxLines: 4,
              ),
              onTap: () async {
                final p = await _editParam(params[i]);
                if (p != null) _emit(d.withQueryParams([...params]..[i] = p));
              },
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                onPressed: () => _emit(d.withQueryParams([...params]..removeAt(i))),
              ),
            ),
          ),
        const SizedBox(height: 10),
        // ---- body ----
        _title(context, 'بدنه'),
        if (!widget.bodyEditable)
          Banner2(
            text: 'بدنه این درخواست متنی نیست (${widget.bodyNote ?? 'باینری'}) و بدون تغییر ارسال می‌شود.',
            color: AppColors.muted,
          )
        else ...[
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final k in [BodyKind.json, BodyKind.form, BodyKind.text, BodyKind.raw])
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 6),
                    child: ChoiceChip(
                      label: Text(k.label),
                      selected: _kind == k,
                      onSelected: (_) => setState(() => _kind = k),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          if (_kind == BodyKind.form)
            _FormEditor(
              body: d.body,
              onChanged: (b) => _emit(d.copyWith(body: b)),
            )
          else ...[
            if (_kind == BodyKind.json)
              Row(
                children: [
                  TextButton(
                    onPressed: () {
                      final p = RequestDraft.prettyJson(d.body);
                      if (p != null) _emit(d.copyWith(body: p));
                    },
                    child: const Text('قالب‌بندی'),
                  ),
                  TextButton(
                    onPressed: () {
                      final m = RequestDraft.minifyJson(d.body);
                      if (m != null) _emit(d.copyWith(body: m));
                    },
                    child: const Text('فشرده'),
                  ),
                  const Spacer(),
                  const Text('نمایش رنگی'),
                  Switch(value: _jsonFormatted, onChanged: (v) => setState(() => _jsonFormatted = v)),
                ],
              ),
            if (_kind == BodyKind.json && _jsonFormatted && !jsonError)
              CodeBlock(RequestDraft.prettyJson(d.body) ?? '', json: true)
            else
              TextField(
                controller: _body,
                textDirection: TextDirection.ltr,
                style: AppTheme.mono,
                maxLines: 14,
                minLines: 4,
                decoration: InputDecoration(
                  errorText: jsonError ? 'JSON نامعتبر است' : null,
                  hintText: _kind == BodyKind.json ? '{"key": "value"}' : null,
                ),
                onChanged: (v) => _emit(v.isEmpty ? d.copyWith(clearBody: true) : d.copyWith(body: v)),
              ),
          ],
          if (_kind == BodyKind.json && d.contentType == null && (d.body?.isNotEmpty ?? false))
            TextButton.icon(
              icon: const Icon(Icons.add, size: 16),
              label: const Text('افزودن Content-Type: application/json'),
              onPressed: () => _emit(d.setHeader('Content-Type', 'application/json')),
            ),
        ],
      ],
    );
  }

  Widget _title(BuildContext context, String t) => Padding(
    padding: const EdgeInsets.only(bottom: 4),
    child: Text(t, style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
  );
}

class _FormEditor extends StatelessWidget {
  const _FormEditor({required this.body, required this.onChanged});
  final String? body;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final fields = RequestDraft.parseForm(body);
    Future<(String, String)?> edit([(String, String)? f]) {
      final k = TextEditingController(text: f?.$1), v = TextEditingController(text: f?.$2);
      return showDialog<(String, String)>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('فیلد فرم'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: k,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'نام'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: v,
                textDirection: TextDirection.ltr,
                decoration: const InputDecoration(labelText: 'مقدار (بدون encode)'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
            FilledButton(onPressed: () => Navigator.pop(ctx, (k.text, v.text)), child: const Text('ذخیره')),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < fields.length; i++)
          Directionality(
            textDirection: TextDirection.ltr,
            child: ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(fields[i].$1, style: AppTheme.mono.copyWith(color: AppColors.cyan)),
              subtitle: Text(fields[i].$2, style: AppTheme.mono),
              onTap: () async {
                final f = await edit(fields[i]);
                if (f != null) onChanged(RequestDraft.encodeForm([...fields]..[i] = f));
              },
              trailing: IconButton(
                icon: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                onPressed: () => onChanged(RequestDraft.encodeForm([...fields]..removeAt(i))),
              ),
            ),
          ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('افزودن فیلد'),
            onPressed: () async {
              final f = await edit();
              if (f != null) onChanged(RequestDraft.encodeForm([...fields, f]));
            },
          ),
        ),
        Text(
          'خام: ${body ?? ''}',
          textDirection: TextDirection.ltr,
          style: AppTheme.mono.copyWith(fontSize: 11, color: AppColors.muted),
        ),
      ],
    );
  }
}

/// Shared helper for JSON-ish display of a request.
String requestToRaw(RequestDraft d) {
  final u = Uri.tryParse(d.url);
  final b = StringBuffer(
    '${d.method} ${u == null ? d.url : (u.hasQuery ? '${u.path}?${u.query}' : (u.path.isEmpty ? '/' : u.path))} ${d.httpVersion ?? ''}\n',
  );
  if (u != null && HeaderCodec.get(d.headers, 'host') == null) {
    b.writeln('Host: ${u.host}${u.hasPort ? ':${u.port}' : ''}');
  }
  for (final h in d.headers) {
    b.writeln('${h.name}: ${h.value}');
  }
  b.writeln();
  if (d.body != null) b.write(RequestDraft.prettyJson(d.body) ?? d.body);
  return b.toString();
}

String encodeHeadersJson(List<HttpHeader> h) => jsonEncode([
  for (final x in h) [x.name, x.value],
]);
