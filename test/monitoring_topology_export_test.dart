import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/core/net/tcp_probe.dart';
import 'package:network_mapper_pro/core/notifications.dart';
import 'package:network_mapper_pro/features/devices/data/device_repository.dart';
import 'package:network_mapper_pro/features/devices/domain/device.dart';
import 'package:network_mapper_pro/features/monitoring/data/monitoring_repository.dart';
import 'package:network_mapper_pro/features/monitoring/data/monitoring_service.dart';
import 'package:network_mapper_pro/features/monitoring/domain/monitoring_models.dart';
import 'package:network_mapper_pro/features/ports/data/port_repository.dart';
import 'package:network_mapper_pro/features/reports/data/csv.dart';
import 'package:network_mapper_pro/features/reports/data/export_service.dart';
import 'package:network_mapper_pro/features/scan/data/scan_repository.dart';
import 'package:network_mapper_pro/features/scan/domain/scan_models.dart';
import 'package:network_mapper_pro/features/topology/domain/topology_layout.dart';
import 'package:network_mapper_pro/features/web_tester/data/web_repository.dart';
import 'package:network_mapper_pro/features/web_tester/domain/http_models.dart';
import 'package:network_mapper_pro/features/web_tester/domain/scope.dart';

import 'helpers/test_db.dart';

class SwitchProber implements TcpProber {
  bool up = true;
  @override
  Future<ProbeResult> probe(String host, int port, Duration timeout) async => ProbeResult(
    up ? (port == 80 ? PortState.open : PortState.closed) : PortState.timeout,
    const Duration(milliseconds: 7),
  );
}

Device dev(int id, String ip, {bool gw = false, bool self = false, DeviceCategory c = DeviceCategory.unknown}) =>
    Device(
      id: id,
      networkKey: 'n',
      ip: ip,
      isGateway: gw,
      isSelf: self,
      category: c,
      firstSeen: DateTime(2026),
      lastSeen: DateTime(2026),
    );

