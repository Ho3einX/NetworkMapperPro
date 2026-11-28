import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../reports/presentation/export_sheet.dart';
import '../data/web_capture_controller.dart';
import '../data/web_repository.dart';
import '../domain/http_models.dart';
import '../domain/passive_analyzer.dart';
import '../domain/scope.dart';
import 'request_detail_screen.dart';
import 'web_tester_providers.dart';

final sessionStatsProvider = FutureProvider.family<SessionStats, int>((ref, id) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).stats(id);
});

final sessionFindingsProvider = FutureProvider.family<List<Finding>, int>((ref, id) {
  ref.watch(webDataVersionProvider);
  return ref.watch(webRepositoryProvider).findings(sessionId: id);
});

class SessionsTab extends ConsumerWidget {
  const SessionsTab({super.key, required this.capture});
  final WebCaptureController capture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(webSessionsProvider).value ?? const <WebSession>[];
    final open = sessions.where((s) => s.status != SessionStatus.stopped).firstOrNull;
    return ListView(
      padding: const EdgeInsets.all(Gap.md),
      children: [
        if (open == null)
          FilledButton.icon(
            onPressed: () => createSessionDialog(context, ref, capture),
            icon: const Icon(Icons.add_moderator),
            label: const Text('شروع جلسه آزمون جدید'),
          )
        else
          const Banner2(
            color: AppColors.cyan,
            text: 'در هر زمان فقط یک جلسه باز (فعال یا متوقف موقت) وجود دارد. برای شروع جلسه جدید، جلسه فعلی را پایان دهید.',
          ),
        const SizedBox(height: Gap.md),
        if (sessions.isEmpty)
          const EmptyState(
            icon: Icons.security,
            title: 'جلسه‌ای وجود ندارد',
            message:
                'هر جلسه فهرست صریحی از دامنه‌های مجاز دارد. ثبت، رهگیری و بازپخش فقط برای همین دامنه‌ها انجام می‌شود.',
          ),
        for (final s in sessions) ...[_SessionCard(session: s, capture: capture), const SizedBox(height: Gap.md)],
      ],
    );
  }
}

Future<void> createSessionDialog(BuildContext context, WidgetRef ref, WebCaptureController capture) async {
  final name = TextEditingController(text: 'جلسه ${Fmt.dateTime(DateTime.now())}');
  final domains = TextEditingController();
  var authorized = false;
  String? error;
  final scope = await showDialog<(String, Scope)>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('جلسه آزمون جدید'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: name,
                decoration: const InputDecoration(labelText: 'نام جلسه'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: domains,
                textDirection: TextDirection.ltr,
                style: AppTheme.mono,
                minLines: 3,
                maxLines: 6,
                decoration: InputDecoration(
                  labelText: 'دامنه‌های مجاز (هر خط یکی)',
                  hintText: 'https://example.com\n*.staging.example.com\nhttp://192.168.1.20:8080',
                  errorText: error,
                  errorMaxLines: 3,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'میزبان دقیق، یا *.example.com برای خود دامنه و همه زیردامنه‌ها. پسوندهای عمومی (com، co.uk، github.io…) پذیرفته نمی‌شوند. محدوده هرگز خودکار گسترش نمی‌یابد.',
                style: TextStyle(fontSize: 11.5, color: AppColors.muted),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: authorized,
                onChanged: (v) => set(() => authorized = v ?? false),
                title: const Text('مالک این دامنه‌ها هستم یا مجوز صریح آزمون آن‌ها را دارم'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
          FilledButton(
            onPressed: !authorized
                ? null
                : () {
                    try {
                      final s = Scope.fromText(domains.text);
                      if (s.isEmpty) throw const FormatException('حداقل یک دامنه لازم است');
                      Navigator.pop(ctx, (name.text.trim().isEmpty ? 'جلسه' : name.text.trim(), s));
                    } on FormatException catch (e) {
                      set(() => error = e.message);
                    }
                  },
            child: const Text('شروع'),
          ),
        ],
      ),
    ),
  );
  if (scope == null) return;
  final repo = ref.read(webRepositoryProvider);
  final id = await repo.createSession(scope.$1, scope.$2);
  capture.setSession(await repo.session(id));
  ref.read(webDataVersionProvider.notifier).bump();
}

