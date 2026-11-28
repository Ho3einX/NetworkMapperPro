import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/fmt.dart';
import '../../../core/widgets/common.dart';
import '../../reports/data/export_service.dart';
import '../domain/http_models.dart';
import '../domain/request_draft.dart';
import 'web_tester_providers.dart';

/// Lets the user pick (or create) a collection. Returns its id.
Future<int?> pickCollection(BuildContext context, WidgetRef ref) async {
  final cols = await ref.read(webRepositoryProvider).collections();
  if (!context.mounted) return null;
  return showDialog<int>(
    context: context,
    builder: (ctx) => SimpleDialog(
      title: const Text('ذخیره در مجموعه'),
      children: [
        for (final c in cols)
          SimpleDialogOption(onPressed: () => Navigator.pop(ctx, c.id), child: Text('${c.name} (${Fmt.fa(c.count)})')),
        SimpleDialogOption(
          onPressed: () async {
            final name = await promptText(ctx, title: 'نام مجموعه جدید');
            if (name != null && name.trim().isNotEmpty) {
              final id = await ref.read(webRepositoryProvider).createCollection(name.trim());
              if (ctx.mounted) Navigator.pop(ctx, id);
            }
          },
          child: const Row(children: [Icon(Icons.add), SizedBox(width: 8), Text('مجموعه جدید…')]),
        ),
      ],
    ),
  );
}

Future<void> saveExchangeToCollection(WidgetRef ref, Exchange e, int collectionId) async {
  final q = e.request;
  final u = Uri.tryParse(q.url);
  await ref
      .read(webRepositoryProvider)
      .saveRequest(
        collectionId: collectionId,
        sourceRequestId: q.id,
        name: '${q.method} ${u?.path ?? q.url}',
        method: q.method,
        url: q.url,
        headers: q.headers,
        body: q.body,
      );
}

class CollectionsTab extends ConsumerStatefulWidget {
  const CollectionsTab({super.key});
  @override
  ConsumerState<CollectionsTab> createState() => _CollectionsTabState();
}

class _CollectionsTabState extends ConsumerState<CollectionsTab> {
  int? _open;
  String _q = '';

  void _bump() => ref.read(webDataVersionProvider.notifier).bump();

