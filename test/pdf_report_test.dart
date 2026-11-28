import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/features/reports/data/export_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Persian network and web PDFs are generated with the bundled Vazirmatn font', () async {
    final now = DateTime(2026, 11, 28, 12).toIso8601String();
    final net = <String, Object?>{
      'generated_at': now,
      'scans': [
        {
          'started_at': now,
          'type': 'quick',
          'subnet': '192.168.1.0/24',
          'hosts_probed': 254,
          'hosts_alive': 3,
          'new_devices': 1,
        },
      ],
      'devices': [
        {
          'ip': '192.168.1.1',
          'name': 'روتر خانه',
          'hostname': null,
          'category': 'router',
          'vendor': null,
          'online': true,
          'open_ports': [
            {'port': 80},
          ],
        },
      ],
      'monitoring_events': [
        {'device': 'روتر خانه', 'time': now, 'state': 'down', 'outage_ms': null},
      ],
      'scan_comparison': {
        'appeared': ['192.168.1.9'],
        'disappeared': <String>[],
        'common': 2,
      },
    };
    final a = await ExportService.networkPdf(net);
    expect(String.fromCharCodes(a.take(4)), '%PDF');

    final web = <String, Object?>{
      'generated_at': now,
      'redacted': true,
      'session': {
        'name': 'آزمون آزمایشگاه',
        'authorized_domains': ['http://192.168.1.20:8080'],
        'started_at': now,
        'ended_at': null,
        'notes': 'یادداشت',
      },
      'statistics': {
        'requests': 2,
        'replays': 1,
        'out_of_scope': 0,
        'by_status_class': {'2xx': 2},
        'by_source': {'fetch': 1},
      },
      'requests': [
        {'method': 'GET', 'url': 'http://192.168.1.20:8080/api.json', 'status': 200, 'duration_ms': 12},
      ],
      'repeater': [
        {'method': 'POST', 'url': 'http://192.168.1.20:8080/api.json', 'status': 501},
      ],
      'findings': [
        {
          'severity': 'low',
          'title': 'ارسال درخواست از طریق HTTP رمزنشده',
          'description': 'توضیح',
          'verification': 'بررسی',
        },
      ],
    };
    final b = await ExportService.webPdf(web);
    expect(String.fromCharCodes(b.take(4)), '%PDF');
    final out = Platform.environment['NMP_PDF_OUT'];
    if (out != null) {
      File('$out/network.pdf').writeAsBytesSync(a);
      File('$out/web.pdf').writeAsBytesSync(b);
    }
  });
}
