import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../reports/data/export_service.dart';
import '../data/web_repository.dart';
import '../domain/http_models.dart';
import 'collections_tab.dart';
import 'request_detail_screen.dart';
import 'web_tester_providers.dart';

class HistoryTab extends ConsumerStatefulWidget {
  const HistoryTab({super.key});
  @override
  ConsumerState<HistoryTab> createState() => _HistoryTabState();
}

class _HistoryTabState extends ConsumerState<HistoryTab> {
  final _selected = <int>{};
  bool get _selecting => _selected.isNotEmpty;

  static const _contentTypes = {
    'json': 'JSON',
    'html': 'HTML',
    'javascript': 'JS',
    'css': 'CSS',
    'image': 'تصویر',
    'text': 'متن',
    'xml': 'XML',
  };

  @override
  Widget build(BuildContext context) {
    final f = ref.watch(historyFilterProvider);
    final setF = ref.read(historyFilterProvider.notifier).set;
    final items = ref.watch(historyProvider);
    final hosts = ref.watch(historyHostsProvider).value ?? const <String>[];
    final sessions = ref.watch(webSessionsProvider).value ?? const <WebSession>[];

    return Column(
      children: [
        if (_selecting)
          Material(
            color: Theme.of(context).colorScheme.primaryContainer,
            child: Row(
              children: [
                IconButton(icon: const Icon(Icons.close), onPressed: () => setState(_selected.clear)),
                Text('${Fmt.fa(_selected.length)} مورد انتخاب شده'),
                const Spacer(),
                IconButton(
                  tooltip: 'خروجی JSON',
                  icon: const Icon(Icons.ios_share),
                  onPressed: () => _exportSelected(items.value ?? const []),
                ),
                IconButton(
                  tooltip: 'ذخیره در مجموعه',
                  icon: const Icon(Icons.bookmark_add_outlined),
                  onPressed: () => _saveSelected(items.value ?? const []),
                ),
                IconButton(
                  tooltip: 'حذف',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () async {
                    if (await confirmDialog(
                      context,
                      title: 'حذف موارد انتخابی',
                      message: 'درخواست‌ها و پاسخ‌های انتخابی حذف می‌شوند.',
                      danger: true,
                      confirm: 'حذف',
                    )) {
                      await ref.read(webRepositoryProvider).deleteRequests(_selected);
                      setState(_selected.clear);
                      ref.read(webDataVersionProvider.notifier).bump();
                    }
                  },
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جستجو در URL'),
            textDirection: TextDirection.ltr,
            onChanged: (v) => setF(f.copyWith(search: v)),
          ),
        ),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            children: [
              for (final m in [...HistoryFilter.standardMethods, 'OTHER'])
                Padding(
                  padding: const EdgeInsetsDirectional.only(end: 6),
                  child: FilterChip(
                    label: Text(
                      m == 'OTHER' ? 'سایر' : m,
                      style: TextStyle(color: AppColors.method(m), fontWeight: FontWeight.w700),
                    ),
                    selected: f.methods.contains(m),
                    onSelected: (v) => setF(f.copyWith(methods: v ? {...f.methods, m} : ({...f.methods}..remove(m)))),
                  ),
                ),
            ],
          ),
        ),
        SizedBox(
          height: 44,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
            children: [
              _dropdown<int?>(
                'جلسه',
                f.sessionId,
                {null: 'همه جلسات', for (final s in sessions) s.id: s.name},
                (v) => setF(
                  HistoryFilter(
                    sessionId: v,
                    methods: f.methods,
                    host: f.host,
                    statusClass: f.statusClass,
                    contentType: f.contentType,
                    search: f.search,
                    source: f.source,
                  ),
                ),
              ),
              _dropdown<String?>('دامنه', f.host, {
                null: 'همه دامنه‌ها',
                for (final h in hosts) h: h,
              }, (v) => setF(v == null ? f.copyWith(clearHost: true) : f.copyWith(host: v))),
              _dropdown<int?>('وضعیت', f.statusClass, {
                null: 'همه کدها',
                2: '2xx',
                3: '3xx',
                4: '4xx',
                5: '5xx',
                0: 'بدون پاسخ',
              }, (v) => setF(v == null ? f.copyWith(clearStatus: true) : f.copyWith(statusClass: v))),
              _dropdown<String?>('نوع محتوا', f.contentType, {
                null: 'همه انواع',
                ..._contentTypes,
              }, (v) => setF(v == null ? f.copyWith(clearContentType: true) : f.copyWith(contentType: v))),
              _dropdown<SourceType?>('منبع', f.source, {
                null: 'همه منابع',
                for (final s in SourceType.values) s: s.label,
              }, (v) => setF(v == null ? f.copyWith(clearSource: true) : f.copyWith(source: v))),
            ],
          ),
        ),
        Expanded(
          child: items.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('خطا: $e')),
            data: (list) => list.isEmpty
                ? const EmptyState(
                    icon: Icons.http,
                    title: 'درخواستی ثبت نشده است',
                    message: 'یک جلسه آزمون بسازید، دامنه مجاز را اضافه کنید و سایت را در مرورگر داخلی باز کنید.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 16),
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, i) => ExchangeTile(
                      exchange: list[i],
                      selected: _selected.contains(list[i].request.id),
                      onLongPress: () => setState(() => _selected.add(list[i].request.id!)),
                      onTap: () {
                        if (_selecting) {
                          setState(
                            () => _selected.contains(list[i].request.id)
                                ? _selected.remove(list[i].request.id)
                                : _selected.add(list[i].request.id!),
                          );
                        } else {
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => RequestDetailScreen(requestId: list[i].request.id!)),
                          );
                        }
                      },
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  Widget _dropdown<T>(String label, T value, Map<T, String> options, ValueChanged<T> onChanged) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 8),
    child: DropdownButtonHideUnderline(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppColors.muted.withValues(alpha: 0.3)),
        ),
        child: DropdownButton<T>(
          value: options.containsKey(value) ? value : null,
          hint: Text(label),
          isDense: true,
          items: [
            for (final e in options.entries)
              DropdownMenuItem(
                value: e.key,
                child: Text(e.value, style: const TextStyle(fontSize: 13)),
              ),
          ],
          onChanged: (v) => onChanged(v as T),
        ),
      ),
    ),
  );

  Future<void> _exportSelected(List<Exchange> all) async {
    final sel = all.where((e) => _selected.contains(e.request.id)).toList();
    final file = await ExportService.writeFile(
      'selected_requests',
      ExportFormat.json,
      ExportService.exchangesJson(sel),
    );
    await ExportService.share(file, ExportFormat.json);
  }

  Future<void> _saveSelected(List<Exchange> all) async {
    final sel = all.where((e) => _selected.contains(e.request.id)).toList();
    final cid = await pickCollection(context, ref);
    if (cid == null) return;
    for (final e in sel) {
      await saveExchangeToCollection(ref, e, cid);
    }
    ref.read(webDataVersionProvider.notifier).bump();
    if (mounted) {
      setState(_selected.clear);
      showSnack(context, '${Fmt.fa(sel.length)} درخواست ذخیره شد');
    }
  }
}

