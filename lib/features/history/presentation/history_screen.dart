import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../devices/presentation/device_detail_screen.dart';
import '../../reports/presentation/export_sheet.dart';
import '../../scan/domain/scan_models.dart';
import '../../scan/presentation/scan_controller.dart';

/// Scan history, scan details and scan-to-scan comparison.
class HistoryScreen extends ConsumerStatefulWidget {
  const HistoryScreen({super.key});
  @override
  ConsumerState<HistoryScreen> createState() => _HistoryScreenState();
}

class _HistoryScreenState extends ConsumerState<HistoryScreen> {
  final _selected = <int>[];

  @override
  Widget build(BuildContext context) {
    final scans = ref.watch(scansProvider);
    return Scaffold(
      appBar: AppBar(
        leading: drawerButton(context),
        title: const Text('تاریخچه'),
        actions: [
          IconButton(
            tooltip: 'خروجی گزارش شبکه',
            icon: const Icon(Icons.ios_share),
            onPressed: () => exportNetworkReport(context, ref),
          ),
        ],
      ),
      floatingActionButton: _selected.length == 2
          ? FloatingActionButton.extended(
              onPressed: () {
                final ids = [..._selected]..sort();
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ScanCompareScreen(olderId: ids[0], newerId: ids[1]),
                  ),
                );
              },
              icon: const Icon(Icons.compare_arrows),
              label: const Text('مقایسه دو اسکن'),
            )
          : null,
      body: scans.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطا: $e')),
        data: (list) => list.isEmpty
            ? const EmptyState(
                icon: Icons.history,
                title: 'تاریخچه‌ای وجود ندارد',
                message: 'نتایج هر اسکن به‌صورت محلی ذخیره می‌شود.',
              )
            : ListView(
                padding: const EdgeInsets.all(Gap.md),
                children: [
                  Text(
                    'برای مقایسه، دو اسکن را علامت بزنید.',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(color: AppColors.muted),
                  ),
                  const SizedBox(height: 8),
                  for (final s in list)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Card(
                        child: ListTile(
                          leading: Checkbox(
                            value: _selected.contains(s.id),
                            onChanged: (v) => setState(() {
                              if (v == true) {
                                if (_selected.length == 2) _selected.removeAt(0);
                                _selected.add(s.id);
                              } else {
                                _selected.remove(s.id);
                              }
                            }),
                          ),
                          title: Text('${s.type.label} — ${Fmt.fa(s.hostsAlive)} از ${Fmt.fa(s.hostsProbed)} پاسخ داد'),
                          subtitle: Text(
                            '${Fmt.dateTime(s.startedAt)} • ${Fmt.ltr(s.subnet)}${s.duration != null ? ' • ${Fmt.duration(s.duration!)}' : ''}',
                          ),
                          trailing: _statusPill(s.status),
                          onTap: () =>
                              Navigator.push(context, MaterialPageRoute(builder: (_) => ScanDetailScreen(scan: s))),
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }

  static Widget _statusPill(String s) => switch (s) {
    'completed' => const Pill('کامل', color: AppColors.success),
    'cancelled' => const Pill('متوقف', color: AppColors.warning),
    'running' => const Pill('در حال اجرا', color: AppColors.cyan),
    _ => const Pill('ناموفق', color: AppColors.danger),
  };
}

class ScanDetailScreen extends ConsumerWidget {
  const ScanDetailScreen({super.key, required this.scan});
  final ScanRecord scan;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(scanEntriesProvider(scan.id)).value ?? const <ScanDeviceEntry>[];
    return Scaffold(
      appBar: AppBar(
        title: Text('اسکن ${Fmt.dateTime(scan.startedAt)}'),
        actions: [
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'حذف اسکن',
            onPressed: () async {
              if (await confirmDialog(
                context,
                title: 'حذف اسکن',
                message: 'فقط این رکورد اسکن حذف می‌شود؛ دستگاه‌ها باقی می‌مانند.',
                danger: true,
                confirm: 'حذف',
              )) {
                await ref.read(scanRepositoryProvider).delete(scan.id);
                ref.read(networkDataVersionProvider.notifier).bump();
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          SectionCard(
            title: 'خلاصه',
            icon: Icons.summarize,
            child: Column(
              children: [
                InfoRow('نوع', scan.type.label),
                InfoRow('محدوده', scan.subnet, mono: true),
                InfoRow('آدرس‌های بررسی‌شده', Fmt.fa(scan.hostsProbed)),
                InfoRow('پاسخ‌دهنده', Fmt.fa(scan.hostsAlive)),
                InfoRow('جدید', Fmt.fa(scan.newDevices)),
                InfoRow('پورت‌های کشف', scan.portsProbed ?? '—', mono: true),
                InfoRow('مدت', scan.duration == null ? '—' : Fmt.duration(scan.duration!)),
                InfoRow('منبع MAC', scan.macSource == 'arp' ? 'جدول ARP' : 'در دسترس نبود'),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          SectionCard(
            title: 'دستگاه‌ها',
            icon: Icons.devices,
            child: Column(
              children: [
                for (final e in entries)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: MonoText(e.ip, selectable: false, maxLines: 1),
                    subtitle: Text('${e.hostname ?? 'بدون نام'} • ${e.method ?? ''}'),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (e.isNew) const Pill('جدید', color: AppColors.cyan),
                        const SizedBox(width: 6),
                        Text(Fmt.ms(e.responseMs)),
                      ],
                    ),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => DeviceDetailScreen(deviceId: e.deviceId)),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

final _comparisonProvider = FutureProvider.family<ScanComparison, (int, int)>(
  (ref, k) => ref.watch(scanRepositoryProvider).compare(k.$1, k.$2),
);

class ScanCompareScreen extends ConsumerWidget {
  const ScanCompareScreen({super.key, required this.olderId, required this.newerId});
  final int olderId;
  final int newerId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = ref.watch(_comparisonProvider((olderId, newerId)));
    return Scaffold(
      appBar: AppBar(title: const Text('مقایسه اسکن‌ها')),
      body: c.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطا: $e')),
        data: (cmp) => ListView(
          padding: const EdgeInsets.all(Gap.md),
          children: [
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: 'ظاهر شده',
                    value: Fmt.fa(cmp.appeared.length),
                    icon: Icons.add_circle_outline,
                    color: AppColors.success,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    label: 'ناپدید شده',
                    value: Fmt.fa(cmp.disappeared.length),
                    icon: Icons.remove_circle_outline,
                    color: AppColors.danger,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: StatTile(
                    label: 'مشترک',
                    value: Fmt.fa(cmp.common.length),
                    icon: Icons.drag_handle,
                    color: AppColors.blue,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: StatTile(
                    label: 'تغییر نام/آی‌پی',
                    value: Fmt.fa(cmp.changed.length),
                    icon: Icons.swap_horiz,
                    color: AppColors.warning,
                  ),
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            _section('ظاهر شده در اسکن جدیدتر', cmp.appeared, AppColors.success),
            _section('در اسکن جدیدتر پاسخ ندادند', cmp.disappeared, AppColors.danger),
            if (cmp.changed.isNotEmpty)
              SectionCard(
                title: 'تغییر کرده',
                child: Column(
                  children: [
                    for (final (a, b) in cmp.changed)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: MonoText('${a.ip} → ${b.ip}', selectable: false, maxLines: 1),
                        subtitle: Text('${a.hostname ?? '—'} → ${b.hostname ?? '—'}'),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'توجه: «ناپدید شده» یعنی در آن اسکن پاسخی دریافت نشد؛ ممکن است دستگاه خاموش، در حالت خواب یا پشت فایروال باشد.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<ScanDeviceEntry> list, Color color) => Padding(
    padding: const EdgeInsets.only(bottom: Gap.md),
    child: SectionCard(
      title: title,
      child: list.isEmpty
          ? const Text('—')
          : Wrap(spacing: 6, runSpacing: 6, children: [for (final e in list) Pill(e.ip, color: color, mono: true)]),
    ),
  );
}
