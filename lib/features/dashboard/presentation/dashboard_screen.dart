import 'package:fl_chart/fl_chart.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../devices/domain/device.dart';
import '../../monitoring/domain/monitoring_models.dart';
import '../../monitoring/presentation/monitoring_screen.dart';
import '../../network/domain/network_snapshot.dart';
import '../../scan/domain/scan_models.dart';
import '../../scan/presentation/scan_controller.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final net = ref.watch(networkSnapshotProvider);
    final devices = ref.watch(devicesProvider).value ?? const <Device>[];
    final scans = ref.watch(scansProvider).value ?? const <ScanRecord>[];
    final sessions = ref.watch(monitoringSessionsProvider).value ?? const <MonitoringSession>[];
    final events = ref.watch(recentTransitionsProvider).value ?? const <MonitoringEvent>[];
    final scan = ref.watch(scanControllerProvider);

    final key = net.value?.networkKey;
    final here = key == null ? devices : devices.where((d) => d.networkKey == key).toList();
    final online = here.where((d) => d.isOnline).length;
    final latestNew = scans.isEmpty ? 0 : scans.first.newDevices;
    final wide = MediaQuery.sizeOf(context).width >= 700;

    return Scaffold(
      appBar: AppBar(
        leading: drawerButton(context),
        title: const Text('داشبورد'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'به‌روزرسانی',
            onPressed: () {
              ref.invalidate(networkSnapshotProvider);
              ref.read(networkDataVersionProvider.notifier).bump();
            },
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(networkSnapshotProvider);
          ref.read(networkDataVersionProvider.notifier).bump();
        },
        child: ListView(
          padding: const EdgeInsets.all(Gap.md),
          children: [
            _Hero(net: net, scanning: scan.running),
            const SizedBox(height: Gap.md),
            GridView.count(
              crossAxisCount: wide ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: wide ? 2.6 : 2.1,
              children: [
                StatTile(
                  label: 'دستگاه‌های کشف‌شده',
                  value: Fmt.fa(here.length),
                  icon: Icons.devices,
                  color: AppColors.blue,
                ),
                StatTile(
                  label: 'پاسخ‌دهنده (آخرین بررسی)',
                  value: Fmt.fa(online),
                  icon: Icons.wifi_tethering,
                  color: AppColors.success,
                ),
                StatTile(
                  label: 'جدید در آخرین اسکن',
                  value: Fmt.fa(latestNew),
                  icon: Icons.fiber_new,
                  color: AppColors.cyan,
                ),
                StatTile(
                  label: 'تحت پایش',
                  value: Fmt.fa(sessions.where((s) => s.active).length),
                  icon: Icons.monitor_heart,
                  color: AppColors.warning,
                ),
              ],
            ),
            const SizedBox(height: Gap.md),
            _NetworkCard(net: net),
            const SizedBox(height: Gap.md),
            _ActivityChart(scans: scans),
            const SizedBox(height: Gap.md),
            SectionCard(
              title: 'رویدادهای اخیر شبکه',
              icon: Icons.notifications_active_outlined,
              child: events.isEmpty
                  ? const Text(
                      'هنوز رویدادی ثبت نشده است. دستگاهی را به مانیتورینگ اضافه کنید.',
                      style: TextStyle(color: AppColors.muted),
                    )
                  : Column(
                      children: [
                        for (final e in events.take(6))
                          _EventTile(event: e, device: devices.where((d) => d.id == e.deviceId).firstOrNull),
                      ],
                    ),
            ),
            const SizedBox(height: Gap.md),
            SectionCard(
              title: 'آخرین اسکن‌ها',
              icon: Icons.history,
              trailing: TextButton(
                onPressed: () => ref.read(tabProvider.notifier).go(Tabs.history),
                child: const Text('همه'),
              ),
              child: scans.isEmpty
                  ? const Text('هنوز اسکنی انجام نشده است.', style: TextStyle(color: AppColors.muted))
                  : Column(
                      children: [
                        for (final s in scans.take(4))
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: Icon(
                              s.status == 'completed' ? Icons.task_alt : Icons.pause_circle_outline,
                              color: s.status == 'completed' ? AppColors.success : AppColors.warning,
                            ),
                            title: Text('${s.type.label} — ${Fmt.fa(s.hostsAlive)} دستگاه'),
                            subtitle: Text('${Fmt.dateTime(s.startedAt)}  •  ${Fmt.ltr(s.subnet)}'),
                            trailing: s.newDevices > 0
                                ? Pill('+${Fmt.fa(s.newDevices)} جدید', color: AppColors.cyan)
                                : null,
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Hero extends ConsumerWidget {
  const _Hero({required this.net, required this.scanning});
  final AsyncValue<NetworkSnapshot> net;
  final bool scanning;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final n = net.value;
    return Container(
      padding: const EdgeInsets.all(Gap.lg),
      decoration: BoxDecoration(
        gradient: AppColors.headerGradient,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: AppColors.cyan.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(n?.transport == 'ethernet' ? Icons.settings_ethernet : Icons.wifi, color: AppColors.cyan),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  n == null
                      ? 'در حال خواندن شبکه…'
                      : (n.ssid ?? (n.connected ? 'شبکه ${n.transportLabel}' : 'اتصال برقرار نیست')),
                  style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
                ),
              ),
              Pill(
                n?.connected == true ? 'متصل' : 'قطع',
                color: n?.connected == true ? AppColors.success : AppColors.danger,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            n?.subnet == null ? 'زیرشبکه نامشخص' : 'زیرشبکه ${Fmt.ltr(n!.subnet!.cidr)}',
            style: const TextStyle(color: Colors.white70),
          ),
          const SizedBox(height: Gap.md),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              style: FilledButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
              onPressed: scanning || !(n?.scannable ?? false)
                  ? null
                  : () {
                      ref.read(tabProvider.notifier).go(Tabs.scan);
                      ref.read(scanControllerProvider.notifier).start(ScanType.quick);
                    },
              icon: scanning
                  ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.radar),
              label: Text(scanning ? 'در حال اسکن…' : 'شروع اسکن شبکه'),
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkCard extends ConsumerWidget {
  const _NetworkCard({required this.net});
  final AsyncValue<NetworkSnapshot> net;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SectionCard(
      title: 'اطلاعات شبکه',
      icon: Icons.info_outline,
      child: net.when(
        loading: () => const LinearProgressIndicator(),
        error: (e, _) => Text('خطا: $e'),
        data: (n) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InfoRow('نوع اتصال', n.transportLabel),
            InfoRow('نام شبکه (SSID)', n.ssid ?? Fmt.unavailable, mono: n.ssid != null),
            if (n.ssidNeedsPermission)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  icon: const Icon(Icons.location_on_outlined, size: 18),
                  label: const Text('نمایش SSID (اندروید برای آن مجوز موقعیت می‌خواهد)'),
                  onPressed: () async {
                    await ref.read(networkInfoServiceProvider).requestSsidPermission();
                    ref.invalidate(networkSnapshotProvider);
                  },
                ),
              ),
            InfoRow('آی‌پی محلی', n.ip ?? Fmt.unavailable, mono: n.ip != null, copyable: n.ip != null),
            InfoRow('گیت‌وی', n.gateway ?? Fmt.unavailable, mono: n.gateway != null),
            InfoRow(
              'ماسک زیرشبکه',
              n.mask == null ? Fmt.unavailable : '${n.mask} (/${n.prefixLength})',
              mono: n.mask != null,
            ),
            InfoRow(
              'DNS',
              n.dnsServers.isEmpty ? Fmt.unavailable : n.dnsServers.join('  '),
              mono: n.dnsServers.isNotEmpty,
            ),
            if (n.privateDnsActive == true) const InfoRow('DNS خصوصی', 'فعال (DoT)'),
            if (n.interfaceName != null) InfoRow('رابط', n.interfaceName!, mono: true),
          ],
        ),
      ),
    );
  }
}

class _ActivityChart extends StatelessWidget {
  const _ActivityChart({required this.scans});
  final List<ScanRecord> scans;

  @override
  Widget build(BuildContext context) {
    final data = scans.where((s) => s.status == 'completed').take(12).toList().reversed.toList();
    return SectionCard(
      title: 'فعالیت: دستگاه‌های پاسخ‌دهنده در هر اسکن',
      icon: Icons.show_chart,
      child: SizedBox(
        height: 170,
        child: data.length < 2
            ? const Center(
                child: Text('برای نمودار حداقل دو اسکن کامل لازم است.', style: TextStyle(color: AppColors.muted)),
              )
            : Directionality(
                textDirection: TextDirection.ltr,
                child: LineChart(
                  LineChartData(
                    minY: 0,
                    gridData: FlGridData(
                      drawVerticalLine: false,
                      getDrawingHorizontalLine: (_) =>
                          FlLine(color: AppColors.muted.withValues(alpha: 0.15), strokeWidth: 1),
                    ),
                    borderData: FlBorderData(show: false),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(),
                      rightTitles: const AxisTitles(),
                      bottomTitles: const AxisTitles(),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          reservedSize: 28,
                          getTitlesWidget: (v, m) =>
                              Text(Fmt.fa(v.toInt()), style: const TextStyle(fontSize: 10, color: AppColors.muted)),
                        ),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (var i = 0; i < data.length; i++) FlSpot(i.toDouble(), data[i].hostsAlive.toDouble()),
                        ],
                        isCurved: true,
                        preventCurveOverShooting: true,
                        color: AppColors.cyan,
                        barWidth: 3,
                        dotData: const FlDotData(show: true),
                        belowBarData: BarAreaData(show: true, color: AppColors.cyan.withValues(alpha: 0.12)),
                      ),
                    ],
                  ),
                ),
              ),
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.event, this.device});
  final MonitoringEvent event;
  final Device? device;

  @override
  Widget build(BuildContext context) {
    final up = event.state == Availability.up;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(
        up ? Icons.arrow_circle_up : Icons.arrow_circle_down,
        color: up ? AppColors.success : AppColors.danger,
      ),
      title: Text('${device?.displayName ?? 'دستگاه #${event.deviceId}'} ${up ? 'در دسترس شد' : 'از دسترس خارج شد'}'),
      subtitle: Text(
        '${Fmt.dateTime(event.ts)}${event.outageMs != null ? ' • قطعی تقریبی ${Fmt.duration(Duration(milliseconds: event.outageMs!))}' : ''}',
      ),
    );
  }
}
