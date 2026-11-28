import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/shell.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/widgets/common.dart';
import '../domain/http_models.dart';
import 'browser_tab.dart';
import 'collections_tab.dart';
import 'history_tab.dart';
import 'interceptor_tab.dart';
import 'repeater_tab.dart';
import 'sessions_tab.dart';
import 'web_tester_providers.dart';

/// Authorized web security testing workbench: browser, HTTP history, interceptor,
/// repeater, sessions and collections. Only the app's own WebView traffic and
/// manually created requests are ever inspected.
class WebTesterScreen extends ConsumerStatefulWidget {
  const WebTesterScreen({super.key});
  @override
  ConsumerState<WebTesterScreen> createState() => _WebTesterScreenState();
}

class _WebTesterScreenState extends ConsumerState<WebTesterScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 6, vsync: this, initialIndex: ref.read(webTabProvider));

  @override
  void initState() {
    super.initState();
    _tabs.addListener(() {
      if (!_tabs.indexIsChanging && ref.read(webTabProvider) != _tabs.index) {
        ref.read(webTabProvider.notifier).go(_tabs.index);
      }
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(webTabProvider, (_, i) {
      if (_tabs.index != i) _tabs.animateTo(i);
    });
    final cap = ref.watch(webCaptureProvider);
    return Scaffold(
      appBar: AppBar(
        leading: drawerButton(context),
        title: const Text('وب تستر'),
        bottom: TabBar(
          controller: _tabs,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          tabs: const [
            Tab(text: 'مرورگر'),
            Tab(text: 'تاریخچه HTTP'),
            Tab(text: 'اینترسپتور'),
            Tab(text: 'ریپیتر'),
            Tab(text: 'جلسات'),
            Tab(text: 'مجموعه‌ها'),
          ],
        ),
      ),
      body: Column(
        children: [
          ListenableBuilder(
            listenable: cap,
            builder: (context, _) =>
                _SessionBar(session: cap.session, intercept: cap.interceptEnabled, pending: cap.pending.length),
          ),
          Expanded(
            child: TabBarView(
              controller: _tabs,
              physics: const NeverScrollableScrollPhysics(), // the WebView needs horizontal gestures
              children: [
                BrowserTab(capture: cap),
                const HistoryTab(),
                InterceptorTab(capture: cap),
                RepeaterTabView(capture: cap),
                SessionsTab(capture: cap),
                const CollectionsTab(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SessionBar extends ConsumerWidget {
  const _SessionBar({required this.session, required this.intercept, required this.pending});
  final WebSession? session;
  final bool intercept;
  final int pending;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = session;
    final color = s == null ? AppColors.muted : (s.capturing ? AppColors.success : AppColors.warning);
    return Material(
      color: color.withValues(alpha: 0.10),
      child: InkWell(
        onTap: () => ref.read(webTabProvider.notifier).go(s == null ? WebTabs.sessions : WebTabs.sessions),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Icon(s == null ? Icons.shield_outlined : Icons.shield, color: color, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: s == null
                    ? const Text('جلسه آزمونی فعال نیست — چیزی ثبت نمی‌شود', style: TextStyle(fontSize: 12.5))
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${s.name} • ${s.status.label}',
                            style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          Text(
                            'محدوده: ${s.scope.rules.map((r) => r.display).join('  ')}',
                            textDirection: TextDirection.ltr,
                            style: AppTheme.mono.copyWith(fontSize: 11),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
              ),
              if (intercept)
                Pill(pending > 0 ? 'متوقف: $pending' : 'رهگیری', color: AppColors.danger, icon: Icons.pan_tool_alt),
            ],
          ),
        ),
      ),
    );
  }
}
