import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/providers.dart';
import '../../../core/widgets/common.dart';
import '../data/export_service.dart';

final exportServiceProvider = Provider(
  (ref) => ExportService(
    scans: ref.watch(scanRepositoryProvider),
    devices: ref.watch(deviceRepositoryProvider),
    ports: ref.watch(portRepositoryProvider),
    monitoring: ref.watch(monitoringRepositoryProvider),
    web: ref.watch(webRepositoryProvider),
  ),
);

/// Asks for a format, builds the report, then opens the system share sheet.
Future<void> exportNetworkReport(BuildContext context, WidgetRef ref) async {
  final f = await pickFormat(context);
  if (f == null || !context.mounted) return;
  try {
    final key = ref.read(networkSnapshotProvider).value?.networkKey;
    final data = await ref.read(exportServiceProvider).networkReport(networkKey: key);
    final content = switch (f) {
      ExportFormat.json => _pretty(data),
      ExportFormat.csv => ExportService.networkCsv(data),
      ExportFormat.pdf => await ExportService.networkPdf(data),
    };
    final file = await ExportService.writeFile('network', f, content);
    await ExportService.share(file, f);
  } catch (e) {
    if (context.mounted) showSnack(context, 'ساخت گزارش ناموفق بود: $e', error: true);
  }
}

Future<void> exportWebReport(BuildContext context, WidgetRef ref, int sessionId) async {
  final f = await pickFormat(context);
  if (f == null || !context.mounted) return;
  var redact = true;
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) => AlertDialog(
        title: const Text('گزارش آزمون وب'),
        content: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          value: redact,
          onChanged: (v) => set(() => redact = v),
          title: const Text('حذف اطلاعات حساس (توصیه می‌شود)'),
          subtitle: const Text('Authorization، Cookie، توکن‌ها و رمزها'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('انصراف')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('ساخت گزارش')),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return;
  try {
    final data = await ref.read(exportServiceProvider).webReport(sessionId, redact: redact);
    final content = switch (f) {
      ExportFormat.json => _pretty(data),
      ExportFormat.csv => ExportService.webCsv(data),
      ExportFormat.pdf => await ExportService.webPdf(data),
    };
    final file = await ExportService.writeFile('web_session_$sessionId', f, content);
    await ExportService.share(file, f);
  } catch (e) {
    if (context.mounted) showSnack(context, 'ساخت گزارش ناموفق بود: $e', error: true);
  }
}

String _pretty(Object o) => const JsonEncoder.withIndent('  ').convert(o);

Future<ExportFormat?> pickFormat(BuildContext context) => showModalBottomSheet<ExportFormat>(
  context: context,
  builder: (ctx) => SafeArea(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const ListTile(
          title: Text('قالب خروجی', style: TextStyle(fontWeight: FontWeight.w700)),
        ),
        ListTile(
          leading: const Icon(Icons.picture_as_pdf),
          title: const Text('PDF (فارسی)'),
          onTap: () => Navigator.pop(ctx, ExportFormat.pdf),
        ),
        ListTile(
          leading: const Icon(Icons.table_chart),
          title: const Text('CSV'),
          onTap: () => Navigator.pop(ctx, ExportFormat.csv),
        ),
        ListTile(
          leading: const Icon(Icons.data_object),
          title: const Text('JSON'),
          onTap: () => Navigator.pop(ctx, ExportFormat.json),
        ),
      ],
    ),
  ),
);