  @override
  Widget build(BuildContext context) {
    final cols = ref.watch(collectionsProvider).value ?? const <RequestCollection>[];
    final repo = ref.read(webRepositoryProvider);
    if (_open != null) {
      final col = cols.where((c) => c.id == _open).firstOrNull;
      final items = (ref.watch(savedRequestsProvider(_open)).value ?? const <SavedRequest>[])
          .where((r) => _q.isEmpty || r.name.contains(_q) || r.url.contains(_q))
          .toList();
      return ListView(
        padding: const EdgeInsets.all(Gap.md),
        children: [
          Row(
            children: [
              IconButton(icon: const Icon(Icons.arrow_back), onPressed: () => setState(() => _open = null)),
              Expanded(child: Text(col?.name ?? '', style: Theme.of(context).textTheme.titleMedium)),
              IconButton(
                tooltip: 'خروجی مجموعه (JSON)',
                icon: const Icon(Icons.ios_share),
                onPressed: () async {
                  final ex = [
                    for (final r in items)
                      Exchange(
                        WebRequestRecord(
                          sourceType: SourceType.manual,
                          method: r.method,
                          url: r.url,
                          host: Uri.tryParse(r.url)?.host ?? '',
                          headers: r.headers,
                          body: r.body,
                          timestamp: r.updatedAt,
                          scopeResult: 'saved',
                        ),
                        null,
                      ),
                  ];
                  final f = await ExportService.writeFile(
                    'collection_${col?.id}',
                    ExportFormat.json,
                    ExportService.exchangesJson(ex),
                  );
                  await ExportService.share(f, ExportFormat.json);
                },
              ),
              IconButton(
                tooltip: 'یادداشت',
                icon: const Icon(Icons.sticky_note_2_outlined),
                onPressed: () async {
                  final n = await promptText(context, title: 'یادداشت مجموعه', initial: col?.notes);
                  if (n != null && col != null) {
                    await repo.updateCollectionNotes(col.id, n);
                    _bump();
                  }
                },
              ),
            ],
          ),
          if (col?.notes?.isNotEmpty ?? false)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(col!.notes!, style: const TextStyle(color: AppColors.muted)),
            ),
          TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'جستجو'),
            onChanged: (v) => setState(() => _q = v.trim()),
          ),
          const SizedBox(height: 8),
          if (items.isEmpty)
            const EmptyState(
              icon: Icons.bookmark_border,
              title: 'این مجموعه خالی است',
              message: 'از تاریخچه یا ریپیتر، درخواستی را ذخیره کنید.',
            ),
          for (final r in items)
            Card(
              child: ListTile(
                leading: MethodPill(r.method),
                title: Text(r.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    MonoText(r.url, selectable: false, maxLines: 1, style: const TextStyle(fontSize: 11)),
                    if (r.notes?.isNotEmpty ?? false)
                      Text(r.notes!, style: const TextStyle(fontSize: 12, color: AppColors.muted)),
                  ],
                ),
                onTap: () {
                  ref
                      .read(repeaterProvider.notifier)
                      .open(
                        RequestDraft(method: r.method, url: r.url, headers: r.headers, body: r.body),
                        title: r.name,
                        parentRequestId: r.sourceRequestId,
                        originalUrl: r.url,
                      );
                  ref.read(webTabProvider.notifier).go(WebTabs.repeater);
                },
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    switch (v) {
                      case 'rename':
                        final n = await promptText(context, title: 'نام', initial: r.name);
                        if (n != null && n.trim().isNotEmpty) await repo.updateSavedRequest(r.id, name: n.trim());
                      case 'notes':
                        final n = await promptText(context, title: 'یادداشت', initial: r.notes);
                        if (n != null) await repo.updateSavedRequest(r.id, notes: n);
                      case 'dup':
                        await repo.duplicateSavedRequest(r.id);
                      case 'delete':
                        await repo.deleteSavedRequest(r.id);
                    }
                    _bump();
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
                    PopupMenuItem(value: 'notes', child: Text('یادداشت')),
                    PopupMenuItem(value: 'dup', child: Text('تکثیر')),
                    PopupMenuItem(value: 'delete', child: Text('حذف')),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          const Text(
            'برای بازپخش، روی درخواست بزنید تا در ریپیتر باز شود (ارسال فقط پس از تأیید شما).',
            style: TextStyle(fontSize: 12, color: AppColors.muted),
          ),
        ],
      );
    }

    return ListView(
      padding: const EdgeInsets.all(Gap.md),
      children: [
        FilledButton.tonalIcon(
          icon: const Icon(Icons.create_new_folder_outlined),
          label: const Text('مجموعه جدید'),
          onPressed: () async {
            final n = await promptText(context, title: 'نام مجموعه');
            if (n != null && n.trim().isNotEmpty) {
              await repo.createCollection(n.trim());
              _bump();
            }
          },
        ),
        const SizedBox(height: 8),
        if (cols.isEmpty) const EmptyState(icon: Icons.folder_open, title: 'مجموعه‌ای وجود ندارد'),
        for (final c in cols)
          Card(
            child: ListTile(
              leading: const Icon(Icons.folder, color: AppColors.cyan),
              title: Text(c.name),
              subtitle: Text('${Fmt.fa(c.count)} درخواست • ${Fmt.date(c.createdAt)}'),
              onTap: () => setState(() => _open = c.id),
              trailing: PopupMenuButton<String>(
                onSelected: (v) async {
                  if (v == 'rename') {
                    final n = await promptText(context, title: 'نام جدید', initial: c.name);
                    if (n != null && n.trim().isNotEmpty) await repo.renameCollection(c.id, n.trim());
                  } else if (v == 'delete' && context.mounted) {
                    if (await confirmDialog(
                      context,
                      title: 'حذف مجموعه',
                      message: 'همه درخواست‌های ذخیره‌شده در آن حذف می‌شوند.',
                      danger: true,
                      confirm: 'حذف',
                    )) {
                      await repo.deleteCollection(c.id);
                    }
                  }
                  _bump();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('تغییر نام')),
                  PopupMenuItem(value: 'delete', child: Text('حذف')),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
