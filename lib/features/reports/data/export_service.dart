import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../../../core/net/tcp_probe.dart';
import '../../../core/utils/fmt.dart';
import '../../devices/data/device_repository.dart';
import '../../monitoring/data/monitoring_repository.dart';
import '../../ports/data/port_repository.dart';
import '../../ports/domain/port_models.dart';
import '../../scan/data/scan_repository.dart';
import '../../scan/domain/scan_models.dart';
import '../../web_tester/data/web_repository.dart';
import '../../web_tester/domain/http_models.dart';
import '../../web_tester/domain/passive_analyzer.dart';
import '../../web_tester/domain/redaction.dart';
import 'csv.dart';

enum ExportFormat { pdf, csv, json }

/// Builds network and web-testing reports. Everything stays on the device until the user
/// explicitly shares the generated file. Secrets are redacted by default.
class ExportService {
  ExportService({
    required this.scans,
    required this.devices,
    required this.ports,
    required this.monitoring,
    required this.web,
  });

  final ScanRepository scans;
  final DeviceRepository devices;
  final PortRepository ports;
  final MonitoringRepository monitoring;
  final WebRepository web;

  // ---- network ---------------------------------------------------------------------

  Future<Map<String, Object?>> networkReport({String? networkKey}) async {
    final allScans = await scans.list(limit: 50);
    final devs = await devices.all(networkKey: networkKey);
    final portsByDevice = <int, List<PortResult>>{};
    for (final d in devs) {
      final l = await ports.latest(d.id!);
      if (l.isNotEmpty) portsByDevice[d.id!] = l;
    }
    final transitions = await monitoring.transitions(limit: 200);
    final completed = allScans.where((s) => s.status == 'completed').toList();
    Map<String, Object?>? comparison;
    if (completed.length >= 2) {
      final newer = completed[0],
          older = completed.skip(1).firstWhere((s) => s.subnet == completed[0].subnet, orElse: () => completed[1]);
      final c = await scans.compare(older.id, newer.id);
      comparison = {
        'older_scan_id': older.id,
        'newer_scan_id': newer.id,
        'appeared': c.appeared.map((e) => e.ip).toList(),
        'disappeared': c.disappeared.map((e) => e.ip).toList(),
        'common': c.common.length,
        'changed': c.changed.map((e) => {'from': e.$1.ip, 'to': e.$2.ip}).toList(),
      };
    }
    final names = {for (final d in devs) d.id: d.displayName};
    return {
      'generator': 'Network Mapper Pro',
      'generated_at': DateTime.now().toIso8601String(),
      'scans': [for (final s in allScans) _scanJson(s)],
      'devices': [
        for (final d in devs)
          {
            'ip': d.ip,
            'mac': d.mac,
            'hostname': d.hostname,
            'name': d.customName,
            'vendor': d.vendor,
            'category': d.category.name,
            'online': d.isOnline,
            'gateway': d.isGateway,
            'first_seen': d.firstSeen.toIso8601String(),
            'last_seen': d.lastSeen.toIso8601String(),
            'response_ms': d.lastResponseMs,
            'favorite': d.favorite,
            'notes': d.notes,
            'open_ports': [
              for (final r in portsByDevice[d.id] ?? const <PortResult>[])
                if (r.state == PortState.open) {'port': r.port, 'service': r.service, 'response_ms': r.responseMs},
            ],
            'ports_checked': (portsByDevice[d.id] ?? const []).length,
          },
      ],
      'monitoring_events': [
        for (final e in transitions)
          {
            'device': names[e.deviceId] ?? e.deviceId,
            'time': e.ts.toIso8601String(),
            'state': e.state.name,
            'outage_ms': e.outageMs,
          },
      ],
      'scan_comparison': comparison,
    };
  }

  static Map<String, Object?> _scanJson(ScanRecord s) => {
    'id': s.id,
    'type': s.type.name,
    'subnet': s.subnet,
    'started_at': s.startedAt.toIso8601String(),
    'finished_at': s.finishedAt?.toIso8601String(),
    'hosts_probed': s.hostsProbed,
    'hosts_alive': s.hostsAlive,
    'new_devices': s.newDevices,
    'status': s.status,
    'mac_source': s.macSource,
  };

  static String networkCsv(Map<String, Object?> r) {
    final devs = (r['devices'] as List).cast<Map<String, Object?>>();
    return toCsv([
      [
        'ip',
        'mac',
        'hostname',
        'name',
        'vendor',
        'category',
        'online',
        'first_seen',
        'last_seen',
        'response_ms',
        'open_ports',
        'notes',
      ],
      for (final d in devs)
        [
          d['ip'],
          d['mac'],
          d['hostname'],
          d['name'],
          d['vendor'],
          d['category'],
          d['online'],
          d['first_seen'],
          d['last_seen'],
          d['response_ms'],
          (d['open_ports'] as List).map((p) => (p as Map)['port']).join(' '),
          d['notes'],
        ],
    ]);
  }

