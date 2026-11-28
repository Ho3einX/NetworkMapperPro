import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../devices/domain/device.dart';
import '../../devices/presentation/device_detail_screen.dart';
import '../../scan/presentation/scan_controller.dart';
import '../domain/topology_layout.dart';

class TopologyScreen extends ConsumerStatefulWidget {
  const TopologyScreen({super.key});
  @override
  ConsumerState<TopologyScreen> createState() => _TopologyScreenState();
}

class _TopologyScreenState extends ConsumerState<TopologyScreen> {
  static const _canvas = Size(1600, 1600);
  static const _center = Offset(800, 800);
  final _tc = TransformationController();
  final _manual = <int, Offset>{};
  final Set<DeviceCategory> _cats = {};
  bool? _online;
  String _q = '';
  bool _edit = false;
  int? _selected;
  bool _initialised = false;

  @override
  void dispose() {
    _tc.dispose();
    super.dispose();
  }

  void _fit(Size viewport) {
    final scale = (viewport.shortestSide / 900).clamp(0.3, 1.5);
    _tc.value = Matrix4.identity()
      ..translateByDouble(viewport.width / 2 - _center.dx * scale, viewport.height / 2 - _center.dy * scale, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  void _focus(Offset p, Size viewport) {
    const scale = 1.2;
    _tc.value = Matrix4.identity()
      ..translateByDouble(viewport.width / 2 - p.dx * scale, viewport.height / 2 - p.dy * scale, 0, 1)
      ..scaleByDouble(scale, scale, 1, 1);
  }

  @override
  Widget build(BuildContext context) {
    final key = ref.watch(networkSnapshotProvider).value?.networkKey;
    final all = (ref.watch(devicesProvider).value ?? const <Device>[])
        .where((d) => key == null || d.networkKey == key)
        .toList();
    final graph = layoutTopology(all, center: _center);
    bool visible(Device d) =>
        (d.isGateway || d.isSelf || _cats.isEmpty || _cats.contains(d.category)) &&
        (_online == null || d.isOnline == _online || d.isGateway || d.isSelf);
    final shown = all.where(visible).toList();
    Offset pos(Device d) => _manual[d.id] ?? graph.positions[d.id] ?? _center;
    final match = _q.isEmpty
        ? null
        : shown.where((d) => d.ip.contains(_q) || d.displayName.toLowerCase().contains(_q.toLowerCase())).firstOrNull;

    return Scaffold(
      appBar: AppBar(
        leading: drawerButton(context),
        title: const Text('نقشه شبکه'),
        actions: [
          IconButton(
            tooltip: _edit ? 'پایان ویرایش چیدمان' : 'جابه‌جایی گره‌ها',
            icon: Icon(_edit ? Icons.check : Icons.open_with),
            onPressed: () => setState(() => _edit = !_edit),
          ),
          IconButton(
            tooltip: 'بازنشانی چیدمان',
            icon: const Icon(Icons.restart_alt),
            onPressed: () => setState(() {
              _manual.clear();
              _initialised = false;
            }),
          ),
        ],
      ),
      body: all.isEmpty
          ? EmptyState(
              icon: Icons.hub_outlined,
              title: 'نقشه خالی است',
              message: 'پس از اسکن شبکه، دستگاه‌ها اینجا نمایش داده می‌شوند.',
              action: FilledButton(
                onPressed: () => ref.read(tabProvider.notifier).go(Tabs.scan),
                child: const Text('اسکن شبکه'),
              ),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(Gap.md, 0, Gap.md, 6),
                  child: TextField(
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'جستجوی دستگاه در نقشه',
                    ),
                    onChanged: (v) => setState(() => _q = v.trim()),
                    onSubmitted: (_) {
                      final size = context.size;
                      if (match != null && size != null) {
                        setState(() => _focus(pos(match), Size(size.width, size.height - 160)));
                      }
                    },
                  ),
                ),
                SizedBox(
                  height: 40,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: Gap.md),
                    children: [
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
                      for (final c in DeviceCategory.values) ...[
                        FilterChip(
                          avatar: Icon(c.icon, size: 16),
                          label: Text(c.label),
                          selected: _cats.contains(c),
                          onSelected: (v) => setState(() => v ? _cats.add(c) : _cats.remove(c)),
                        ),
                        const SizedBox(width: 6),
                      ],
                    ],
                  ),
                ),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, cons) {
                      if (!_initialised) {
                        _initialised = true;
                        WidgetsBinding.instance.addPostFrameCallback((_) => _fit(cons.biggest));
                      }
                      return Stack(
                        children: [
                          InteractiveViewer(
                            transformationController: _tc,
                            constrained: false,
                            minScale: 0.2,
                            maxScale: 3,
                            panEnabled: !_edit,
                            boundaryMargin: const EdgeInsets.all(600),
                            child: SizedBox.fromSize(
                              size: _canvas,
                              child: Stack(
                                children: [
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _BackdropPainter(
                                        center: _center,
                                        rings: graph.ringRadii,
                                        edges: [
                                          for (final e in graph.edges)
                                            if (shown.any((d) => d.id == e.fromId) && shown.any((d) => d.id == e.toId))
                                              (
                                                pos(all.firstWhere((d) => d.id == e.fromId)),
                                                pos(all.firstWhere((d) => d.id == e.toId)),
                                              ),
                                        ],
                                        dark: Theme.of(context).brightness == Brightness.dark,
                                      ),
                                    ),
                                  ),
                                  for (final d in shown)
                                    Positioned(
                                      left: pos(d).dx - 44,
                                      top: pos(d).dy - 34,
                                      child: GestureDetector(
                                        onTap: () => setState(() => _selected = d.id),
                                        onPanUpdate: _edit
                                            ? (u) => setState(() => _manual[d.id!] = pos(d) + u.delta)
                                            : null,
                                        child: _Node(
                                          device: d,
                                          selected: _selected == d.id,
                                          highlighted: match?.id == d.id,
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                          PositionedDirectional(
                            start: 12,
                            bottom: 12,
                            child: Column(
                              children: [
                                FloatingActionButton.small(
                                  heroTag: 'zin',
                                  onPressed: () => _tc.value = _tc.value.clone()..scaleByDouble(1.2, 1.2, 1, 1),
                                  child: const Icon(Icons.zoom_in),
                                ),
                                const SizedBox(height: 6),
                                FloatingActionButton.small(
                                  heroTag: 'zout',
                                  onPressed: () => _tc.value = _tc.value.clone()..scaleByDouble(1 / 1.2, 1 / 1.2, 1, 1),
                                  child: const Icon(Icons.zoom_out),
                                ),
                                const SizedBox(height: 6),
                                FloatingActionButton.small(
                                  heroTag: 'fit',
                                  onPressed: () => _fit(cons.biggest),
                                  child: const Icon(Icons.fit_screen),
                                ),
                              ],
                            ),
                          ),
                          const PositionedDirectional(end: 12, top: 8, child: _Legend()),
                          if (_selected != null)
                            Positioned(
                              left: 12,
                              right: 12,
                              bottom: 12,
                              child: _NodePanel(
                                device: all.where((d) => d.id == _selected).firstOrNull,
                                onClose: () => setState(() => _selected = null),
                              ),
                            ),
                        ],
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

class _Node extends StatelessWidget {
  const _Node({required this.device, required this.selected, required this.highlighted});
  final Device device;
  final bool selected;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final d = device;
    final color = d.isGateway
        ? AppColors.cyan
        : (d.isSelf ? AppColors.purple : (d.isOnline ? AppColors.blue : AppColors.muted));
    return SizedBox(
      width: 88,
      child: Column(
        children: [
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: d.isGateway ? 58 : 46,
            height: d.isGateway ? 58 : 46,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.18),
              shape: BoxShape.circle,
              border: Border.all(
                color: selected || highlighted ? AppColors.warning : color,
                width: selected || highlighted ? 3 : 1.5,
              ),
              boxShadow: [if (d.isOnline) BoxShadow(color: color.withValues(alpha: 0.35), blurRadius: 12)],
            ),
            child: Icon(d.category.icon, color: color, size: d.isGateway ? 28 : 22),
          ),
          const SizedBox(height: 3),
          Text(
            d.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 10.5),
            textAlign: TextAlign.center,
          ),
          Text(
            d.ip,
            maxLines: 1,
            style: AppTheme.mono.copyWith(fontSize: 9.5, color: AppColors.muted),
            textDirection: TextDirection.ltr,
          ),
        ],
      ),
    );
  }
}

class _BackdropPainter extends CustomPainter {
  _BackdropPainter({required this.center, required this.rings, required this.edges, required this.dark});
  final Offset center;
  final List<double> rings;
  final List<(Offset, Offset)> edges;
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = (dark ? Colors.white : Colors.black).withValues(alpha: 0.07);
    for (final r in rings) {
      canvas.drawCircle(center, r, ring);
    }
    final edge = Paint()
      ..strokeWidth = 2
      ..color = AppColors.purple.withValues(alpha: 0.8);
    for (final (a, b) in edges) {
      // Dashed line: logical default route, not a physical cable.
      final total = (b - a).distance;
      final dir = (b - a) / total;
      for (double t = 0; t < total; t += 10) {
        canvas.drawLine(a + dir * t, a + dir * (t + 5 > total ? total : t + 5), edge);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BackdropPainter old) => old.edges != edges || old.rings != rings || old.dark != dark;
}

class _Legend extends StatelessWidget {
  const _Legend();
  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 210),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('راهنما', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
              SizedBox(height: 4),
              Text('— — مسیر پیش‌فرض این دستگاه به گیت‌وی', style: TextStyle(fontSize: 11, color: AppColors.purple)),
              Text(
                'سایر دستگاه‌ها فقط دور گیت‌وی گروه‌بندی شده‌اند؛ اتصال فیزیکی (سوئیچ/اکسس‌پوینت) قابل تشخیص نیست و رسم نمی‌شود.',
                style: TextStyle(fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _NodePanel extends StatelessWidget {
  const _NodePanel({required this.device, required this.onClose});
  final Device? device;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final d = device;
    if (d == null) return const SizedBox.shrink();
    return Card(
      elevation: 6,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(d.category.icon, color: AppColors.blue),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(d.displayName, style: const TextStyle(fontWeight: FontWeight.w700)),
                ),
                IconButton(onPressed: onClose, icon: const Icon(Icons.close)),
              ],
            ),
            InfoRow('آی‌پی', d.ip, mono: true),
            InfoRow('وضعیت', d.isOnline ? 'آنلاین' : 'آفلاین'),
            InfoRow('نوع', d.category.label),
            InfoRow('آخرین مشاهده', Fmt.dateTime(d.lastSeen)),
            const SizedBox(height: 6),
            FilledButton.tonal(
              onPressed: () =>
                  Navigator.push(context, MaterialPageRoute(builder: (_) => DeviceDetailScreen(deviceId: d.id!))),
              child: const Text('جزئیات دستگاه'),
            ),
          ],
        ),
      ),
    );
  }
}
