import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/core/net/tcp_probe.dart';
import 'package:network_mapper_pro/core/providers.dart';
import 'package:network_mapper_pro/features/network/data/network_info_service.dart';
import 'package:network_mapper_pro/features/network/domain/network_snapshot.dart';
import 'package:network_mapper_pro/features/scan/data/arp_table.dart';
import 'package:network_mapper_pro/features/scan/data/discovery_service.dart';
import 'package:network_mapper_pro/features/scan/domain/scan_models.dart';
import 'package:network_mapper_pro/features/scan/presentation/scan_controller.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'helpers/test_db.dart';

class FakeNetInfo extends NetworkInfoService {
  FakeNetInfo(this.snapshot);
  final NetworkSnapshot snapshot;
  @override
  Future<NetworkSnapshot> read() async => snapshot;
}

class LanProber implements TcpProber {
  @override
  Future<ProbeResult> probe(String host, int port, Duration timeout) async {
    final s = switch (host) {
      '192.168.50.1' => port == 80 || port == 53 ? PortState.open : PortState.closed,
      '192.168.50.30' => port == 62078 ? PortState.open : PortState.timeout,
      _ => PortState.timeout,
    };
    return ProbeResult(s, const Duration(milliseconds: 3));
  }
}

void main() {
  late AppDatabase db;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = await openTestDb();
  });
  tearDown(() => db.close());

  ProviderContainer container(NetworkSnapshot snap) => ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      networkInfoServiceProvider.overrideWithValue(FakeNetInfo(snap)),
      discoveryServiceProvider.overrideWithValue(
        DiscoveryService(
          prober: LanProber(),
          arp: const ArpTable(path: '/nonexistent'),
          reverseLookup: (ip, _) async => null,
        ),
      ),
    ],
  );

  test('end-to-end quick scan: discovery -> devices -> scan history', () async {
    final c = container(
      const NetworkSnapshot(
        connected: true,
        transport: 'wifi',
        ip: '192.168.50.20',
        prefixLength: 24,
        gateway: '192.168.50.1',
      ),
    );
    addTearDown(c.dispose);
    await c.read(scanControllerProvider.notifier).start(ScanType.quick);
    final st = c.read(scanControllerProvider);
    expect(st.error, isNull);
    expect(st.alive, 3); // gateway, iPhone-like host, self
    expect(st.macAvailable, isFalse);
    expect(st.unresponsive.length, 254 - 3);
    final devices = await c.read(devicesProvider.future);
    expect(devices.map((d) => d.ip).toSet(), {'192.168.50.1', '192.168.50.20', '192.168.50.30'});
    expect(devices.firstWhere((d) => d.ip == '192.168.50.1').isGateway, isTrue);
    expect((await c.read(scansProvider.future)).single.status, 'completed');
  });

  test('refuses cellular / public networks and public custom targets', () async {
    final cell = container(
      const NetworkSnapshot(connected: true, transport: 'cellular', ip: '10.20.30.40', prefixLength: 24),
    );
    addTearDown(cell.dispose);
    await cell.read(scanControllerProvider.notifier).start(ScanType.quick);
    expect(cell.read(scanControllerProvider).error, isNotNull);

    final lan = container(
      const NetworkSnapshot(
        connected: true,
        transport: 'wifi',
        ip: '192.168.50.20',
        prefixLength: 24,
        gateway: '192.168.50.1',
      ),
    );
    addTearDown(lan.dispose);
    await lan.read(scanControllerProvider.notifier).start(ScanType.custom, customTargets: ['8.8.8.8']);
    expect(lan.read(scanControllerProvider).error, contains('8.8.8.8'));
    expect(await db.db.query('scans'), isEmpty);
  });
}
