import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../devices/domain/device.dart';
import '../../scan/presentation/scan_controller.dart';
import '../data/monitoring_service.dart';
import '../domain/monitoring_models.dart';

final monitoringSessionsProvider = FutureProvider<List<MonitoringSession>>((ref) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(monitoringRepositoryProvider).sessions();
});

final recentTransitionsProvider = FutureProvider<List<MonitoringEvent>>((ref) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(monitoringRepositoryProvider).transitions(limit: 50);
});

final sessionSamplesProvider = FutureProvider.family<List<MonitoringEvent>, int>((ref, id) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(monitoringRepositoryProvider).samples(id, limit: 60);
});

final sessionTransitionsProvider = FutureProvider.family<List<MonitoringEvent>, int>((ref, id) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(monitoringRepositoryProvider).transitions(sessionId: id, limit: 30);
});

/// Adds a device to monitoring (asks for notification permission the first time).
Future<void> startMonitoring(BuildContext context, WidgetRef ref, Device d) async {
  final interval = ref.read(effectiveSettingsProvider).monitoringIntervalSec;
  await ref.read(monitoringRepositoryProvider).add(d.id!, intervalSec: interval);
  if (ref.read(effectiveSettingsProvider).notifications) {
    await ref.read(notificationServiceProvider).requestPermission();
  }
  ref.read(networkDataVersionProvider.notifier).bump();
  final svc = ref.read(monitoringServiceProvider)..start();
  await svc.runDueChecks();
  if (context.mounted) showSnack(context, '${d.displayName} به مانیتورینگ اضافه شد');
}

class MonitoringScreen extends ConsumerWidget {
  const MonitoringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(monitoringSessionsProvider);
    final devices = {for (final d in ref.watch(devicesProvider).value ?? const <Device>[]) d.id: d};
    final svc = ref.watch(monitoringServiceProvider);

    return Scaffold(
      appBar: AppBar(
        leading: drawerButton(context),
        title: const Text('مانیتورینگ'),
        actions: [
          IconButton(
            tooltip: 'بررسی همه اکنون',
            icon: const Icon(Icons.play_circle_outline),
            onPressed: () async {
              final n = await svc.runDueChecks(force: true);
              if (context.mounted) showSnack(context, '${Fmt.fa(n)} دستگاه بررسی شد');
            },
          ),
        ],
      ),
      body: sessions.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطا: $e')),
        data: (list) => ListView(
          padding: const EdgeInsets.all(Gap.md),
          children: [
            const Banner2(
              color: AppColors.cyan,
              icon: Icons.battery_saver,
              text:
                  'پایش فقط وقتی برنامه باز است انجام می‌شود (بررسی محافظه‌کارانه، حداقل هر ۳۰ ثانیه). '
                  'اندروید اجرای پس‌زمینه را محدود می‌کند؛ هنگام بسته بودن برنامه، فاصله‌ای در تاریخچه دیده می‌شود.',
            ),
            const SizedBox(height: Gap.md),
            if (list.isEmpty)
              const EmptyState(
                icon: Icons.monitor_heart_outlined,
                title: 'هیچ دستگاهی تحت پایش نیست',
                message: 'از صفحه جزئیات دستگاه، گزینه «افزودن به مانیتورینگ» را بزنید.',
              ),
            for (final s in list) ...[
              _SessionCard(session: s, device: devices[s.deviceId]),
              const SizedBox(height: Gap.md),
            ],
          ],
        ),
      ),
    );
  }
}

class _SessionCard extends ConsumerWidget {
  const _SessionCard({required this.session, this.device});
  final MonitoringSession session;
  final Device? device;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final samples = ref.watch(sessionSamplesProvider(session.id)).value ?? const [];
    final transitions = ref.watch(sessionTransitionsProvider(session.id)).value ?? const [];
    final repo = ref.read(monitoringRepositoryProvider);
    final now = DateTime.now();
    final color = switch (session.lastState) {
      Availability.up => AppColors.success,
      Availability.down => AppColors.danger,
      Availability.unknown => AppColors.muted,
    };
    final outage = session.currentOutage(now);
    void bump() => ref.read(networkDataVersionProvider.notifier).bump();

