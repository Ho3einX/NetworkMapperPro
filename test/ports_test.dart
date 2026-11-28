import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/core/net/oui.dart';
import 'package:network_mapper_pro/core/net/port_services.dart';
import 'package:network_mapper_pro/core/net/tcp_probe.dart';
import 'package:network_mapper_pro/features/devices/domain/device.dart';
import 'package:network_mapper_pro/features/ports/data/port_repository.dart';
import 'package:network_mapper_pro/features/ports/data/port_scanner.dart';
import 'package:network_mapper_pro/features/ports/domain/port_models.dart';

import 'helpers/test_db.dart';

class MapProber implements TcpProber {
  MapProber(this.states);
  final Map<int, PortState> states;
  @override
  Future<ProbeResult> probe(String host, int port, Duration timeout) async =>
      ProbeResult(states[port] ?? PortState.timeout, const Duration(milliseconds: 5));
}

void main() {
  group('PortServices.parse', () {
    test('lists and ranges, sorted and de-duplicated', () {
      expect(PortServices.parse('443, 22 80-82,22'), [22, 80, 81, 82, 443]);
    });
    test('rejects invalid ports and oversized runs', () {
      expect(() => PortServices.parse('0'), throwsFormatException);
      expect(() => PortServices.parse('70000'), throwsFormatException);
      expect(() => PortServices.parse('10-5'), throwsFormatException);
      expect(() => PortServices.parse('1-2000'), throwsArgumentError);
    });
    test('service names come from the local table', () {
      expect(PortServices.nameFor(22), 'SSH');
      expect(PortServices.nameFor(62078), contains('iPhone'));
      expect(PortServices.nameFor(31337), isNull);
    });
  });

  group('PortScanner', () {
    test('timeout is reported separately from closed; response time only when the host answered', () async {
      final r = await PortScanner(
        prober: MapProber({22: PortState.open, 80: PortState.closed, 443: PortState.timeout, 8080: PortState.unknown}),
      ).scan(deviceId: 1, ip: '192.168.1.5', ports: const [8080, 22, 443, 80]);
      expect(r.map((e) => e.port), [22, 80, 443, 8080]);
      expect(r.map((e) => e.state), [PortState.open, PortState.closed, PortState.timeout, PortState.unknown]);
      expect(r[0].service, 'SSH');
      expect(r[0].responseMs, isNotNull);
      expect(r[2].responseMs, isNull);
    });

    test('real loopback check: listening port is open', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) => s.destroy());
      final r = await PortScanner().scan(
        deviceId: 1,
        ip: '127.0.0.1',
        ports: [server.port],
        timeout: const Duration(seconds: 2),
      );
      expect(r.single.state, PortState.open);
      await server.close();
    });

    test('refuses runs above the cap', () {
      expect(
        () => PortScanner(prober: MapProber({})).scan(deviceId: 1, ip: 'x', ports: List.generate(1100, (i) => i + 1)),
        throwsArgumentError,
      );
    });
  });

  group('PortDiff', () {
    PortResult r(int p, PortState s) => PortResult(deviceId: 1, runAt: DateTime(2026), port: p, state: s);
    test('only compares ports checked in both runs', () {
      final d = PortDiff.compare(
        [r(22, PortState.open), r(80, PortState.closed), r(443, PortState.open)],
        [r(22, PortState.closed), r(80, PortState.open), r(8080, PortState.open)],
      );
      expect(d.newlyOpen, [80]);
      expect(d.noLongerOpen, [22]);
    });
  });

  group('PortRepository', () {
    late AppDatabase db;
    setUp(() async => db = await openTestDb());
    tearDown(() => db.close());

    test('stores runs and returns the latest', () async {
      final devId = await db.db.insert(
        'devices',
        Device(networkKey: 'n', ip: '1.1.1.1', firstSeen: DateTime(2026), lastSeen: DateTime(2026)).toMap(),
      );
      final repo = PortRepository(db.db);
      final t1 = DateTime(2026, 1, 1), t2 = DateTime(2026, 1, 2);
      await repo.saveRun([PortResult(deviceId: devId, runAt: t1, port: 22, state: PortState.open)]);
      await repo.saveRun([
        PortResult(deviceId: devId, runAt: t2, port: 22, state: PortState.closed),
        PortResult(deviceId: devId, runAt: t2, port: 80, state: PortState.open, service: 'HTTP'),
      ]);
      expect(await repo.runs(devId), [t2, t1]);
      expect((await repo.latest(devId)).length, 2);
      expect(await repo.latestOpenPortsByDevice(), {
        devId: [80],
      });
    });
  });

  group('MAC / OUI', () {
    test('normalises and rejects placeholders', () {
      expect(Mac.normalize('B8-27-EB-12-34-56'), 'b8:27:eb:12:34:56');
      expect(Mac.normalize('b827.eb12.3456'), 'b8:27:eb:12:34:56');
      expect(Mac.normalize('00:00:00:00:00:00'), isNull);
      expect(Mac.normalize('zz'), isNull);
    });
    test('vendor only for globally administered MACs in the table', () {
      expect(OuiVendors.lookup('b8:27:eb:12:34:56'), 'Raspberry Pi');
      expect(OuiVendors.lookup('da:a1:19:00:00:01'), isNull, reason: 'randomized MAC');
      expect(Mac.isLocallyAdministered('da:a1:19:00:00:01'), isTrue);
      expect(OuiVendors.lookup('12:34:56:00:00:01'), isNull);
      expect(OuiVendors.lookup(null), isNull);
    });
  });
}
