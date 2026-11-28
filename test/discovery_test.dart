import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/net/tcp_probe.dart';
import 'package:network_mapper_pro/features/scan/data/arp_table.dart';
import 'package:network_mapper_pro/features/scan/data/discovery_service.dart';

/// Fake network: ip -> port -> state.
class FakeProber implements TcpProber {
  FakeProber(this.net);
  final Map<String, Map<int, PortState>> net;
  int calls = 0;
  int inFlight = 0, maxInFlight = 0;

  @override
  Future<ProbeResult> probe(String host, int port, Duration timeout) async {
    calls++;
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    await Future<void>.delayed(const Duration(milliseconds: 2));
    inFlight--;
    final s = net[host]?[port] ?? PortState.timeout;
    return ProbeResult(s, Duration(milliseconds: s == PortState.timeout ? timeout.inMilliseconds : 3 + port % 5));
  }
}

class MissingArp extends ArpTable {
  const MissingArp() : super(path: '/nonexistent/arp');
}

void main() {
  group('DiscoveryService', () {
    final targets = [for (var i = 1; i <= 20; i++) '192.168.1.$i'];

    test('open AND refused ports prove a host is alive; timeouts do not', () async {
      final prober = FakeProber({
        '192.168.1.1': {80: PortState.open, 443: PortState.open, 53: PortState.open},
        '192.168.1.5': {22: PortState.closed}, // RST only
        '192.168.1.9': {80: PortState.unknown},
      });
      final svc = DiscoveryService(
        prober: prober,
        arp: const MissingArp(),
        reverseLookup: (ip, _) async => ip == '192.168.1.1' ? 'router.lan' : null,
      );
      final progress = <int>[];
      final r = await svc.discover(
        targets: targets,
        ports: const [80, 443, 22, 53],
        socketBudget: 16,
        onProgress: (p) => progress.add(p.done),
      );
      expect(r.hosts.map((h) => h.ip), ['192.168.1.1', '192.168.1.5']);
      final router = r.hosts.first;
      expect(router.openPorts, {80, 443, 53});
      expect(router.method, startsWith('tcp-open:'));
      expect(router.hostname, 'router.lan');
      expect(r.hosts[1].method, 'tcp-refused:22');
      expect(r.hosts[1].openPorts, isEmpty);
      expect(r.macAvailable, isFalse);
      expect(progress.last, targets.length);
    });

    test('respects the socket budget (bounded concurrency)', () async {
      final prober = FakeProber({});
      final svc = DiscoveryService(prober: prober, arp: const MissingArp(), reverseLookup: (_, _) async => null);
      await svc.discover(targets: targets, ports: const [80, 443, 22, 445], socketBudget: 8, resolveHostnames: false);
      expect(prober.calls, targets.length * 4);
      expect(prober.maxInFlight, lessThanOrEqualTo(8));
    });

    test('self IP is always reported and cancellation stops early', () async {
      final prober = FakeProber({});
      final svc = DiscoveryService(prober: prober, arp: const MissingArp(), reverseLookup: (_, _) async => null);
      final cancel = CancelFlag();
      final r = await svc.discover(
        targets: targets,
        ports: const [80],
        socketBudget: 1,
        selfIp: '192.168.1.1',
        cancel: cancel,
        onProgress: (p) {
          if (p.done >= 3) cancel.cancel();
        },
      );
      expect(r.cancelled, isTrue);
      expect(r.hosts.single.method, 'self');
      expect(prober.calls, lessThan(targets.length));
    });

    test('ARP entries add MACs and ARP-only hosts', () async {
      final dir = await Directory.systemTemp.createTemp('arp');
      final f = File('${dir.path}/arp')
        ..writeAsStringSync(
          'IP address       HW type     Flags       HW address            Mask     Device\n'
          '192.168.1.1      0x1         0x2         b8:27:eb:12:34:56     *        wlan0\n'
          '192.168.1.7      0x1         0x2         00:11:32:aa:bb:cc     *        wlan0\n'
          '192.168.1.8      0x1         0x0         00:00:00:00:00:00     *        wlan0\n'
          '10.0.0.1         0x1         0x2         00:11:22:33:44:55     *        eth9\n',
        );
      final prober = FakeProber({
        '192.168.1.1': {80: PortState.open},
      });
      final svc = DiscoveryService(
        prober: prober,
        arp: ArpTable(path: f.path),
        reverseLookup: (_, _) async => null,
      );
      final r = await svc.discover(targets: targets, ports: const [80]);
      expect(r.macAvailable, isTrue);
      expect(r.hosts.map((h) => h.ip), ['192.168.1.1', '192.168.1.7']);
      expect(r.hosts[0].mac, 'b8:27:eb:12:34:56');
      expect(r.hosts[1].method, 'arp');
      await dir.delete(recursive: true);
    });
  });

  group('ArpTable.parse', () {
    test('ignores incomplete entries and zero MACs', () {
      final e = ArpTable.parse(
        'header\n192.168.0.2 0x1 0x0 aa:bb:cc:dd:ee:ff * wlan0\n192.168.0.3 0x1 0x2 AA-BB-CC-DD-EE-01 * wlan0\n',
      );
      expect(e.single.ip, '192.168.0.3');
      expect(e.single.mac, 'aa:bb:cc:dd:ee:01');
    });
  });

  group('SocketTcpProber (loopback)', () {
    test('classifies open and closed ports on 127.0.0.1', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((s) => s.destroy());
      final openPort = server.port;
      final tmp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = tmp.port;
      await tmp.close();

      const p = SocketTcpProber();
      final open = await p.probe('127.0.0.1', openPort, const Duration(seconds: 2));
      final closed = await p.probe('127.0.0.1', closedPort, const Duration(seconds: 2));
      expect(open.state, PortState.open);
      expect(open.hostAlive, isTrue);
      expect(closed.state, PortState.closed);
      expect(closed.hostAlive, isTrue);
      await server.close();
    });
  });

  group('classifySocketError', () {
    test('maps errno and timeouts without relying on locale', () {
      expect(
        classifySocketError(const SocketException('x', osError: OSError('Connection refused', 111))),
        PortState.closed,
      );
      expect(classifySocketError(const SocketException('x', osError: OSError('whatever', 61))), PortState.closed);
      expect(classifySocketError(TimeoutException('t')), PortState.timeout);
      expect(
        classifySocketError(const SocketException('x', osError: OSError('No route to host', 113))),
        PortState.unknown,
      );
      expect(classifySocketError(StateError('?')), PortState.unknown);
    });
  });
}
