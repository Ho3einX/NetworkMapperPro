import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/net/ipv4.dart';
import '../../../core/net/port_services.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../data/discovery_service.dart';
import '../domain/scan_models.dart';
import 'scan_controller.dart';

class ScanScreen extends ConsumerStatefulWidget {
  const ScanScreen({super.key});
  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  ScanType _type = ScanType.quick;
  final _targets = TextEditingController();
  final _ports = TextEditingController();
  bool _authorized = false;

  @override
  void dispose() {
    _targets.dispose();
    _ports.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final ctl = ref.read(scanControllerProvider.notifier);
    if (_type != ScanType.custom) {
      await ctl.start(_type);
      return;
    }
    List<String> targets;
    List<int>? ports;
    try {
      targets = parseTargets(_targets.text, maxHosts: 1024);
      if (_ports.text.trim().isNotEmpty) ports = PortServices.parse(_ports.text);
      if (ports != null && ports.length > 32) throw ArgumentError('حداکثر ۳۲ پورت برای کشف میزبان');
    } catch (e) {
      showSnack(context, 'ورودی نامعتبر: ${e is FormatException ? e.message : e}', error: true);
      return;
    }
    final nonPrivate = targets.where((t) => !Ipv4.isPrivate(t)).toList();
    if (nonPrivate.isNotEmpty) {
      showSnack(context, 'اسکن آدرس‌های عمومی مجاز نیست: ${nonPrivate.first}', error: true);
      return;
    }
    if (!_authorized) {
      showSnack(context, 'ابتدا تأیید کنید که مجوز اسکن این اهداف را دارید', error: true);
      return;
    }
    final ok = await confirmDialog(
      context,
      title: 'تأیید اسکن سفارشی',
      message:
          '${Fmt.fa(targets.length)} آدرس بررسی می‌شود. فقط شبکه‌هایی را اسکن کنید که مالک آن هستید یا مجوز کتبی دارید.',
      confirm: 'شروع اسکن',
    );
    if (ok) await ctl.start(ScanType.custom, customTargets: targets, customPorts: ports);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(scanControllerProvider);
    final net = ref.watch(networkSnapshotProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(leading: drawerButton(context), title: const Text('اسکن شبکه')),
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          net.when(
            loading: () => const LinearProgressIndicator(),
            error: (e, _) => Banner2(text: 'خطا در خواندن شبکه: $e', color: AppColors.danger),
            data: (n) => SectionCard(
              title: 'شبکه هدف',
              icon: Icons.lan,
              trailing: IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'به‌روزرسانی',
                onPressed: () => ref.invalidate(networkSnapshotProvider),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  InfoRow('زیرشبکه', n.subnet?.cidr ?? Fmt.unavailable, mono: n.subnet != null),
                  if (n.subnet != null && n.subnet!.prefix < 24)
                    InfoRow(
                      'محدوده اسکن',
                      '${n.subnet!.clampAround(n.ip!).cidr} (محدود به ‎/24 اطراف دستگاه)',
                      mono: true,
                    ),
                  InfoRow('آی‌پی این دستگاه', n.ip ?? Fmt.unavailable, mono: n.ip != null),
                  InfoRow('گیت‌وی', n.gateway ?? Fmt.unavailable, mono: n.gateway != null),
                  if (!n.scannable) ...[
                    const SizedBox(height: 8),
                    const Banner2(
                      text: 'اسکن فقط روی شبکه محلی خصوصی (وای‌فای یا اترنت) ممکن است. شبکه فعلی قابل اسکن نیست.',
                      color: AppColors.warning,
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: Gap.md),
          SectionCard(
            title: 'نوع اسکن',
            icon: Icons.tune,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SegmentedButton<ScanType>(
                  segments: [for (final t in ScanType.values) ButtonSegment(value: t, label: Text(t.label))],
                  selected: {_type},
                  onSelectionChanged: state.running ? null : (s) => setState(() => _type = s.first),
                ),
                const SizedBox(height: 10),
                Text(switch (_type) {
                  ScanType.quick =>
                    'بررسی ${Fmt.fa(PortServices.discoveryQuick.length)} پورت رایج برای هر آدرس با مهلت کوتاه.',
                  ScanType.standard =>
                    'بررسی ${Fmt.fa(PortServices.discoveryStandard.length)} پورت رایج با مهلت کامل؛ کندتر ولی دقیق‌تر.',
                  ScanType.custom => 'آدرس، بازه یا CIDR دلخواه در شبکه خصوصی (حداکثر ۱۰۲۴ آدرس).',
                }, style: theme.textTheme.bodySmall?.copyWith(color: AppColors.muted)),
                if (_type == ScanType.custom) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _targets,
                    textDirection: TextDirection.ltr,
                    style: AppTheme.mono,
                    decoration: const InputDecoration(labelText: 'اهداف', hintText: '192.168.1.10-50, 192.168.1.0/28'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _ports,
                    textDirection: TextDirection.ltr,
                    style: AppTheme.mono,
                    decoration: const InputDecoration(labelText: 'پورت‌های کشف (اختیاری)', hintText: '80, 443, 22'),
                  ),
                  CheckboxListTile(
                    contentPadding: EdgeInsets.zero,
                    value: _authorized,
                    onChanged: (v) => setState(() => _authorized = v ?? false),
                    title: const Text('مالک این شبکه هستم یا مجوز اسکن آن را دارم'),
                  ),
                ],
                const SizedBox(height: 12),
                if (state.running)
                  OutlinedButton.icon(
                    onPressed: ref.read(scanControllerProvider.notifier).cancel,
                    icon: const Icon(Icons.stop_circle_outlined),
                    label: const Text('توقف اسکن'),
                  )
                else
                  FilledButton.icon(
                    onPressed: (net.value?.scannable ?? false) ? _start : null,
                    icon: const Icon(Icons.radar),
                    label: const Text('شروع اسکن شبکه'),
                  ),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          if (state.error != null) ...[
            Banner2(text: state.error!, color: AppColors.danger, icon: Icons.error_outline),
            const SizedBox(height: Gap.md),
          ],
          if (state.running && state.progress != null) _ProgressCard(progress: state.progress!),
          if (!state.running && state.alive != null) _ResultCard(state: state),
          const SizedBox(height: Gap.md),
          const Banner2(
            color: AppColors.cyan,
            text:
                'روش کشف: اتصال TCP به چند پورت رایج. پاسخ «اتصال برقرار شد» یا «رد اتصال (RST)» یعنی دستگاه روشن است. '
                'دستگاه‌هایی که همه بسته‌ها را بی‌پاسخ می‌گذارند (مثلاً برخی گوشی‌ها در حالت خواب) دیده نمی‌شوند.',
          ),
        ],
      ),
    );
  }
}

class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.progress});
  final DiscoveryProgress progress;

  @override
  Widget build(BuildContext context) {
    final found = progress.found;
    return SectionCard(
      title: progress.phase.label,
      icon: Icons.sync,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LinearProgressIndicator(
            value: progress.phase == DiscoveryPhase.probing ? progress.fraction : null,
            minHeight: 6,
            borderRadius: BorderRadius.circular(4),
          ),
          const SizedBox(height: 8),
          Text('${Fmt.fa(progress.done)} از ${Fmt.fa(progress.total)} آدرس — ${Fmt.fa(found.length)} دستگاه پاسخ داد'),
          const SizedBox(height: 8),
          for (final h in found.take(50))
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.check_circle, color: AppColors.success, size: 20),
              title: MonoText(h.ip, selectable: false, maxLines: 1),
              subtitle: MonoText(
                h.method,
                selectable: false,
                maxLines: 1,
                style: const TextStyle(color: AppColors.muted, fontSize: 11),
              ),
              trailing: Text(Fmt.ms(h.responseMs)),
            ),
        ],
      ),
    );
  }
}