  // ---- web ---------------------------------------------------------------------------

  Future<Map<String, Object?>> webReport(int sessionId, {bool redact = true}) async {
    final s = await web.session(sessionId);
    if (s == null) throw StateError('Session not found');
    final ex = await web.history(HistoryFilter(sessionId: sessionId), limit: 5000);
    final findings = await web.findings(sessionId: sessionId);
    final stats = await web.stats(sessionId);
    const redactor = Redactor();
    Map<String, Object?> req(Exchange e) {
      var r = e.request;
      if (redact) r = redactor.request(r);
      return {
        'id': r.id,
        'source': r.sourceType.name,
        'method': r.method,
        'url': r.url,
        'scope': r.scopeResult,
        'time': r.timestamp.toIso8601String(),
        'status': e.response?.statusCode,
        'duration_ms': e.response?.durationMs,
        'size': e.response?.size,
        'content_type': e.response?.contentType,
        'modified': r.wasModified,
        'intercept': r.interceptAction,
        'parent_request_id': r.parentRequestId,
        'error': e.response?.error,
      };
    }

    return {
      'generator': 'Network Mapper Pro — Web Tester',
      'generated_at': DateTime.now().toIso8601String(),
      'redacted': redact,
      'session': {
        'name': s.name,
        'authorized_domains': s.scope.rules.map((r) => r.display).toList(),
        'status': s.status.name,
        'started_at': s.startedAt.toIso8601String(),
        'ended_at': s.endedAt?.toIso8601String(),
        'notes': s.notes,
      },
      'statistics': {
        'requests': stats.total,
        'by_source': stats.bySource,
        'by_status_class': stats.byStatusClass.map((k, v) => MapEntry('${k}xx', v)),
        'replays': stats.replays,
        'out_of_scope': stats.outOfScope,
        'hosts': stats.hosts,
      },
      'requests': [for (final e in ex) req(e)],
      'repeater': [
        for (final e in ex)
          if (e.request.sourceType == SourceType.repeater) req(e),
      ],
      'findings': [
        for (final f in findings)
          {
            'severity': f.severity.name,
            'title': f.title,
            'description': f.description,
            'verification': f.verification,
            'evidence': redact
                ? Redactor.isSensitiveKey(f.evidence ?? '')
                      ? Redactor.placeholder
                      : f.evidence
                : f.evidence,
            'request_id': f.requestId,
          },
      ],
    };
  }

  static String webCsv(Map<String, Object?> r) {
    final reqs = (r['requests'] as List).cast<Map<String, Object?>>();
    return toCsv([
      [
        'id',
        'time',
        'source',
        'method',
        'url',
        'status',
        'duration_ms',
        'size',
        'content_type',
        'scope',
        'modified',
        'intercept',
        'parent_request_id',
        'error',
      ],
      for (final q in reqs)
        [
          q['id'],
          q['time'],
          q['source'],
          q['method'],
          q['url'],
          q['status'],
          q['duration_ms'],
          q['size'],
          q['content_type'],
          q['scope'],
          q['modified'],
          q['intercept'],
          q['parent_request_id'],
          q['error'],
        ],
    ]);
  }

  /// Exports selected exchanges (history/collections "export selected").
  static String exchangesJson(List<Exchange> items, {bool redact = true}) {
    const redactor = Redactor();
    return const JsonEncoder.withIndent('  ').convert([
      for (final e in items)
        {
          'request': () {
            final r = redact ? redactor.request(e.request) : e.request;
            return {
              'method': r.method,
              'url': r.url,
              'headers': [
                for (final h in r.headers) [h.name, h.value],
              ],
              'body': r.body,
              'source': r.sourceType.name,
            };
          }(),
          'response': e.response == null
              ? null
              : () {
                  final s = redact ? redactor.response(e.response!) : e.response!;
                  return {
                    'status': s.statusCode,
                    'headers': [
                      for (final h in s.headers) [h.name, h.value],
                    ],
                    'body': s.body,
                    'duration_ms': s.durationMs,
                    'error': s.error,
                  };
                }(),
        },
    ]);
  }

  // ---- PDF ---------------------------------------------------------------------------

