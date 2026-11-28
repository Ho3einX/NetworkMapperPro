import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../data/web_capture_controller.dart';
import '../domain/request_draft.dart';
import 'web_tester_providers.dart';
import 'widgets/code_view.dart';
import 'widgets/request_editor.dart';

class InterceptorTab extends ConsumerStatefulWidget {
  const InterceptorTab({super.key, required this.capture});
  final WebCaptureController capture;
  @override
  ConsumerState<InterceptorTab> createState() => _InterceptorTabState();
}

class _InterceptorTabState extends ConsumerState<InterceptorTab> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted && widget.capture.pending.isNotEmpty) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cap = widget.capture;
    return ListenableBuilder(
      listenable: cap,
      builder: (context, _) {
        final pending = cap.pending.toList();
        return ListView(
          padding: const EdgeInsets.all(Gap.md),
          children: [
            Card(
              child: SwitchListTile(
                value: cap.interceptEnabled,
                onChanged: cap.capturing ? (v) => cap.setIntercept(v) : null,
                title: Text(
                  cap.interceptEnabled ? 'اینترسپتور فعال است' : 'اینترسپتور غیرفعال است',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  cap.capturing
                      ? 'درخواست‌های fetch/XHR صفحات داخل محدوده قبل از ارسال متوقف می‌شوند. پس از ${Fmt.fa(cap.settings.interceptTimeoutSec)} ثانیه بدون تصمیم، خودکار ارسال می‌شوند.'
                      : 'برای فعال‌سازی، یک جلسه آزمون فعال با دامنه‌های مجاز لازم است.',
                ),
                secondary: Icon(
                  Icons.pan_tool_alt_outlined,
                  color: cap.interceptEnabled ? AppColors.danger : AppColors.muted,
                ),
              ),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Pill('در انتظار: ${Fmt.fa(pending.length)}', color: AppColors.warning),
                Pill('ارسال‌شده: ${Fmt.fa(cap.forwardedCount)}', color: AppColors.success),
                Pill('ویرایش‌شده: ${Fmt.fa(cap.editedCount)}', color: AppColors.cyan),
                Pill('حذف‌شده: ${Fmt.fa(cap.droppedCount)}', color: AppColors.danger),
                Pill('مهلت تمام‌شده: ${Fmt.fa(cap.timedOutCount)}', color: AppColors.muted),
              ],
            ),
            const SizedBox(height: 8),
            const Banner2(
              color: AppColors.cyan,
              text:
                  'فقط درخواست‌های fetch و XMLHttpRequest که پس از تزریق اسکریپت در صفحات داخل محدوده ارسال می‌شوند قابل رهگیری‌اند. '
                  'ناوبری صفحه، تصاویر، CSS، اسکریپت‌ها، WebSocket و درخواست‌های Service Worker رهگیری نمی‌شوند. درخواست‌های XHR همگام هرگز متوقف نمی‌شوند.',
            ),
            const SizedBox(height: Gap.md),
            if (pending.isEmpty)
              EmptyState(
                icon: Icons.hourglass_empty,
                title: cap.interceptEnabled ? 'منتظر درخواست…' : 'درخواستی متوقف نشده است',
                message: cap.interceptEnabled ? 'در مرورگر داخلی با سایت مجاز کار کنید.' : null,
              ),
            for (final p in pending) _PendingCard(p: p, cap: cap),
            if (cap.recent.isNotEmpty) ...[
              const SizedBox(height: Gap.md),
              Text('تصمیم‌های اخیر', style: Theme.of(context).textTheme.titleSmall),
              for (final p in cap.recent.take(15))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: MethodPill(p.original.method),
                  title: MonoText(p.original.url, selectable: false, maxLines: 1),
                  trailing: Pill(
                    switch (p.status) {
                      InterceptStatus.forwarded => 'ارسال شد',
                      InterceptStatus.dropped => 'حذف شد',
                      InterceptStatus.edited => 'ویرایش و ارسال',
                      InterceptStatus.timedOut => 'مهلت → ارسال',
                      InterceptStatus.pending => 'در انتظار',
                    },
                    color: switch (p.status) {
                      InterceptStatus.dropped => AppColors.danger,
                      InterceptStatus.edited => AppColors.cyan,
                      InterceptStatus.timedOut => AppColors.muted,
                      _ => AppColors.success,
                    },
                  ),
                ),
            ],
          ],
        );
      },
    );
  }
}