class _ResultCard extends ConsumerWidget {
  const _ResultCard({required this.state});
  final ScanState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return SectionCard(
      title: state.cancelled ? 'اسکن متوقف شد (نتایج ناقص)' : 'اسکن کامل شد',
      icon: state.cancelled ? Icons.pause_circle : Icons.task_alt,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: StatTile(
                  label: 'دستگاه پاسخ‌دهنده',
                  value: Fmt.fa(state.alive),
                  icon: Icons.devices,
                  color: AppColors.success,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: StatTile(
                  label: 'دستگاه جدید',
                  value: Fmt.fa(state.newDevices),
                  icon: Icons.fiber_new,
                  color: AppColors.cyan,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          if (state.macAvailable == false)
            const Banner2(
              color: AppColors.warning,
              text:
                  'آدرس MAC در دسترس نیست: اندروید ۱۰ به بعد خواندن جدول ARP را برای برنامه‌ها مسدود کرده است. '
                  'بنابراین سازنده (Vendor) دستگاه‌ها هم مشخص نمی‌شود و حدس زده نمی‌شود.',
            ),
          if (state.unresponsive.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              shape: const Border(),
              title: Text('${Fmt.fa(state.unresponsive.length)} آدرس پاسخ نداد'),
              subtitle: const Text(
                'احتمالاً آزاد هستند؛ ولی ممکن است دستگاهی خاموش باشد یا به بسته‌ها پاسخ ندهد. پیش از استفاده بررسی کنید.',
                style: TextStyle(fontSize: 12),
              ),
              children: [
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final ip in state.unresponsive.take(300)) Pill(ip, color: AppColors.muted, mono: true),
                    ],
                  ),
                ),
              ],
            ),
          const SizedBox(height: 8),
          FilledButton.tonalIcon(
            onPressed: () => ref.read(tabProvider.notifier).go(Tabs.devices),
            icon: const Icon(Icons.devices_other),
            label: const Text('مشاهده دستگاه‌ها'),
          ),
        ],
      ),
    );
  }
}