class ExchangeTile extends StatelessWidget {
  const ExchangeTile({super.key, required this.exchange, this.onTap, this.onLongPress, this.selected = false});
  final Exchange exchange;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final q = exchange.request, r = exchange.response;
    final u = Uri.tryParse(q.url);
    final path = u == null ? q.url : '${u.path.isEmpty ? '/' : u.path}${u.hasQuery ? '?${u.query}' : ''}';
    return ListTile(
      selected: selected,
      onTap: onTap,
      onLongPress: onLongPress,
      dense: true,
      leading: SizedBox(
        width: 66,
        child: Align(alignment: AlignmentDirectional.centerStart, child: MethodPill(q.method)),
      ),
      title: MonoText(path, selectable: false, maxLines: 1),
      subtitle: Row(
        children: [
          Flexible(
            child: MonoText(
              q.host,
              selectable: false,
              maxLines: 1,
              style: const TextStyle(fontSize: 11, color: AppColors.muted),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            '${q.sourceType.label} • ${Fmt.time(q.timestamp)}',
            style: const TextStyle(fontSize: 11, color: AppColors.muted),
          ),
          if (!q.inScope)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 4),
              child: Icon(Icons.block, size: 13, color: AppColors.warning),
            ),
          if (q.wasModified)
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 4),
              child: Icon(Icons.edit, size: 13, color: AppColors.warning),
            ),
          if (q.interceptAction == 'dropped')
            const Padding(
              padding: EdgeInsetsDirectional.only(start: 4),
              child: Icon(Icons.do_not_disturb_on, size: 13, color: AppColors.danger),
            ),
        ],
      ),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          r?.error != null ? const Pill('ERR', color: AppColors.danger, mono: true) : StatusPill(r?.statusCode),
          if (r?.durationMs != null) Text(Fmt.ms(r!.durationMs), style: const TextStyle(fontSize: 10.5)),
        ],
      ),
    );
  }
}
