import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/net/oui.dart';
import '../../../core/net/tcp_probe.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../monitoring/presentation/monitoring_screen.dart';
import '../../ports/domain/port_models.dart';
import '../../ports/presentation/port_scan_sheet.dart';
import '../../scan/domain/scan_models.dart';
import '../domain/device.dart';

final deviceProvider = FutureProvider.family<Device?, int>((ref, id) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(deviceRepositoryProvider).byId(id);
});

final portRunsProvider = FutureProvider.family<List<DateTime>, int>((ref, id) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(portRepositoryProvider).runs(id);
});

final portRunResultsProvider = FutureProvider.family<List<PortResult>, (int, DateTime)>((ref, k) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(portRepositoryProvider).resultsForRun(k.$1, k.$2);
});

final deviceScansProvider = FutureProvider.family<List<ScanRecord>, int>((ref, id) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(scanRepositoryProvider).scansForDevice(id);
});

class DeviceDetailScreen extends ConsumerWidget {
  const DeviceDetailScreen({super.key, required this.deviceId});
  final int deviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final dev = ref.watch(deviceProvider(deviceId));
    final repo = ref.read(deviceRepositoryProvider);
    void bump() => ref.read(networkDataVersionProvider.notifier).bump();

    return dev.when(
      loading: () => const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (e, _) => Scaffold(body: Center(child: Text('خطا: $e'))),
      data: (d) {
        if (d == null) {
          return const Scaffold(
            body: EmptyState(icon: Icons.delete_outline, title: 'این دستگاه حذف شده است'),
          );
        }
        final macPrivate = d.mac != null && Mac.isLocallyAdministered(d.mac!);
        return Scaffold(
          appBar: AppBar(
            title: Text(d.displayName),
            actions: [
              IconButton(
                tooltip: d.favorite ? 'حذف نشان' : 'نشان کردن',
                icon: Icon(d.favorite ? Icons.star : Icons.star_border, color: d.favorite ? AppColors.warning : null),
                onPressed: () async {
                  await repo.update(d.id!, favorite: !d.favorite);
                  bump();
                },
              ),
              PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'rename') {
                    final name = await promptText(context, title: 'نام دلخواه', initial: d.customName);
                    if (name != null) {
                      await repo.update(d.id!, customName: name.trim());
                      bump();
                    }
                  } else if (v == 'delete') {
                    if (await confirmDialog(
                      context,
                      title: 'حذف دستگاه',
                      message: 'دستگاه و نتایج پورت و پایش آن حذف می‌شود.',
                      danger: true,
                      confirm: 'حذف',
                    )) {
                      await repo.delete(d.id!);
                      bump();
                      if (context.mounted) Navigator.pop(context);
                    }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
                  PopupMenuItem(value: 'delete', child: Text('حذف دستگاه')),
                ],
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(Gap.md),
            children: [
              SectionCard(
                title: 'مشخصات',
                icon: d.category.icon,
                trailing: Pill(
                  d.isOnline ? 'آنلاین' : 'آفلاین',
                  color: d.isOnline ? AppColors.success : AppColors.muted,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InfoRow('آدرس IP', d.ip, mono: true, copyable: true),
                    InfoRow(
                      'آدرس MAC',
                      d.mac == null
                          ? 'در دسترس نیست (اندروید اجازه نمی‌دهد)'
                          : '${d.mac}${macPrivate ? '  (تصادفی/خصوصی)' : ''}',
                      mono: d.mac != null,
                    ),
                    InfoRow('نام میزبان', d.hostname ?? Fmt.unavailable, mono: d.hostname != null),
                    InfoRow(
                      'سازنده',
                      d.vendor ??
                          (d.mac == null
                              ? 'نامشخص (MAC در دسترس نیست)'
                              : macPrivate
                              ? 'نامشخص (MAC تصادفی)'
                              : 'در جدول محلی نیست'),
                    ),
                    InfoRow('نوع', '${d.category.label}${d.categoryManual ? ' (تعیین کاربر)' : ' (حدسی)'}'),
                    InfoRow('اولین مشاهده', Fmt.dateTime(d.firstSeen)),
                    InfoRow('آخرین مشاهده', Fmt.dateTime(d.lastSeen)),
                    InfoRow('زمان پاسخ', Fmt.ms(d.lastResponseMs)),
                    InfoRow('روش تشخیص', d.detectionMethod ?? Fmt.unavailable, mono: d.detectionMethod != null),
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: OutlinedButton.icon(
                        icon: const Icon(Icons.category_outlined),
                        label: const Text('تغییر نوع دستگاه'),
                        onPressed: () async {
                          final c = await showDialog<DeviceCategory>(
                            context: context,
                            builder: (ctx) => SimpleDialog(
                              title: const Text('نوع دستگاه'),
                              children: [
                                for (final c in DeviceCategory.values)
                                  SimpleDialogOption(
                                    onPressed: () => Navigator.pop(ctx, c),
                                    child: Row(children: [Icon(c.icon), const SizedBox(width: 12), Text(c.label)]),
                                  ),
                              ],
                            ),
                          );
                          if (c != null) {
                            await repo.update(d.id!, category: c);
                            bump();
                          }
                        },
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: Gap.md),
              _MonitoringCard(device: d),
              const SizedBox(height: Gap.md),
              _PortsCard(device: d),
              const SizedBox(height: Gap.md),
              SectionCard(
                title: 'یادداشت',
                icon: Icons.sticky_note_2_outlined,
                trailing: IconButton(
                  icon: const Icon(Icons.edit),
                  onPressed: () async {
                    final n = await promptText(context, title: 'یادداشت', initial: d.notes);
                    if (n != null) {
                      await repo.update(d.id!, notes: n);
                      bump();
                    }
                  },
                ),
                child: Text(
                  d.notes?.isNotEmpty == true ? d.notes! : 'یادداشتی ثبت نشده است.',
                  style: TextStyle(color: d.notes?.isNotEmpty == true ? null : AppColors.muted),
                ),
              ),
              const SizedBox(height: Gap.md),
              _ScansCard(deviceId: d.id!),
            ],
          ),
        );
      },
    );
  }
}

class _MonitoringCard extends ConsumerWidget {
  const _MonitoringCard({required this.device});
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(monitoringSessionsProvider).value ?? const [];
    final s = sessions.where((x) => x.deviceId == device.id).firstOrNull;
    return SectionCard(
      title: 'مانیتورینگ',
      icon: Icons.monitor_heart_outlined,
      child: s == null
          ? Align(
              alignment: AlignmentDirectional.centerStart,
              child: FilledButton.tonalIcon(
                onPressed: () => startMonitoring(context, ref, device),
                icon: const Icon(Icons.add_alert_outlined),
                label: const Text('افزودن به مانیتورینگ'),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                InfoRow('وضعیت', s.active ? s.lastState.label : 'متوقف'),
                InfoRow('فاصله بررسی', '${Fmt.fa(s.intervalSec)} ثانیه'),
                InfoRow(
                  'آخرین پاسخ موفق',
                  s.lastSuccessAt == null ? Fmt.unavailable : Fmt.dateTime(s.lastSuccessAt, seconds: true),
                ),
              ],
            ),
    );
  }
}

