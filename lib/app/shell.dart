import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import '../core/providers.dart';
import '../core/theme/app_theme.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/devices/presentation/devices_screen.dart';
import '../features/history/presentation/history_screen.dart';
import '../features/monitoring/presentation/monitoring_screen.dart';
import '../features/scan/presentation/scan_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/topology/presentation/topology_screen.dart';
import '../features/web_tester/presentation/web_tester_screen.dart';

/// Tab indices for cross-screen navigation.
class Tabs {
  Tabs._();
  static const dashboard = 0,
      scan = 1,
      topology = 2,
      devices = 3,
      monitoring = 4,
      webTester = 5,
      history = 6,
      settings = 7;
}

class _Dest {
  const _Dest(this.label, this.icon, this.selected);
  final String label;
  final IconData icon;
  final IconData selected;
}

const _dests = [
  _Dest('داشبورد', Icons.space_dashboard_outlined, Icons.space_dashboard),
  _Dest('اسکن شبکه', Icons.radar_outlined, Icons.radar),
  _Dest('نقشه شبکه', Icons.hub_outlined, Icons.hub),
  _Dest('دستگاه‌ها', Icons.devices_other_outlined, Icons.devices_other),
  _Dest('مانیتورینگ', Icons.monitor_heart_outlined, Icons.monitor_heart),
  _Dest('وب تستر', Icons.travel_explore_outlined, Icons.travel_explore),
  _Dest('تاریخچه', Icons.history_outlined, Icons.history),
  _Dest('تنظیمات', Icons.settings_outlined, Icons.settings),
];

/// Phone: bottom bar with the five most-used sections + a navigation drawer with all
/// eight. Tablet (≥ 840 dp): a navigation rail with all eight.
/// Tabs are built on first visit and kept alive (IndexedStack) so the browser keeps its page.
class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});
  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell> with WidgetsBindingObserver {
  final _visited = <int>{};
  static const _bottom = [Tabs.dashboard, Tabs.scan, Tabs.topology, Tabs.devices, Tabs.webTester];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => ref.read(monitoringServiceProvider).start());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Monitoring is foreground-only by design (see docs/LIMITATIONS.md).
    ref.read(monitoringServiceProvider).setForeground(state == AppLifecycleState.resumed);
  }

  static Widget _tab(int i) => switch (i) {
    Tabs.dashboard => const DashboardScreen(),
    Tabs.scan => const ScanScreen(),
    Tabs.topology => const TopologyScreen(),
    Tabs.devices => const DevicesScreen(),
    Tabs.monitoring => const MonitoringScreen(),
    Tabs.webTester => const WebTesterScreen(),
    Tabs.history => const HistoryScreen(),
    _ => const SettingsScreen(),
  };

  @override
  Widget build(BuildContext context) {
    final index = ref.watch(tabProvider);
    _visited.add(index);
    final wide = MediaQuery.sizeOf(context).width >= 840;
    final go = ref.read(tabProvider.notifier).go;
    final body = IndexedStack(
      index: index,
      children: [for (var i = 0; i < _dests.length; i++) _visited.contains(i) ? _tab(i) : const SizedBox.shrink()],
    );

    if (wide) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: index,
              onDestinationSelected: go,
              labelType: NavigationRailLabelType.all,
              leading: const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: _Logo()),
              destinations: [
                for (final d in _dests)
                  NavigationRailDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
              ],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }

    final bottomIndex = _bottom.indexOf(index);
    return Scaffold(
      key: shellScaffoldKey,
      drawer: NavigationDrawer(
        selectedIndex: index,
        onDestinationSelected: (i) {
          Navigator.pop(context);
          go(i);
        },
        children: [
          const Padding(padding: EdgeInsets.fromLTRB(24, 24, 24, 16), child: _Logo(expanded: true)),
          for (final d in _dests)
            NavigationDrawerDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selected), label: Text(d.label)),
          const Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'فقط برای شبکه‌ها و سایت‌هایی که مالک آن هستید یا مجوز آزمون آن را دارید.',
              style: TextStyle(fontSize: 12, color: AppColors.muted),
            ),
          ),
        ],
      ),
      body: body,
      bottomNavigationBar: NavigationBar(
        selectedIndex: bottomIndex == -1 ? 0 : bottomIndex,
        indicatorColor: bottomIndex == -1 ? Colors.transparent : null,
        onDestinationSelected: (i) => go(_bottom[i]),
        destinations: [
          for (final i in _bottom)
            NavigationDestination(
              icon: Icon(_dests[i].icon),
              selectedIcon: Icon(_dests[i].selected),
              label: _dests[i].label,
            ),
        ],
      ),
    );
  }
}

class _Logo extends StatelessWidget {
  const _Logo({this.expanded = false});
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final icon = SvgPicture.asset(
      'assets/images/logo.svg',
      width: 40,
      height: 40,
      semanticsLabel: 'Network Mapper Pro',
    );
    if (!expanded) return icon;
    return Row(
      children: [
        icon,
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('نقشه‌بردار شبکه', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
              Text('Network Mapper Pro', style: TextStyle(fontSize: 12, color: AppColors.muted)),
            ],
          ),
        ),
      ],
    );
  }
}

/// Key of the phone shell Scaffold (owns the navigation drawer).
final shellScaffoldKey = GlobalKey<ScaffoldState>();

/// AppBar leading button that opens the drawer on phones (null on tablets).
Widget? drawerButton(BuildContext context) {
  if (MediaQuery.sizeOf(context).width >= 840) return null;
  return IconButton(
    icon: const Icon(Icons.menu),
    tooltip: 'منو',
    onPressed: () => shellScaffoldKey.currentState?.openDrawer(),
  );
}
