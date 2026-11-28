import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/features/devices/data/device_repository.dart';
import 'package:network_mapper_pro/features/devices/domain/device.dart';
import 'package:network_mapper_pro/features/scan/data/scan_repository.dart';
import 'package:network_mapper_pro/features/scan/domain/scan_models.dart';

import 'helpers/test_db.dart';

void main() {
  late AppDatabase db;
  late DeviceRepository devices;
  late ScanRepository scans;
  const net = '192.168.1.0/24|192.168.1.1';
  final t0 = DateTime(2026, 11, 28, 10);

  setUp(() async {
    db = await openTestDb();
    devices = DeviceRepository(db.db);
    scans = ScanRepository(db.db, devices);
  });
  tearDown(() => db.close());

  Future<int> runScan(List<DiscoveredHost> hosts, DateTime at, {bool cancelled = false}) async {
    final id = await scans.start(
      type: ScanType.quick,
      subnet: '192.168.1.0/24',
      localIp: '192.168.1.50',
      gateway: '192.168.1.1',
      ports: const [80],
      hostsProbed: 254,
      now: at,
    );
    await scans.complete(
      id,
      net,
      hosts,
      macAvailable: false,
      cancelled: cancelled,
      gatewayIp: '192.168.1.1',
      selfIp: '192.168.1.50',
      now: at,
    );
    return id;
  }

  test('scan persistence: scan row, entries and devices are stored', () async {
    final id = await runScan([
      const DiscoveredHost(
        ip: '192.168.1.1',
        method: 'tcp-open:80',
        responseMs: 4,
        openPorts: {80, 53},
        hostname: 'router.lan',
      ),
      const DiscoveredHost(ip: '192.168.1.50', method: 'self'),
      const DiscoveredHost(ip: '192.168.1.23', method: 'tcp-refused:22', responseMs: 9, openPorts: {9100}),
    ], t0);
    final s = await scans.byId(id);
    expect(s!.status, 'completed');
    expect(s.hostsAlive, 3);
    expect(s.newDevices, 3);
    expect(s.macSource, 'unavailable');
    expect((await scans.entries(id)).length, 3);

    final all = await devices.all(networkKey: net);
    expect(all.length, 3);
    final router = all.firstWhere((d) => d.ip == '192.168.1.1');
    expect(router.isGateway, isTrue);
    expect(router.category, DeviceCategory.router);
    expect(router.hostname, 'router.lan');
    expect(all.firstWhere((d) => d.ip == '192.168.1.50').isSelf, isTrue);
    expect(all.firstWhere((d) => d.ip == '192.168.1.23').category, DeviceCategory.printer);
    expect(router.mac, isNull, reason: 'never invented');
  });

  test('duplicate handling: re-scanning the same IPs does not create duplicates', () async {
    await runScan([const DiscoveredHost(ip: '192.168.1.10', method: 'tcp-open:80', hostname: 'pc.lan')], t0);
    final id2 = await runScan([
      const DiscoveredHost(ip: '192.168.1.10', method: 'tcp-open:443'),
    ], t0.add(const Duration(hours: 1)));
    final all = await devices.all();
    expect(all.length, 1);
    final d = all.single;
    expect(d.firstSeen, t0);
    expect(d.lastSeen, t0.add(const Duration(hours: 1)));
    expect(d.hostname, 'pc.lan', reason: 'keeps a previously resolved name');
    expect((await scans.byId(id2))!.newDevices, 0);
    expect((await scans.entries(id2)).single.isNew, isFalse);
  });

  test('duplicate hosts inside one discovery result are stored once', () async {
    final id = await runScan([
      const DiscoveredHost(ip: '192.168.1.10', method: 'tcp-open:80'),
      const DiscoveredHost(ip: '192.168.1.10', method: 'arp'),
    ], t0);
    expect((await devices.all()).length, 1);
    expect((await scans.entries(id)).length, 1);
  });

  test('a different MAC at a known IP is treated as a new device', () async {
    await runScan([const DiscoveredHost(ip: '192.168.1.10', method: 'arp', mac: 'b8:27:eb:00:00:01')], t0);
    await devices.update((await devices.all()).single.id!, category: DeviceCategory.iot, notes: 'pi');
    final id2 = await runScan([
      const DiscoveredHost(ip: '192.168.1.10', method: 'arp', mac: '00:11:32:00:00:02'),
    ], t0.add(const Duration(days: 1)));
    final d = (await devices.all()).single;
    expect(d.mac, '00:11:32:00:00:02');
    expect(d.vendor, 'Synology');
    expect(d.categoryManual, isFalse);
    expect(d.notes, 'pi', reason: 'user notes are never destroyed');
    expect((await scans.byId(id2))!.newDevices, 1);
  });

  test('devices not seen in a completed scan go offline; cancelled scans do not', () async {
    await runScan([
      const DiscoveredHost(ip: '192.168.1.10', method: 'x'),
      const DiscoveredHost(ip: '192.168.1.11', method: 'x'),
    ], t0);
    await runScan(
      [const DiscoveredHost(ip: '192.168.1.10', method: 'x')],
      t0.add(const Duration(minutes: 5)),
      cancelled: true,
    );
    expect((await devices.all()).every((d) => d.isOnline), isTrue);
    await runScan([const DiscoveredHost(ip: '192.168.1.10', method: 'x')], t0.add(const Duration(minutes: 10)));
    final all = await devices.all();
    expect(all.firstWhere((d) => d.ip == '192.168.1.11').isOnline, isFalse);
    expect(all.firstWhere((d) => d.ip == '192.168.1.10').isOnline, isTrue);
  });

  test('scan comparison: appeared, disappeared, common, changed', () async {
    final a = await runScan([
      const DiscoveredHost(ip: '192.168.1.10', method: 'x', hostname: 'a'),
      const DiscoveredHost(ip: '192.168.1.11', method: 'x'),
    ], t0);
    final b = await runScan([
      const DiscoveredHost(ip: '192.168.1.10', method: 'x', hostname: 'a2'),
      const DiscoveredHost(ip: '192.168.1.12', method: 'x'),
    ], t0.add(const Duration(hours: 1)));
    final c = await scans.compare(a, b);
    expect(c.appeared.map((e) => e.ip), ['192.168.1.12']);
    expect(c.disappeared.map((e) => e.ip), ['192.168.1.11']);
    expect(c.common.map((e) => e.ip), ['192.168.1.10']);
    expect(c.changed.single.$2.hostname, 'a2');
  });

  test('category inference uses only observed evidence', () {
    expect(inferCategory(isGateway: true), DeviceCategory.router);
    expect(inferCategory(isGateway: false, openPorts: {62078}), DeviceCategory.smartphone);
    expect(inferCategory(isGateway: false, openPorts: {8009}), DeviceCategory.smartTv);
    expect(inferCategory(isGateway: false, vendor: 'Espressif'), DeviceCategory.iot);
    expect(inferCategory(isGateway: false, openPorts: {445}), DeviceCategory.computer);
    expect(inferCategory(isGateway: false, openPorts: {80}), DeviceCategory.unknown);
    expect(inferCategory(isGateway: false), DeviceCategory.unknown);
  });

  test('deleteAllNetworkData wipes network tables', () async {
    await runScan([const DiscoveredHost(ip: '192.168.1.10', method: 'x')], t0);
    await scans.deleteAllNetworkData();
    expect(await devices.all(), isEmpty);
    expect(await scans.list(), isEmpty);
  });
}