class _SessionCard extends ConsumerWidget {
  const _SessionCard({required this.session, required this.capture});
  final WebSession session;
  final WebCaptureController capture;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = session;
    final repo = ref.read(webRepositoryProvider);
    final stats = ref.watch(sessionStatsProvider(s.id)).value;
    final findings = ref.watch(sessionFindingsProvider(s.id)).value ?? const <Finding>[];
    final color = switch (s.status) {
      SessionStatus.active => AppColors.success,
      SessionStatus.paused => AppColors.warning,
      SessionStatus.stopped => AppColors.muted,
    };

    Future<void> setStatus(SessionStatus st) async {
      await repo.setSessionStatus(s.id, st);
      final updated = await repo.session(s.id);
      capture.setSession(st == SessionStatus.stopped ? null : updated);
      ref.read(webDataVersionProvider.notifier).bump();
    }

    Future<void> editScope() async {
      final c = TextEditingController(text: s.scope.toText());
      String? err;
      final res = await showDialog<Scope>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, set) => AlertDialog(
            title: const Text('مدیریت محدوده مجاز'),
            content: TextField(
              controller: c,
              textDirection: TextDirection.ltr,
              style: AppTheme.mono,
              minLines: 3,
              maxLines: 8,
              decoration: InputDecoration(errorText: err, errorMaxLines: 3),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('انصراف')),
              FilledButton(
                onPressed: () {
                  try {
                    final sc = Scope.fromText(c.text);
                    if (sc.isEmpty) throw const FormatException('حداقل یک دامنه لازم است');
                    Navigator.pop(ctx, sc);
                  } on FormatException catch (e) {
                    set(() => err = e.message);
                  }
                },
                child: const Text('ذخیره'),
              ),
            ],
          ),
        ),
      );
      if (res == null || !context.mounted) return;
      final added = res.rules.where((r) => !s.scope.rules.contains(r)).toList();
      if (added.isNotEmpty &&
          !await confirmDialog(
            context,
            title: 'افزودن به محدوده',
            message:
                'دامنه‌های زیر به محدوده مجاز اضافه می‌شوند. تأیید می‌کنید که مجوز آزمون آن‌ها را دارید؟\n${added.map((r) => r.display).join('\n')}',
            confirm: 'تأیید',
          )) {
        return;
      }
      await repo.updateSession(s.id, scope: res);
      if (capture.session?.id == s.id) capture.setSession(await repo.session(s.id));
      ref.read(webDataVersionProvider.notifier).bump();
    }

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: s.status == SessionStatus.stopped ? Colors.transparent : color.withValues(alpha: 0.6)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(Gap.md),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    s.name,
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
                Pill(s.status.label, color: color),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final r in s.scope.rules) Pill(r.display, color: AppColors.blue, mono: true)],
            ),
            const SizedBox(height: 6),
            Text(
              'شروع: ${Fmt.dateTime(s.startedAt)}${s.endedAt != null ? ' — پایان: ${Fmt.dateTime(s.endedAt)}' : ''}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
            if (stats != null) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  Pill('درخواست: ${Fmt.fa(stats.total)}', color: AppColors.cyan),
                  Pill('بازپخش: ${Fmt.fa(stats.replays)}', color: AppColors.purple),
                  for (final e in stats.byStatusClass.entries)
                    Pill(
                      '${e.key == 0 ? 'بدون پاسخ' : '${e.key}xx'}: ${Fmt.fa(e.value)}',
                      color: AppColors.status(e.key == 0 ? null : e.key * 100),
                    ),
                  if (stats.outOfScope > 0)
                    Pill('خارج از محدوده: ${Fmt.fa(stats.outOfScope)}', color: AppColors.warning),
                  Pill('یافته: ${Fmt.fa(findings.length)}', color: AppColors.danger),
                ],
              ),
            ],
            if (s.notes?.isNotEmpty ?? false) ...[const SizedBox(height: 8), Text(s.notes!)],
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (s.status == SessionStatus.active)
                  ActionChip(
                    avatar: const Icon(Icons.pause, size: 18),
                    label: const Text('توقف موقت'),
                    onPressed: () => setStatus(SessionStatus.paused),
                  ),
                if (s.status == SessionStatus.paused)
                  ActionChip(
                    avatar: const Icon(Icons.play_arrow, size: 18),
                    label: const Text('ادامه'),
                    onPressed: () => setStatus(SessionStatus.active),
                  ),
                if (s.status != SessionStatus.stopped) ...[
                  ActionChip(
                    avatar: const Icon(Icons.stop, size: 18),
                    label: const Text('پایان'),
                    onPressed: () async {
                      if (await confirmDialog(
                        context,
                        title: 'پایان جلسه',
                        message:
                            'ثبت ترافیک متوقف می‌شود. تاریخچه جلسه حفظ می‌شود و مقادیر حساس موقت از حافظه پاک می‌شوند.',
                        confirm: 'پایان',
                      )) {
                        await setStatus(SessionStatus.stopped);
                      }
                    },
                  ),
                  ActionChip(
                    avatar: const Icon(Icons.domain_verification, size: 18),
                    label: const Text('محدوده'),
                    onPressed: editScope,
                  ),
                ],
                ActionChip(
                  avatar: const Icon(Icons.list_alt, size: 18),
                  label: const Text('تاریخچه'),
                  onPressed: () {
                    ref.read(historyFilterProvider.notifier).set(HistoryFilter(sessionId: s.id));
                    ref.read(webTabProvider.notifier).go(WebTabs.history);
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.manage_search, size: 18),
                  label: const Text('تحلیل همه'),
                  onPressed: () async {
                    final ex = await repo.history(HistoryFilter(sessionId: s.id), limit: 2000);
                    final all = <Finding>[];
                    for (final e in ex.where((e) => e.request.inScope)) {
                      all.addAll(
                        const PassiveAnalyzer()
                            .analyze(e.request, e.response)
                            .map((f) => f.attach(e.request.id!, s.id)),
                      );
                    }
                    await repo.saveFindings(all);
                    ref.read(webDataVersionProvider.notifier).bump();
                    if (context.mounted) showSnack(context, '${Fmt.fa(ex.length)} درخواست تحلیل شد');
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.edit_note, size: 18),
                  label: const Text('یادداشت'),
                  onPressed: () async {
                    final n = await promptText(context, title: 'یادداشت جلسه', initial: s.notes);
                    if (n != null) {
                      await repo.updateSession(s.id, notes: n);
                      ref.read(webDataVersionProvider.notifier).bump();
                    }
                  },
                ),
                ActionChip(
                  avatar: const Icon(Icons.ios_share, size: 18),
                  label: const Text('گزارش'),
                  onPressed: () => exportWebReport(context, ref, s.id),
                ),
                if (s.status == SessionStatus.stopped)
                  ActionChip(
                    avatar: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                    label: const Text('حذف'),
                    onPressed: () async {
                      if (await confirmDialog(
                        context,
                        title: 'حذف جلسه',
                        message: 'جلسه و همه درخواست‌ها، پاسخ‌ها و یافته‌های آن حذف می‌شود.',
                        danger: true,
                        confirm: 'حذف',
                      )) {
                        await repo.deleteSession(s.id);
                        ref.read(webDataVersionProvider.notifier).bump();
                      }
                    },
                  ),
              ],
            ),
            if (findings.isNotEmpty)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: Text('یافته‌ها (${Fmt.fa(findings.length)})'),
                children: [for (final f in findings.take(50)) FindingCard(finding: f)],
              ),
          ],
        ),
      ),
    );
  }
}