class _PortsCard extends ConsumerWidget {
  const _PortsCard({required this.device});
  final Device device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final runs = ref.watch(portRunsProvider(device.id!)).value ?? const <DateTime>[];
    final latest = runs.isEmpty ? null : ref.watch(portRunResultsProvider((device.id!, runs.first))).value;
    final previous = runs.length < 2 ? null : ref.watch(portRunResultsProvider((device.id!, runs[1]))).value;
    final diff = latest != null && previous != null ? PortDiff.compare(previous, latest) : null;
    final open = latest?.where((r) => r.state == PortState.open).toList() ?? const [];

    return SectionCard(
      title: 'پورت‌های TCP',
      icon: Icons.lan_outlined,
      trailing: FilledButton.tonal(onPressed: () => PortScanSheet.show(context, device), child: const Text('ارزیابی')),
      child: runs.isEmpty
          ? const Text(
              'هنوز ارزیابی پورتی انجام نشده است. فقط دستگاه‌هایی را بررسی کنید که مجوز آن را دارید.',
              style: TextStyle(color: AppColors.muted),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'آخرین ارزیابی: ${Fmt.dateTime(runs.first)} — ${Fmt.fa(latest?.length ?? 0)} پورت بررسی شد',
                  style: const TextStyle(fontSize: 12.5, color: AppColors.muted),
                ),
                const SizedBox(height: 6),
                if (open.isEmpty) const Text('پورت بازی یافت نشد.'),
                for (final r in open) PortResultTile(result: r),
                if (diff != null && (diff.newlyOpen.isNotEmpty || diff.noLongerOpen.isNotEmpty)) ...[
                  const Divider(),
                  Text('تغییر نسبت به ارزیابی قبلی', style: Theme.of(context).textTheme.titleSmall),
                  if (diff.newlyOpen.isNotEmpty)
                    Text(
                      'تازه باز شده: ${Fmt.ltr(diff.newlyOpen.join(', '))}',
                      style: const TextStyle(color: AppColors.warning),
                    ),
                  if (diff.noLongerOpen.isNotEmpty)
                    Text(
                      'دیگر باز نیست: ${Fmt.ltr(diff.noLongerOpen.join(', '))}',
                      style: const TextStyle(color: AppColors.cyan),
                    ),
                ],
                if (runs.length > 1)
                  Text(
                    '${Fmt.fa(runs.length)} ارزیابی ذخیره شده است.',
                    style: const TextStyle(fontSize: 12, color: AppColors.muted),
                  ),
              ],
            ),
    );
  }
}

class _ScansCard extends ConsumerWidget {
  const _ScansCard({required this.deviceId});
  final int deviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scans = ref.watch(deviceScansProvider(deviceId)).value ?? const [];
    return SectionCard(
      title: 'حضور در اسکن‌ها',
      icon: Icons.history,
      child: scans.isEmpty
          ? const Text('—')
          : Column(
              children: [
                for (final s in scans.take(8))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.radar, size: 18),
                    title: Text('${s.type.label} — ${Fmt.dateTime(s.startedAt)}'),
                    subtitle: MonoText(s.subnet, selectable: false, maxLines: 1),
                  ),
              ],
            ),
    );
  }
}