    return SectionCard(
      title: device?.displayName ?? 'دستگاه #${session.deviceId}',
      icon: device?.category.icon ?? Icons.device_unknown,
      trailing: Pill(
        session.active ? session.lastState.label : 'متوقف',
        color: session.active ? color : AppColors.muted,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (device != null) InfoRow('آی‌پی', device!.ip, mono: true),
          InfoRow('فاصله بررسی', '${Fmt.fa(session.intervalSec)} ثانیه'),
          InfoRow(
            'آخرین بررسی',
            session.lastCheckedAt == null ? 'هنوز بررسی نشده' : Fmt.dateTime(session.lastCheckedAt, seconds: true),
          ),
          InfoRow(
            'آخرین پاسخ موفق',
            session.lastSuccessAt == null ? Fmt.unavailable : Fmt.dateTime(session.lastSuccessAt, seconds: true),
          ),
          if (outage != null) InfoRow('مدت قطعی (تخمینی)', Fmt.duration(outage), valueColor: AppColors.danger),
          const SizedBox(height: 8),
          SizedBox(height: 120, child: _ResponseChart(samples: samples)),
          if (transitions.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('تغییرات وضعیت', style: Theme.of(context).textTheme.titleSmall),
            for (final t in transitions.take(5))
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Icon(
                      t.state == Availability.up ? Icons.arrow_upward : Icons.arrow_downward,
                      size: 16,
                      color: t.state == Availability.up ? AppColors.success : AppColors.danger,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        '${t.state.label} — ${Fmt.dateTime(t.ts, seconds: true)}${t.outageMs != null ? ' (قطعی ${Fmt.duration(Duration(milliseconds: t.outageMs!))})' : ''}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                    ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              ActionChip(
                avatar: Icon(session.active ? Icons.pause : Icons.play_arrow, size: 18),
                label: Text(session.active ? 'توقف' : 'ادامه'),
                onPressed: () async {
                  await repo.update(session.id, active: !session.active);
                  bump();
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.timer_outlined, size: 18),
                label: const Text('فاصله'),
                onPressed: () async {
                  final v = await showDialog<int>(
                    context: context,
                    builder: (ctx) => SimpleDialog(
                      title: const Text('فاصله بررسی'),
                      children: [
                        for (final s in const [30, 60, 120, 300, 600, 1800])
                          SimpleDialogOption(
                            onPressed: () => Navigator.pop(ctx, s),
                            child: Text(Fmt.duration(Duration(seconds: s))),
                          ),
                      ],
                    ),
                  );
                  if (v != null && v >= MonitoringService.minIntervalSec) {
                    await repo.update(session.id, intervalSec: v);
                    bump();
                  }
                },
              ),
              FilterChip(
                avatar: const Icon(Icons.notifications_outlined, size: 18),
                label: const Text('اعلان'),
                selected: session.notify,
                onSelected: (v) async {
                  await repo.update(session.id, notify: v);
                  bump();
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.refresh, size: 18),
                label: const Text('بررسی اکنون'),
                onPressed: () async {
                  await ref.read(monitoringServiceProvider).checkSession(session);
                  bump();
                },
              ),
              ActionChip(
                avatar: const Icon(Icons.delete_outline, size: 18, color: AppColors.danger),
                label: const Text('حذف'),
                onPressed: () async {
                  if (await confirmDialog(
                    context,
                    title: 'حذف از مانیتورینگ',
                    message: 'تاریخچه پایش این دستگاه هم حذف می‌شود.',
                    danger: true,
                    confirm: 'حذف',
                  )) {
                    await repo.remove(session.id);
                    bump();
                  }
                },
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ResponseChart extends StatelessWidget {
  const _ResponseChart({required this.samples});
  final List<MonitoringEvent> samples;

  @override
  Widget build(BuildContext context) {
    if (samples.length < 2) {
      return const Center(
        child: Text(
          'داده کافی برای نمودار زمان پاسخ وجود ندارد',
          style: TextStyle(color: AppColors.muted, fontSize: 12),
        ),
      );
    }
    return Directionality(
      textDirection: TextDirection.ltr,
      child: BarChart(
        BarChartData(
          gridData: const FlGridData(show: false),
          borderData: FlBorderData(show: false),
          titlesData: FlTitlesData(
            topTitles: const AxisTitles(),
            rightTitles: const AxisTitles(),
            bottomTitles: const AxisTitles(),
            leftTitles: AxisTitles(
              sideTitles: SideTitles(
                showTitles: true,
                reservedSize: 34,
                getTitlesWidget: (v, m) =>
                    Text('${v.toInt()}ms', style: const TextStyle(fontSize: 9, color: AppColors.muted)),
              ),
            ),
          ),
          barGroups: [
            for (var i = 0; i < samples.length; i++)
              BarChartGroupData(
                x: i,
                barRods: [
                  BarChartRodData(
                    toY: samples[i].state == Availability.up
                        ? (samples[i].responseMs ?? 0).toDouble().clamp(1, 5000)
                        : 0,
                    color: samples[i].state == Availability.up ? AppColors.cyan : AppColors.danger,
                    width: 4,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