  static Future<pw.ThemeData> _theme() async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Vazirmatn-Bold.ttf'));
    return pw.ThemeData.withFont(base: regular, bold: bold);
  }

  /// The PDF engine has no ZWNJ support and Vazirmatn lacks arrow glyphs: normalise text.
  static String _p(Object? v) =>
      '${v ?? ''}'.replaceAll('\u200c', ' ').replaceAll('→', '->').replaceAll('←', '<-').replaceAll('…', '...');

  static pw.Widget _txt(String s, {pw.TextStyle? style, pw.TextDirection? textDirection}) =>
      pw.Text(_p(s), style: style, textDirection: textDirection);

  static pw.Widget _ltr(String s, {double size = 9}) => _txt(
    s,
    textDirection: pw.TextDirection.ltr,
    style: pw.TextStyle(fontSize: size),
  );

  static pw.Widget _h(String s) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 12, bottom: 6),
    child: _txt(
      s,
      style: const pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.blue800),
    ),
  );

  static Future<List<int>> networkPdf(Map<String, Object?> r) async {
    final doc = pw.Document(title: 'Network Mapper Pro report');
    final devs = (r['devices'] as List).cast<Map<String, Object?>>();
    final scansList = (r['scans'] as List).cast<Map<String, Object?>>();
    final events = (r['monitoring_events'] as List).cast<Map<String, Object?>>();
    final cmp = r['scan_comparison'] as Map<String, Object?>?;
    doc.addPage(
      pw.MultiPage(
        theme: await _theme(),
        textDirection: pw.TextDirection.rtl,
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          _txt(
            'گزارش شبکه — نقشه‌بردار شبکه حرفه‌ای',
            style: const pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          _txt('تاریخ تهیه: ${Fmt.dateTime(DateTime.parse(r['generated_at'] as String))}'),
          _h('خلاصه اسکن‌ها'),
          pw.TableHelper.fromTextArray(
            headerFormat: (_, d) => _p(d),
            cellFormat: (_, d) => _p(d),
            headers: [
              'زمان',
              'نوع',
              'زیرشبکه',
              'بررسی‌شده',
              'پاسخ‌دهنده',
              'جدید',
            ].reversed.toList(), // RTL column order
            data: [
              for (final s in scansList.take(15))
                [
                  Fmt.dateTime(DateTime.parse(s['started_at'] as String)),
                  s['type'],
                  s['subnet'],
                  s['hosts_probed'],
                  s['hosts_alive'],
                  s['new_devices'],
                ].reversed.toList(),
            ],
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerStyle: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
          _h('دستگاه‌ها (${Fmt.fa(devs.length)})'),
          pw.TableHelper.fromTextArray(
            headerFormat: (_, d) => _p(d),
            cellFormat: (_, d) => _p(d),
            headers: ['IP', 'نام', 'نوع', 'سازنده', 'وضعیت', 'پورت‌های باز'].reversed.toList(), // RTL column order
            data: [
              for (final d in devs)
                [
                  d['ip'],
                  d['name'] ?? d['hostname'] ?? '—',
                  d['category'],
                  d['vendor'] ?? '—',
                  d['online'] == true ? 'آنلاین' : 'آفلاین',
                  (d['open_ports'] as List).map((p) => (p as Map)['port']).join(', '),
                ].reversed.toList(),
            ],
            cellStyle: const pw.TextStyle(fontSize: 8),
            headerStyle: const pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
          ),
          if (cmp != null) ...[
            _h('مقایسه دو اسکن آخر'),
            _txt(
              'ظاهرشده: ${Fmt.fa((cmp['appeared'] as List).length)} — ناپدیدشده: ${Fmt.fa((cmp['disappeared'] as List).length)} — مشترک: ${Fmt.fa(cmp['common'])}',
            ),
            if ((cmp['appeared'] as List).isNotEmpty) _ltr('+ ${(cmp['appeared'] as List).join(', ')}'),
            if ((cmp['disappeared'] as List).isNotEmpty) _ltr('- ${(cmp['disappeared'] as List).join(', ')}'),
          ],
          _h('تاریخچه مانیتورینگ'),
          if (events.isEmpty) _txt('رویدادی ثبت نشده است.'),
          for (final e in events.take(60))
            _txt(
              '${Fmt.dateTime(DateTime.parse(e['time'] as String))} — ${e['device']} — ${e['state'] == 'up' ? 'در دسترس' : 'خارج از دسترس'}'
              '${e['outage_ms'] != null ? ' (قطعی ${Fmt.duration(Duration(milliseconds: e['outage_ms'] as int))})' : ''}',
              style: const pw.TextStyle(fontSize: 9),
            ),
          pw.SizedBox(height: 16),
          _txt(
            'توضیح: پورت باز به معنای آسیب‌پذیری نیست. آدرس MAC و سازنده فقط در صورت دسترسی واقعی گزارش شده‌اند.',
            style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700),
          ),
        ],
      ),
    );
    return doc.save();
  }

  static Future<List<int>> webPdf(Map<String, Object?> r) async {
    final doc = pw.Document(title: 'Network Mapper Pro web test report');
    final s = r['session'] as Map<String, Object?>;
    final st = r['statistics'] as Map<String, Object?>;
    final reqs = (r['requests'] as List).cast<Map<String, Object?>>();
    final rep = (r['repeater'] as List).cast<Map<String, Object?>>();
    final fs = (r['findings'] as List).cast<Map<String, Object?>>();
    doc.addPage(
      pw.MultiPage(
        theme: await _theme(),
        textDirection: pw.TextDirection.rtl,
        pageFormat: PdfPageFormat.a4,
        build: (_) => [
          _txt(
            'گزارش آزمون وب — ${s['name']}',
            style: const pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
          ),
          _txt('آزمون مجاز؛ داده‌های حساس ${r['redacted'] == true ? 'حذف (redact) شده‌اند' : 'حذف نشده‌اند'}.'),
          _h('دامنه‌های مجاز'),
          for (final d in (s['authorized_domains'] as List)) _ltr('$d', size: 10),
          _txt(
            'شروع: ${Fmt.dateTime(DateTime.parse(s['started_at'] as String))}'
            '${s['ended_at'] != null ? ' — پایان: ${Fmt.dateTime(DateTime.parse(s['ended_at'] as String))}' : ''}',
          ),
          _h('آمار'),
          _txt(
            'درخواست‌ها: ${Fmt.fa(st['requests'])} — بازپخش‌ها: ${Fmt.fa(st['replays'])} — خارج از محدوده: ${Fmt.fa(st['out_of_scope'])}',
          ),
          _ltr('status: ${jsonEncode(st['by_status_class'])}   source: ${jsonEncode(st['by_source'])}'),
          _h('یافته‌ها (${Fmt.fa(fs.length)})'),
          if (fs.isEmpty) _txt('یافته‌ای ثبت نشده است.'),
          for (final f in fs)
            pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 6),
              padding: const pw.EdgeInsets.all(6),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
                borderRadius: pw.BorderRadius.circular(4),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  _txt(
                    '[${Severity.parse(f['severity'] as String?).label}] ${f['title']}',
                    style: const pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 10),
                  ),
                  _txt('${f['description']}', style: const pw.TextStyle(fontSize: 9)),
                  _txt(
                    'بررسی دستی: ${f['verification']}',
                    style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800),
                  ),
                ],
              ),
            ),
          _h('خلاصه درخواست‌ها'),
          pw.TableHelper.fromTextArray(
            headerFormat: (_, d) => _p(d),
            cellFormat: (_, d) => _p(d),
            headers: ['Method', 'URL', 'Status', 'ms'],
            data: [
              for (final q in reqs.take(300))
                [q['method'], _short(q['url'] as String), q['status'] ?? '—', q['duration_ms'] ?? '—'],
            ],
            cellStyle: const pw.TextStyle(fontSize: 7),
            headerStyle: const pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold),
            headerDirection: pw.TextDirection.ltr,
            tableDirection: pw.TextDirection.ltr,
          ),
          _h('بازپخش‌های ریپیتر (${Fmt.fa(rep.length)})'),
          for (final q in rep.take(100))
            _ltr('${q['method']} ${_short(q['url'] as String)} → ${q['status'] ?? q['error'] ?? '—'}', size: 8),
          if ((s['notes'] as String?)?.isNotEmpty ?? false) ...[_h('یادداشت‌ها'), _txt(s['notes'] as String)],
        ],
      ),
    );
    return doc.save();
  }

  static String _short(String u) => u.length > 90 ? '${u.substring(0, 87)}…' : u;

  // ---- file + share ------------------------------------------------------------------

  static Future<File> writeFile(String baseName, ExportFormat f, Object content) async {
    final dir = await getTemporaryDirectory();
    final ts = DateTime.now().toIso8601String().replaceAll(RegExp(r'[:.]'), '-');
    final ext = f.name;
    final file = File(p.join(dir.path, 'network_mapper_pro_${baseName}_$ts.$ext'));
    if (content is String) {
      await file.writeAsString(content);
    } else {
      await file.writeAsBytes(content as List<int>);
    }
    return file;
  }

  static Future<void> share(File file, ExportFormat f) async {
    final mime = switch (f) {
      ExportFormat.pdf => 'application/pdf',
      ExportFormat.csv => 'text/csv',
      ExportFormat.json => 'application/json',
    };
    await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: mime)]));
  }
}
