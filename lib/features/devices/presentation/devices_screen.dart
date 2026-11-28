import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../scan/presentation/scan_controller.dart';
import '../domain/device.dart';
import 'device_detail_screen.dart';

class DevicesScreen extends ConsumerStatefulWidget {
  const DevicesScreen({super.key});
  @override
  ConsumerState<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends ConsumerState<DevicesScreen> {
  String _q = '';
  DeviceCategory? _cat;
  bool? _online;
  bool _favOnly = false;
  bool _currentNetworkOnly = true;

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(devicesProvider);
    final key = ref.watch(networkSnapshotProvider).value?.networkKey;

    return Scaffold(
      appBar: AppBar(leading: drawerButton(context), title: const Text('دستگاه‌ها')),
      body: all.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('خطا: $e')),
        data: (devices) {
          var list = devices;
          if (_currentNetworkOnly && key != null) list = list.where((d) => d.networkKey == key).toList();
          if (_cat != null) list = list.where((d) => d.category == _cat).toList();
          if (_online != null) list = list.where((d) => d.isOnline == _online).toList();
          if (_favOnly) list = list.where((d) => d.favorite).toList();
          if (_q.isNotEmpty) {
            final q = _q.toLowerCase();
            list = list
                .where(
                  (d) =>
                      d.ip.contains(q) ||
                      (d.hostname ?? '').toLowerCase().contains(q) ||
                      (d.customName ?? '').toLowerCase().contains(q) ||
                      (d.vendor ?? '').toLowerCase().contains(q) ||
                      (d.mac ?? '').contains(q),
                )
                .toList();
          }
          return Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, 8),
                child: TextField(
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'جستجو: آی‌پی، نام، سازنده…',
                  ),
                  onChanged: (v) => setState(() => _q = v.trim()),
                ),
              ),
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: Gap.md),
                  children: [
                    FilterChip(
                      label: const Text('فقط شبکه فعلی'),
                      selected: _currentNetworkOnly,
                      onSelected: (v) => setState(() => _currentNetworkOnly = v),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      label: const Text('آنلاین'),
                      selected: _online == true,
                      onSelected: (v) => setState(() => _online = v ? true : null),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      label: const Text('آفلاین'),
                      selected: _online == false,
                      onSelected: (v) => setState(() => _online = v ? false : null),
                    ),
                    const SizedBox(width: 6),
                    FilterChip(
                      label: const Text('نشان‌شده'),
                      selected: _favOnly,
                      onSelected: (v) => setState(() => _favOnly = v),
                    ),
                    const SizedBox(width: 6),
                    for (final c in DeviceCategory.values) ...[
                      ChoiceChip(
                        avatar: Icon(c.icon, size: 16),
                        label: Text(c.label),
                        selected: _cat == c,
                        onSelected: (v) => setState(() => _cat = v ? c : null),
                      ),
                      const SizedBox(width: 6),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: list.isEmpty
                    ? EmptyState(
                        icon: Icons.devices_other,
                        title: devices.isEmpty ? 'هنوز دستگاهی کشف نشده است' : 'دستگاهی با این فیلترها نیست',
                        message: devices.isEmpty ? 'از بخش اسکن شبکه یک اسکن اجرا کنید.' : null,
                        action: devices.isEmpty
                            ? FilledButton.icon(
                                onPressed: () => ref.read(tabProvider.notifier).go(Tabs.scan),
                                icon: const Icon(Icons.radar),
                                label: const Text('اسکن شبکه'),
                              )
                            : null,
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(Gap.md),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, i) => DeviceTile(device: list[i]),
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class DeviceTile extends StatelessWidget {
  const DeviceTile({super.key, required this.device});
  final Device device;

  @override
  Widget build(BuildContext context) {
    final d = device;
    return Card(
      child: ListTile(
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DeviceDetailScreen(deviceId: d.id!))),
        leading: Stack(
          clipBehavior: Clip.none,
          children: [
            CircleAvatar(
              backgroundColor: AppColors.blue.withValues(alpha: 0.15),
              child: Icon(d.category.icon, color: AppColors.blue),
            ),
            PositionedDirectional(
              end: -2,
              bottom: -2,
              child: Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  color: d.isOnline ? AppColors.success : AppColors.muted,
                  shape: BoxShape.circle,
                  border: Border.all(color: Theme.of(context).cardTheme.color ?? Colors.black, width: 2),
                ),
              ),
            ),
          ],
        ),
        title: Row(
          children: [
            Flexible(child: Text(d.displayName, maxLines: 1, overflow: TextOverflow.ellipsis)),
            if (d.favorite)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 4),
                child: Icon(Icons.star, size: 16, color: AppColors.warning),
              ),
            if (d.isGateway)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 6),
                child: Pill('گیت‌وی', color: AppColors.cyan),
              ),
            if (d.isSelf)
              const Padding(
                padding: EdgeInsetsDirectional.only(start: 6),
                child: Pill('این دستگاه', color: AppColors.purple),
              ),
          ],
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MonoText(d.ip, selectable: false, maxLines: 1),
            Text(
              '${d.category.label} • ${d.vendor ?? 'سازنده نامشخص'} • ${Fmt.ago(d.lastSeen)}',
              style: const TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ],
        ),
        trailing: Text(Fmt.ms(d.lastResponseMs), style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}