class _PendingCard extends ConsumerWidget {
  const _PendingCard({required this.p, required this.cap});
  final PendingIntercept p;
  final WebCaptureController cap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final left = cap.settings.interceptTimeoutSec - DateTime.now().difference(p.receivedAt).inSeconds;
    final d = p.original;
    final u = Uri.tryParse(d.url);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: const BorderSide(color: AppColors.warning),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  MethodPill(d.method),
                  const SizedBox(width: 8),
                  Pill(p.kind.toUpperCase(), color: AppColors.muted, mono: true),
                  const Spacer(),
                  Pill(
                    '${Fmt.fa(left < 0 ? 0 : left)} ث',
                    color: left < 10 ? AppColors.danger : AppColors.warning,
                    icon: Icons.timer,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              InfoRow('میزبان', u?.host ?? '—', mono: true),
              InfoRow('نوع محتوا', d.contentType ?? '—', mono: d.contentType != null),
              MonoText(d.url, maxLines: 3, selectable: false),
              const SizedBox(height: 6),
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                shape: const Border(),
                title: Text('هدرها (${Fmt.fa(d.headers.length)}) و بدنه'),
                children: [
                  HeadersTable(d.headers),
                  const SizedBox(height: 6),
                  if (d.body != null)
                    CodeBlock(
                      RequestDraft.prettyJson(d.body) ?? d.body!,
                      json: RequestDraft.prettyJson(d.body) != null,
                    ),
                  if (p.bodyNote != null) Text(p.bodyNote!, style: const TextStyle(color: AppColors.muted)),
                  const Text(
                    'کوکی‌ها توسط خود مرورگر اضافه می‌شوند و در این مرحله قابل مشاهده/ویرایش نیستند.',
                    style: TextStyle(fontSize: 11, color: AppColors.muted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.success),
                    onPressed: () => cap.forward(p),
                    icon: const Icon(Icons.send),
                    label: const Text('ارسال'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                    onPressed: () => cap.drop(p),
                    icon: const Icon(Icons.block),
                    label: const Text('حذف'),
                  ),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final edited = await Navigator.push<RequestDraft>(
                        context,
                        MaterialPageRoute(builder: (_) => InterceptEditScreen(pending: p)),
                      );
                      if (edited == null) return;
                      final err = await cap.forwardEdited(p, edited);
                      if (err != null && context.mounted) showSnack(context, err, error: true);
                    },
                    icon: const Icon(Icons.edit),
                    label: const Text('ویرایش'),
                  ),
                  TextButton.icon(
                    onPressed: () {
                      ref.read(repeaterProvider.notifier).open(d, originalUrl: d.url);
                      showSnack(context, 'یک کپی در ریپیتر باز شد؛ درخواست اصلی هنوز در انتظار است');
                    },
                    icon: const Icon(Icons.replay),
                    label: const Text('به ریپیتر'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edits a paused request; returns the edited draft (only when the user taps "forward").
class InterceptEditScreen extends StatefulWidget {
  const InterceptEditScreen({super.key, required this.pending});
  final PendingIntercept pending;
  @override
  State<InterceptEditScreen> createState() => _InterceptEditScreenState();
}

class _InterceptEditScreenState extends State<InterceptEditScreen> {
  late RequestDraft _d = widget.pending.original;
  Timer? _t;

  @override
  void initState() {
    super.initState();
    _t = Timer.periodic(const Duration(seconds: 1), (_) => mounted ? setState(() {}) : null);
  }

  @override
  void dispose() {
    _t?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('ویرایش درخواست متوقف‌شده'),
        actions: [
          TextButton.icon(
            onPressed: widget.pending.status == InterceptStatus.pending ? () => Navigator.pop(context, _d) : null,
            icon: const Icon(Icons.send),
            label: const Text('ارسال'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          if (widget.pending.status != InterceptStatus.pending)
            const Banner2(
              color: AppColors.danger,
              text: 'مهلت این درخواست تمام شد و درخواست اصلی بدون تغییر ارسال شد.',
            ),
          RequestEditor(
            draft: _d,
            original: widget.pending.original,
            bodyEditable: widget.pending.bodyEditable,
            bodyNote: widget.pending.bodyNote,
            onChanged: (n) => setState(() => _d = n),
          ),
          const SizedBox(height: 8),
          const Text(
            'آدرس ویرایش‌شده باید در محدوده مجاز بماند. تغییر هدرهای ممنوع مرورگر (مثل Cookie یا Host) توسط مرورگر نادیده گرفته می‌شود.',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      ),
    );
  }
}