void main() {
  group('monitoring state machine', () {
    final t0 = DateTime(2026, 1, 1, 12);
    MonitoringSession s(Availability st, {DateTime? success}) => MonitoringSession(
      id: 1,
      deviceId: 1,
      intervalSec: 60,
      active: true,
      notify: true,
      createdAt: t0,
      lastState: st,
      lastSuccessAt: success,
      lastChangeAt: t0,
    );

    test('first observation is recorded but not an outage', () {
      final d = TransitionDecision.evaluate(s(Availability.unknown), Availability.up, t0);
      expect(d.transition, isTrue);
      expect(d.outage, isNull);
    });
    test('down -> up reports the estimated outage from the last success', () {
      final d = TransitionDecision.evaluate(
        s(Availability.down, success: t0),
        Availability.up,
        t0.add(const Duration(minutes: 7)),
      );
      expect(d.transition, isTrue);
      expect(d.outage, const Duration(minutes: 7));
    });
    test('no change, no transition', () {
      expect(TransitionDecision.evaluate(s(Availability.up), Availability.up, t0).transition, isFalse);
      expect(TransitionDecision.evaluate(s(Availability.up), Availability.unknown, t0).transition, isFalse);
    });
    test('isDue and currentOutage', () {
      expect(s(Availability.up).isDue(t0), isTrue);
      final checked = MonitoringSession(
        id: 1,
        deviceId: 1,
        intervalSec: 60,
        active: true,
        notify: true,
        createdAt: t0,
        lastCheckedAt: t0,
      );
      expect(checked.isDue(t0.add(const Duration(seconds: 30))), isFalse);
      expect(checked.isDue(t0.add(const Duration(seconds: 61))), isTrue);
      expect(
        s(Availability.down, success: t0).currentOutage(t0.add(const Duration(minutes: 2))),
        const Duration(minutes: 2),
      );
    });
  });

  group('MonitoringService with a fake network', () {
    late AppDatabase db;
    setUp(() async => db = await openTestDb());
    tearDown(() => db.close());

    test('records samples and transitions, updates device availability', () async {
      final devices = DeviceRepository(db.db);
      final devId = await db.db.insert('devices', dev(0, '192.168.1.9').toMap()..remove('id'));
      final repo = MonitoringRepository(db.db);
      final prober = SwitchProber();
      final svc = MonitoringService(
        repo: repo,
        devices: devices,
        ports: PortRepository(db.db),
        notifications: NotificationService(),
        prober: prober,
      )..notificationsEnabled = false;
      await repo.add(devId, intervalSec: 30);
      final t = DateTime(2026, 1, 1, 12);
      expect(await svc.runDueChecks(now: t), 1);
      prober.up = false;
      expect(await svc.runDueChecks(now: t.add(const Duration(seconds: 10))), 0, reason: 'interval not elapsed');
      await svc.runDueChecks(now: t.add(const Duration(seconds: 31)));
      prober.up = true;
      await svc.runDueChecks(now: t.add(const Duration(seconds: 95)));
      final sess = (await repo.sessions()).single;
      expect(sess.lastState, Availability.up);
      final tr = await repo.transitions(sessionId: sess.id);
      expect(tr.map((e) => e.state), [Availability.up, Availability.down, Availability.up]);
      expect(tr.first.outageMs, const Duration(seconds: 95).inMilliseconds);
      final samples = await repo.samples(sess.id);
      expect(samples.length, 3);
      expect(samples.first.responseMs, 7);
      expect((await devices.byId(devId))!.isOnline, isTrue);
    });

    test('paused (background) service does not poll', () async {
      final svc = MonitoringService(
        repo: MonitoringRepository(db.db),
        devices: DeviceRepository(db.db),
        ports: PortRepository(db.db),
        notifications: NotificationService(),
        prober: SwitchProber(),
      );
      svc.setForeground(false);
      expect(svc.running, isFalse);
      expect(await svc.runDueChecks(), 0);
    });
  });

  group('topology layout', () {
    test('only the observed default route is drawn; everything else is grouped', () {
      final g = layoutTopology([
        dev(1, '192.168.1.1', gw: true),
        dev(2, '192.168.1.50', self: true),
        for (var i = 3; i < 40; i++) dev(i, '192.168.1.$i'),
      ]);
      expect(g.edges.length, 1);
      expect(g.edges.single.kind, TopologyEdgeKind.defaultRoute);
      expect(g.positions.length, 39);
      expect(g.positions[1], Offset.zero);
      expect(g.ringRadii.length, greaterThan(1));
      expect(g.positions.values.toSet().length, 39, reason: 'no overlapping nodes');
    });
    test('without a known gateway no edges are invented', () {
      final g = layoutTopology([dev(1, '10.0.0.2'), dev(2, '10.0.0.3', self: true)]);
      expect(g.edges, isEmpty);
      expect(g.gatewayId, isNull);
    });
  });

  group('export', () {
    test('CSV escaping and formula-injection guard', () {
      final csv = toCsv([
        ['a', 'b,c', 'say "hi"'],
        ['=1+1', '-2', 'line\nbreak'],
      ]);
      expect(csv, 'a,"b,c","say ""hi"""\r\n\'=1+1,\'-2,"line\nbreak"\r\n');
    });

    test('network and web reports are built from the database and redacted', () async {
      final db = await openTestDb();
      final devices = DeviceRepository(db.db);
      final scans = ScanRepository(db.db, devices);
      final web = WebRepository(db.db);
      final svc = ExportService(
        scans: scans,
        devices: devices,
        ports: PortRepository(db.db),
        monitoring: MonitoringRepository(db.db),
        web: web,
      );

      for (final hosts in [
        [const DiscoveredHost(ip: '192.168.1.1', method: 'x'), const DiscoveredHost(ip: '192.168.1.2', method: 'x')],
        [const DiscoveredHost(ip: '192.168.1.1', method: 'x'), const DiscoveredHost(ip: '192.168.1.3', method: 'x')],
      ]) {
        final id = await scans.start(
          type: ScanType.quick,
          subnet: '192.168.1.0/24',
          ports: const [80],
          hostsProbed: 254,
        );
        await scans.complete(id, 'n', hosts, macAvailable: false, cancelled: false, gatewayIp: '192.168.1.1');
      }
      final net = await svc.networkReport();
      expect((net['devices'] as List).length, 3);
      final cmp = net['scan_comparison'] as Map;
      expect(cmp['appeared'], ['192.168.1.3']);
      expect(cmp['disappeared'], ['192.168.1.2']);
      expect(ExportService.networkCsv(net).split('\r\n').first, startsWith('ip,mac,hostname'));
      expect(() => jsonEncode(net), returnsNormally);

      final sid = await web.createSession('Audit', Scope.fromText('https://ex.com'));
      // Simulate a record stored with redaction disabled: the export must still redact.
      await web.insertRequest(
        WebRequestRecord.build(
          sessionId: sid,
          sourceType: SourceType.fetch,
          method: 'GET',
          url: 'https://ex.com/a?token=abc',
          headers: const [HttpHeader('Authorization', 'Bearer abcdef123456')],
          scope: Scope.fromText('https://ex.com').check(Uri.parse('https://ex.com/a')),
        ),
      );
      final rep = await svc.webReport(sid);
      expect((rep['session'] as Map)['authorized_domains'], ['https://ex.com']);
      final q = (rep['requests'] as List).single as Map;
      expect(q['url'], 'https://ex.com/a?token=[REDACTED]');
      expect(ExportService.webCsv(rep), contains('[REDACTED]'));
      final sel = ExportService.exchangesJson(await web.history(HistoryFilter(sessionId: sid)));
      expect(sel, isNot(contains('abcdef123456')));
      await db.close();
    });
  });
}
