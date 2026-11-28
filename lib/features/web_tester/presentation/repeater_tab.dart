import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../data/repeater_client.dart';
import '../data/web_capture_controller.dart';
import '../domain/http_models.dart';
import '../domain/request_draft.dart';
import 'compare_screen.dart';
import 'request_detail_screen.dart';
import 'web_tester_providers.dart';
import 'widgets/code_view.dart';
import 'widgets/request_editor.dart';
import 'widgets/response_viewer.dart';

class RepeaterTabView extends ConsumerStatefulWidget {
  const RepeaterTabView({super.key, required this.capture});
  final WebCaptureController capture;
  @override
  ConsumerState<RepeaterTabView> createState() => _RepeaterTabViewState();
}

class _RepeaterTabViewState extends ConsumerState<RepeaterTabView> with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  final _cancel = <int, CancelToken>{};
  final _last = <int, RepeaterResult>{};
  final _compareSel = <int, List<int>>{};

  WebCaptureController get cap => widget.capture;

  void _onCap() => mounted ? setState(() {}) : null;

  @override
  void initState() {
    super.initState();
    cap.addListener(_onCap);
  }

  @override
  void dispose() {
    cap.removeListener(_onCap);
    for (final t in _cancel.values) {
      t.cancel('disposed');
    }
    super.dispose();
  }

  void _newManual() {
    final r = cap.scope.rules.firstOrNull;
    final url = r == null ? 'https://' : '${r.scheme ?? 'https'}://${r.host}${r.port != null ? ':${r.port}' : ''}/';
    ref
        .read(repeaterProvider.notifier)
        .open(
          RequestDraft(method: 'GET', url: url, headers: const [HttpHeader('Accept', '*/*')]),
          title: 'درخواست دستی',
        );
  }

  Future<void> _send(RepeaterTab t) async {
    final client = ref.read(repeaterClientProvider);
    if (cap.session == null) {
      showSnack(context, 'برای ارسال، یک جلسه آزمون با دامنه‌های مجاز لازم است', error: true);
      return;
    }
    SendPlan plan;
    try {
      plan = client.plan(t.draft, scope: cap.scope, originalUrl: t.originalUrl);
    } on RepeaterBlocked catch (e) {
      showSnack(context, e.message, error: true);
      return;
    }
    var ack = !t.draft.isStateChanging;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, set) => AlertDialog(
          title: const Text('تأیید ارسال درخواست'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('مقصد:'),
                MonoText(plan.uri.host, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                const SizedBox(height: 6),
                Row(
                  children: [
                    MethodPill(t.draft.method),
                    const SizedBox(width: 8),
                    Expanded(child: MonoText(plan.uri.toString(), selectable: false, maxLines: 3)),
                  ],
                ),
                const SizedBox(height: 8),
                for (final w in plan.warnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text('• $w', style: const TextStyle(color: AppColors.warning)),
                  ),
                if (t.draft.isStateChanging)
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: ack,
                    onChanged: (v) => set(() => ack = v ?? false),
                    title: const Text('می‌دانم این درخواست ممکن است داده‌ای را روی سرور تغییر دهد و مجوز آن را دارم'),
                  ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
            FilledButton(onPressed: ack ? () => Navigator.pop(ctx, true) : null, child: const Text('ارسال')),
          ],
        ),
      ),
    );
    if (ok != true) return;
    final token = CancelToken();
    setState(() => _cancel[t.id] = token);
    final timeout = Duration(seconds: ref.read(effectiveSettingsProvider).repeaterTimeoutSec);
    final res = await client.send(t.draft, plan, timeout: timeout, cancel: token);
    final id = await cap.storeReplay(t.draft, res, parentRequestId: t.parentRequestId, sentHeaders: res.sentHeaders);
    if (!mounted) return;
    setState(() {
      _cancel.remove(t.id);
      _last[t.id] = res;
      if (id != null) t.sentRequestIds.add(id);
    });
    ref.read(repeaterProvider.notifier).touch();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final tabs = ref.watch(repeaterProvider);
    final ctl = ref.read(repeaterProvider.notifier);
    if (tabs.isEmpty) {
      return EmptyState(
        icon: Icons.replay,
        title: 'ریپیتر خالی است',
        message: 'از تاریخچه، اینترسپتور یا مجموعه‌ها درخواستی را به ریپیتر بفرستید یا یک درخواست دستی بسازید. هیچ درخواستی بدون تأیید شما ارسال نمی‌شود.',
        action: FilledButton.icon(
          onPressed: _newManual,
          icon: const Icon(Icons.add),
          label: const Text('درخواست دستی'),
        ),
      );
    }
    final sel = ctl.selected.clamp(0, tabs.length - 1);
    final t = tabs[sel];
    final sending = _cancel.containsKey(t.id);
    final last = _last[t.id];
    final scopeOk = cap.scope.allows(t.draft.url);

    return Column(
      children: [
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
            children: [
              for (var i = 0; i < tabs.length; i++)
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: InputChip(
                    selected: i == sel,
                    label: Text('${i + 1}. ${tabs[i].title}', maxLines: 1),
                    onPressed: () => setState(() => ctl.selected = i),
                    onDeleted: () => setState(() => ctl.close(tabs[i])),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: const Text('جدید'),
                onPressed: () => setState(_newManual),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(Gap.md),
            children: [
              Row(
                children: [
                  Expanded(
                    child: MonoText(
                      '→ ${Uri.tryParse(t.draft.url)?.host ?? '?'}',
                      selectable: false,
                      maxLines: 1,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  scopeOk
                      ? const Pill('در محدوده', color: AppColors.success)
                      : const Pill('خارج از محدوده', color: AppColors.danger),
                  IconButton(
                    tooltip: 'تکثیر در تب جدید',
                    icon: const Icon(Icons.copy_all),
                    onPressed: () => setState(() => ctl.duplicate(t)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: const Text('درخواست اصلی (فقط خواندنی)'),
                children: [CodeBlock(requestToRaw(t.original))],
              ),
              const SizedBox(height: 4),
              Text('درخواست قابل ویرایش', style: Theme.of(context).textTheme.titleMedium),
              const SizedBox(height: 6),
              RequestEditor(
                key: ValueKey(t.id),
                draft: t.draft,
                original: t.original,
                onChanged: (n) => setState(() {
                  t.draft = n;
                  ctl.touch();
                }),
              ),
              const SizedBox(height: 12),
              if (sending)
                OutlinedButton.icon(
                  onPressed: () => _cancel[t.id]?.cancel('user'),
                  icon: const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)),
                  label: const Text('لغو'),
                )
              else
                FilledButton.icon(
                  onPressed: scopeOk ? () => _send(t) : null,
                  icon: const Icon(Icons.send),
                  label: Text(scopeOk ? 'ارسال (با تأیید)' : 'مقصد خارج از محدوده مجاز است'),
                ),
              if (last != null) ...[
                const SizedBox(height: Gap.md),
                Text('آخرین پاسخ', style: Theme.of(context).textTheme.titleMedium),
                if (last.strippedHeaders.isNotEmpty)
                  Banner2(
                    color: AppColors.warning,
                    text: 'هدرهای اعتبارنامه برای مبدأ متفاوت ارسال نشدند: ${last.strippedHeaders.join(', ')}',
                  ),
                const SizedBox(height: 6),
                ResponseViewer(
                  allowPreview: scopeOk,
                  response: ResponseView(
                    statusCode: last.statusCode,
                    statusMessage: last.statusMessage,
                    durationMs: last.duration.inMilliseconds,
                    size: last.size,
                    contentType: last.contentType,
                    headers: last.headers,
                    body: last.text ?? (last.bytes == null ? null : '[binary ${last.size} bytes]'),
                    bytes: last.bytes,
                    error: last.error,
                  ),
                ),
              ],
              if (t.sentRequestIds.isNotEmpty) ...[
                const SizedBox(height: Gap.md),
                _SentList(tab: t, selected: _compareSel.putIfAbsent(t.id, () => []), onChanged: () => setState(() {})),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _SentList extends ConsumerWidget {
  const _SentList({required this.tab, required this.selected, required this.onChanged});
  final RepeaterTab tab;
  final List<int> selected;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = [for (final id in tab.sentRequestIds.reversed) ref.watch(exchangeProvider(id)).value]
        .whereType<Exchange>()
        .toList();
    return SectionCard(
      title: 'ارسال‌های این تب (${Fmt.fa(items.length)})',
      icon: Icons.history,
      trailing: selected.length == 2
          ? TextButton(
              onPressed: () {
                final a = items.firstWhere((e) => e.request.id == selected[0]).response;
                final b = items.firstWhere((e) => e.request.id == selected[1]).response;
                if (a != null && b != null) {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CompareScreen(a: a, b: b, titleA: '#${selected[0]}', titleB: '#${selected[1]}'),
                    ),
                  );
                }
              },
              child: const Text('مقایسه'),
            )
          : null,
      child: Column(
        children: [
          const Text(
            'برای مقایسه، دو پاسخ را علامت بزنید. هر ارسال به‌صورت رکورد جداگانه ذخیره می‌شود.',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
          for (final e in items)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: Checkbox(
                value: selected.contains(e.request.id),
                onChanged: (v) {
                  if (v == true) {
                    if (selected.length == 2) selected.removeAt(0);
                    selected.add(e.request.id!);
                  } else {
                    selected.remove(e.request.id);
                  }
                  onChanged();
                },
              ),
              title: Row(
                children: [
                  MethodPill(e.request.method),
                  const SizedBox(width: 6),
                  e.response?.error != null
                      ? const Pill('ERR', color: AppColors.danger)
                      : StatusPill(e.response?.statusCode),
                ],
              ),
              subtitle: Text('#${e.request.id} • ${Fmt.time(e.request.timestamp)} • ${Fmt.ms(e.response?.durationMs)}'),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => RequestDetailScreen(requestId: e.request.id!)),
              ),
            ),
        ],
      ),
    );
  }
}
