import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/providers.dart';
import '../../../core/settings/app_settings.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../web_tester/presentation/web_tester_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(effectiveSettingsProvider);
    final ctl = ref.read(settingsProvider.notifier);
    void save(AppSettings n) => ctl.save(n);

    Widget slider(
      String label,
      int value,
      int min,
      int max,
      int div,
      String Function(int) fmt,
      void Function(int) set,
    ) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('$label: ${fmt(value)}'),
        Slider(
          value: value.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: div,
          onChanged: (v) => set(v.round()),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(leading: drawerButton(context), title: const Text('تنظیمات')),
      body: ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          SectionCard(
            title: 'ظاهر',
            icon: Icons.palette_outlined,
            child: SegmentedButton<ThemeMode>(
              segments: const [
                ButtonSegment(value: ThemeMode.dark, label: Text('تیره'), icon: Icon(Icons.dark_mode)),
                ButtonSegment(value: ThemeMode.light, label: Text('روشن'), icon: Icon(Icons.light_mode)),
                ButtonSegment(value: ThemeMode.system, label: Text('سیستم'), icon: Icon(Icons.brightness_auto)),
              ],
              selected: {s.themeMode},
              onSelectionChanged: (v) => save(s.copyWith(themeMode: v.first)),
            ),
          ),
          const SizedBox(height: Gap.md),
          SectionCard(
            title: 'اسکن شبکه',
            icon: Icons.radar,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                slider(
                  'حداکثر اتصال هم‌زمان',
                  s.scanSocketBudget,
                  16,
                  256,
                  15,
                  (v) => Fmt.fa(v),
                  (v) => save(s.copyWith(scanSocketBudget: v)),
                ),
                slider(
                  'مهلت هر اتصال',
                  s.scanTimeoutMs,
                  200,
                  3000,
                  28,
                  Fmt.ms,
                  (v) => save(s.copyWith(scanTimeoutMs: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('دریافت نام میزبان (DNS معکوس)'),
                  value: s.resolveHostnames,
                  onChanged: (v) => save(s.copyWith(resolveHostnames: v)),
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          SectionCard(
            title: 'مانیتورینگ',
            icon: Icons.monitor_heart_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                slider(
                  'فاصله پیش‌فرض بررسی',
                  s.monitoringIntervalSec,
                  30,
                  1800,
                  59,
                  (v) => Fmt.duration(Duration(seconds: v)),
                  (v) => save(s.copyWith(monitoringIntervalSec: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('اعلان تغییر وضعیت'),
                  value: s.notifications,
                  onChanged: (v) async {
                    save(s.copyWith(notifications: v));
                    if (v) await ref.read(notificationServiceProvider).requestPermission();
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          SectionCard(
            title: 'وب تستر: ذخیره‌سازی و حریم خصوصی',
            icon: Icons.privacy_tip_outlined,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('حذف اطلاعات حساس (Redaction)'),
                  subtitle: const Text('Authorization، Cookie، Set-Cookie، رمزها و توکن‌ها قبل از ذخیره حذف می‌شوند'),
                  value: s.redactSensitive,
                  onChanged: (v) async {
                    if (!v &&
                        !await confirmDialog(
                          context,
                          title: 'غیرفعال کردن حذف اطلاعات حساس',
                          message: 'در این حالت توکن‌ها و رمزهای سایت‌های مجاز روی این دستگاه ذخیره می‌شوند. فقط برای آزمون مجاز و موقت توصیه می‌شود.',
                          danger: true,
                          confirm: 'غیرفعال شود',
                        )) {
                      return;
                    }
                    save(s.copyWith(redactSensitive: v));
                  },
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ذخیره بدنه درخواست‌ها'),
                  value: s.saveRequestBodies,
                  onChanged: (v) => save(s.copyWith(saveRequestBodies: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ذخیره بدنه پاسخ‌ها'),
                  value: s.saveResponseBodies,
                  onChanged: (v) => save(s.copyWith(saveResponseBodies: v)),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('ذخیره کوکی‌ها'),
                  subtitle: const Text('خاموش: هدر Cookie ذخیره نمی‌شود و از Set-Cookie فقط ویژگی‌ها می‌ماند'),
                  value: s.storeCookies,
                  onChanged: (v) => save(s.copyWith(storeCookies: v)),
                ),
                slider(
                  'حداکثر حجم بدنه ذخیره‌شده',
                  s.maxBodyKb,
                  16,
                  2048,
                  127,
                  (v) => Fmt.bytes(v * 1024),
                  (v) => save(s.copyWith(maxBodyKb: v)),
                ),
                slider(
                  'مهلت ایمن اینترسپتور',
                  s.interceptTimeoutSec,
                  5,
                  120,
                  23,
                  (v) => '${Fmt.fa(v)} ثانیه',
                  (v) => save(s.copyWith(interceptTimeoutSec: v)),
                ),
                slider(
                  'مهلت درخواست ریپیتر',
                  s.repeaterTimeoutSec,
                  5,
                  120,
                  23,
                  (v) => '${Fmt.fa(v)} ثانیه',
                  (v) => save(s.copyWith(repeaterTimeoutSec: v)),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
                  icon: const Icon(Icons.delete_forever),
                  label: const Text('حذف همه داده‌های وب تستر'),
                  onPressed: () async {
                    if (await confirmDialog(
                      context,
                      title: 'حذف همه داده‌های وب تستر',
                      message: 'همه جلسات، درخواست‌ها، پاسخ‌ها، مجموعه‌ها و یافته‌ها برای همیشه حذف می‌شوند.',
                      danger: true,
                      confirm: 'حذف همه',
                    )) {
                      await ref.read(webRepositoryProvider).deleteAll();
                      ref.read(webCaptureProvider).setSession(null);
                      ref.read(webDataVersionProvider.notifier).bump();
                      if (context.mounted) showSnack(context, 'داده‌های وب تستر حذف شد');
                    }
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: Gap.md),
          SectionCard(
            title: 'داده‌های شبکه',
            icon: Icons.storage,
            child: OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.danger),
              icon: const Icon(Icons.delete_sweep),
              label: const Text('حذف همه اسکن‌ها، دستگاه‌ها و تاریخچه پایش'),
              onPressed: () async {
                if (await confirmDialog(
                  context,
                  title: 'حذف داده‌های شبکه',
                  message: 'این عمل قابل بازگشت نیست.',
                  danger: true,
                  confirm: 'حذف',
                )) {
                  await ref.read(scanRepositoryProvider).deleteAllNetworkData();
                  ref.read(networkDataVersionProvider.notifier).bump();
                  if (context.mounted) showSnack(context, 'داده‌های شبکه حذف شد');
                }
              },
            ),
          ),
          const SizedBox(height: Gap.md),
          const SectionCard(
            title: 'درباره و استفاده مجاز',
            icon: Icons.verified_user_outlined,
            child: Text(
              'نقشه‌بردار شبکه حرفه‌ای ابزاری محلی و آفلاین است: بدون سرور ابری، بدون تله‌متری و بدون ارسال خودکار داده. '
              'وب تستر فقط ترافیک مرورگر داخلی خود برنامه و درخواست‌های دستی شما را بررسی می‌کند؛ ترافیک سایر برنامه‌ها را شنود نمی‌کند، '
              'گواهی نصب نمی‌کند و اعتبارسنجی TLS را غیرفعال نمی‌کند. فقط شبکه‌ها و سایت‌هایی را آزمایش کنید که مالک آن هستید یا مجوز کتبی دارید.\n\n'
              'Network Mapper Pro v1.0.0 — MIT License',
              style: TextStyle(height: 1.7),
            ),
          ),
        ],
      ),
    );
  }
}
