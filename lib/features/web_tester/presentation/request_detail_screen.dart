import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../domain/http_models.dart';
import '../domain/passive_analyzer.dart';
import '../domain/request_draft.dart';
import 'collections_tab.dart';
import 'compare_screen.dart';
import 'web_tester_providers.dart';
import 'widgets/code_view.dart';
import 'widgets/request_editor.dart';
import 'widgets/response_viewer.dart';

final requestFindingsProvider = FutureProvider.family<List<Finding>, int>((ref, id) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).findings(requestId: id);
});

final replaysProvider = FutureProvider.family<List<Exchange>, int>((ref, id) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).replaysOf(id);
});

/// Opens a captured request in a new Repeater tab and switches to it.
void sendToRepeater(WidgetRef ref, BuildContext context, RequestDraft draft, {int? parentId, String? originalUrl}) {
  ref.read(repeaterProvider.notifier).open(draft, parentRequestId: parentId, originalUrl: originalUrl);
  ref.read(webTabProvider.notifier).go(WebTabs.repeater);
  Navigator.of(context).popUntil((r) => r.isFirst);
}

class RequestDetailScreen extends ConsumerStatefulWidget {
  const RequestDetailScreen({super.key, required this.requestId});
  final int requestId;
  @override
  ConsumerState<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends ConsumerState<RequestDetailScreen> {
  bool _revealed = false;

  @override
  Widget build(BuildContext context) {
    final ex = ref.watch(exchangeProvider(widget.requestId));
    final cap = ref.watch(webCaptureProvider);
    return ex.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('خطا: $e'))),
      data: (e) {
        if (e == null) {
          return const Scaffold(
            body: EmptyState(icon: Icons.delete_outline, title: 'این درخواست حذف شده است'),
          );
        }
        final q = e.request;
        final raw = cap.vault.get(q.id!);
        final canReveal = raw != null && cap.capturing && cap.session?.id == q.sessionId && q.inScope;
        final shown = _revealed && canReveal ? raw : RequestDraft.fromRecord(q);
        final findings = ref.watch(requestFindingsProvider(q.id!)).value ?? const <Finding>[];
        final replays = ref.watch(replaysProvider(q.id!)).value ?? const <Exchange>[];

        return DefaultTabController(
          length: 3,
          child: Scaffold(
            appBar: AppBar(
              title: Row(
                children: [
                  MethodPill(q.method),
                  const SizedBox(width: 8),
                  Expanded(child: MonoText(q.host, selectable: false, maxLines: 1)),
                ],
              ),
              actions: [
                if (q.inScope)
                  IconButton(
                    tooltip: 'ارسال به ریپیتر',
                    icon: const Icon(Icons.replay),
                    onPressed: () => sendToRepeater(ref, context, shown, parentId: q.id, originalUrl: q.url),
                  ),
                PopupMenuButton<String>(
                  onSelected: (v) async {
                    switch (v) {
                      case 'save':
                        final cid = await pickCollection(context, ref);
                        if (cid != null) {
                          await saveExchangeToCollection(ref, e, cid);
                          ref.read(webDataVersionProvider.notifier).bump();
                          if (context.mounted) showSnack(context, 'در مجموعه ذخیره شد');
                        }
                      case 'analyze':
                        final fs = const PassiveAnalyzer()
                            .analyze(q, e.response)
                            .map((f) => f.attach(q.id!, q.sessionId))
                            .toList();
                        await ref.read(webRepositoryProvider).saveFindings(fs);
                        ref.read(webDataVersionProvider.notifier).bump();
                        if (context.mounted) showSnack(context, '${Fmt.fa(fs.length)} مشاهده ثبت شد');
                      case 'raw':
                        await copyToClipboard(context, requestToRaw(shown));
                      case 'delete':
                        if (await confirmDialog(
                          context,
                          title: 'حذف درخواست',
                          message: 'درخواست و پاسخ آن حذف می‌شود.',
                          danger: true,
                          confirm: 'حذف',
                        )) {
                          await ref.read(webRepositoryProvider).deleteRequest(q.id!);
                          ref.read(webDataVersionProvider.notifier).bump();
                          if (context.mounted) Navigator.pop(context);
                        }
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(value: 'analyze', child: Text('تحلیل غیرفعال')),
                    const PopupMenuItem(value: 'save', child: Text('ذخیره در مجموعه')),
                    const PopupMenuItem(value: 'raw', child: Text('کپی درخواست خام')),
                    const PopupMenuItem(value: 'delete', child: Text('حذف')),
                  ],
                ),
              ],
              bottom: TabBar(
                tabs: [
                  const Tab(text: 'درخواست'),
                  const Tab(text: 'پاسخ'),
                  Tab(text: 'یافته‌ها (${Fmt.fa(findings.length)})'),
                ],
              ),
            ),
            body: TabBarView(
              children: [
                ListView(
                  padding: const EdgeInsets.all(Gap.md),
                  children: [
                    if (!q.inScope)
                      const Banner2(color: AppColors.warning, text: 'خارج از محدوده مجاز: فقط مبدأ ذخیره شده است.'),
                    if (q.redacted)
                      Banner2(
                        color: AppColors.cyan,
                        icon: Icons.shield_outlined,
                        text: _revealed
                            ? 'مقادیر واقعی موقتاً از حافظه نمایش داده می‌شوند (روی دیسک ذخیره نشده‌اند).'
                            : 'مقادیر حساس قبل از ذخیره حذف شده‌اند.',
                        action: canReveal
                            ? TextButton(
                                onPressed: () async {
                                  if (_revealed) {
                                    setState(() => _revealed = false);
                                  } else if (await confirmDialog(
                                    context,
                                    title: 'نمایش موقت مقادیر حساس',
                                    message: 'فقط در جلسه مجاز فعلی و فقط از حافظه نمایش داده می‌شود. این مقادیر را با کسی به اشتراک نگذارید.',
                                    confirm: 'نمایش',
                                  )) {
                                    setState(() => _revealed = true);
                                  }
                                },
                                child: Text(_revealed ? 'پنهان' : 'نمایش'),
                              )
                            : null,
                      ),
                    const SizedBox(height: 8),
                    SectionCard(
                      title: 'خلاصه',
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          InfoRow('URL', shown.url, mono: true, copyable: true),
                          InfoRow('مسیر', q.path ?? '/', mono: true),
                          InfoRow(
                            'منبع',
                            '${q.sourceType.label}${q.resourceType != null ? ' (${q.resourceType})' : ''}',
                          ),
                          InfoRow('زمان', Fmt.dateTime(q.timestamp, seconds: true)),
                          InfoRow('نوع محتوا', q.contentType ?? '—', mono: q.contentType != null),
                          InfoRow(
                            'محدوده',
                            q.inScope ? 'در محدوده' : 'خارج از محدوده',
                            valueColor: q.inScope ? AppColors.success : AppColors.warning,
                          ),
                          if (q.interceptAction != null) InfoRow('اینترسپتور', q.interceptAction!, mono: true),
                          if (q.wasModified) const InfoRow('تغییر یافته', 'بله', valueColor: AppColors.warning),
                          if (q.httpVersion != null) InfoRow('نسخه HTTP', q.httpVersion!, mono: true),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (shown.queryParams.isNotEmpty)
                      SectionCard(
                        title: 'پارامترهای Query',
                        child: Column(
                          children: [
                            for (final p in shown.queryParams)
                              InfoRow(p.key, RequestDraft.decodeComponent(p.value), mono: true),
                          ],
                        ),
                      ),
                    const SizedBox(height: 8),
                    SectionCard(title: 'هدرهای درخواست', child: HeadersTable(shown.headers)),
                    if (q.sourceType == SourceType.navigation)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text(
                          'هدرهای درخواست‌های ناوبری توسط WebView در اختیار برنامه قرار نمی‌گیرد.',
                          style: TextStyle(fontSize: 12, color: AppColors.muted),
                        ),
                      ),
                    const SizedBox(height: 8),
                    SectionCard(
                      title: 'بدنه',
                      child: shown.body == null || shown.body!.isEmpty
                          ? const Text('بدون بدنه / ذخیره نشده', style: TextStyle(color: AppColors.muted))
                          : CodeBlock(
                              RequestDraft.prettyJson(shown.body) ?? shown.body!,
                              json: RequestDraft.prettyJson(shown.body) != null,
                            ),
                    ),
                    if (replays.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SectionCard(
                        title: 'بازپخش‌ها (${Fmt.fa(replays.length)})',
                        child: Column(
                          children: [
                            for (final r in replays)
                              ListTile(
                                dense: true,
                                contentPadding: EdgeInsets.zero,
                                leading: StatusPill(r.response?.statusCode),
                                title: Text(Fmt.dateTime(r.request.timestamp, seconds: true)),
                                subtitle: Text(Fmt.ms(r.response?.durationMs)),
                                trailing: e.response != null && r.response != null
                                    ? TextButton(
                                        onPressed: () => Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (_) => CompareScreen(
                                              a: e.response!,
                                              b: r.response!,
                                              titleA: 'اصلی',
                                              titleB: 'بازپخش',
                                            ),
                                          ),
                                        ),
                                        child: const Text('مقایسه'),
                                      )
                                    : null,
                                onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(builder: (_) => RequestDetailScreen(requestId: r.request.id!)),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(Gap.md),
                  children: [
                    if (e.response == null)
                      const EmptyState(
                        icon: Icons.hourglass_empty,
                        title: 'پاسخی ثبت نشده است',
                        message: 'ممکن است درخواست لغو یا مسدود شده باشد، یا WebView اطلاعات پاسخ را در اختیار نگذاشته باشد.',
                      )
                    else
                      ResponseViewer(response: ResponseView.fromRecord(e.response!), allowPreview: q.inScope),
                  ],
                ),
                _FindingsView(
                  findings: findings,
                  onAnalyze: () async {
                    final fs = const PassiveAnalyzer()
                        .analyze(q, e.response)
                        .map((f) => f.attach(q.id!, q.sessionId))
                        .toList();
                    await ref.read(webRepositoryProvider).saveFindings(fs);
                    ref.read(webDataVersionProvider.notifier).bump();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _FindingsView extends StatelessWidget {
  const _FindingsView({required this.findings, required this.onAnalyze});
  final List<Finding> findings;
  final VoidCallback onAnalyze;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(Gap.md),
      children: [
        const Banner2(
          color: AppColors.cyan,
          text:
              'تحلیل غیرفعال فقط پاسخ ذخیره‌شده را می‌خواند و هیچ درخواستی ارسال نمی‌کند. '
              'هر مورد یک «مشاهده» است، نه اثبات آسیب‌پذیری؛ آن را دستی بررسی کنید.',
        ),
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: onAnalyze,
          icon: const Icon(Icons.manage_search),
          label: const Text('اجرای تحلیل غیرفعال'),
        ),
        const SizedBox(height: 8),
        if (findings.isEmpty) const Text('موردی ثبت نشده است.', style: TextStyle(color: AppColors.muted)),
        for (final f in findings) FindingCard(finding: f),
      ],
    );
  }
}

class FindingCard extends StatelessWidget {
  const FindingCard({super.key, required this.finding});
  final Finding finding;

  @override
  Widget build(BuildContext context) {
    final f = finding;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: ExpansionTile(
          shape: const Border(),
          leading: Pill(f.severity.label, color: f.severity.color),
          title: Text(f.title, style: const TextStyle(fontSize: 14)),
          childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          expandedCrossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('چرا ثبت شد:', style: TextStyle(fontWeight: FontWeight.w700)),
            Text(f.description),
            const SizedBox(height: 8),
            const Text('بررسی دستی:', style: TextStyle(fontWeight: FontWeight.w700)),
            Text(f.verification),
            if (f.evidence != null && f.evidence!.isNotEmpty) ...[const SizedBox(height: 8), MonoText(f.evidence!)],
          ],
        ),
      ),
    );
  }
}
