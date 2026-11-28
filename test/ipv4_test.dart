import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/net/ipv4.dart';

void main() {
  group('Ipv4', () {
    test('validates addresses', () {
      expect(Ipv4.isValid('192.168.1.1'), isTrue);
      expect(Ipv4.isValid('256.1.1.1'), isFalse);
      expect(Ipv4.isValid('1.2.3'), isFalse);
      expect(Ipv4.isValid('01.2.3.4'), isFalse);
      expect(Ipv4.isValid(null), isFalse);
    });

    test('int round trip', () {
      expect(Ipv4.fromInt(Ipv4.toInt('10.20.30.40')), '10.20.30.40');
      expect(Ipv4.toInt('0.0.0.1'), 1);
    });

    test('mask <-> prefix', () {
      expect(Ipv4.prefixFromMask('255.255.255.0'), 24);
      expect(Ipv4.prefixFromMask('255.255.252.0'), 22);
      expect(Ipv4.prefixFromMask('255.255.255.255'), 32);
      expect(() => Ipv4.prefixFromMask('255.0.255.0'), throwsFormatException);
      expect(Ipv4.fromInt(Ipv4.maskFromPrefix(20)), '255.255.240.0');
    });

    test('private ranges', () {
      for (final ip in ['10.1.2.3', '172.16.0.1', '172.31.255.1', '192.168.0.10', '100.64.1.1', '169.254.3.4']) {
        expect(Ipv4.isPrivate(ip), isTrue, reason: ip);
      }
      for (final ip in ['8.8.8.8', '172.32.0.1', '1.1.1.1', '193.168.1.1']) {
        expect(Ipv4.isPrivate(ip), isFalse, reason: ip);
      }
    });
  });

  group('Subnet', () {
    test('computes network, broadcast and hosts for /24', () {
      final s = Subnet.fromMask('192.168.1.57', '255.255.255.0');
      expect(s.cidr, '192.168.1.0/24');
      expect(s.broadcastAddress, '192.168.1.255');
      expect(s.hostCount, 254);
      final hosts = s.hosts().toList();
      expect(hosts.first, '192.168.1.1');
      expect(hosts.last, '192.168.1.254');
      expect(hosts.length, 254);
      expect(s.contains('192.168.1.200'), isTrue);
      expect(s.contains('192.168.2.1'), isFalse);
    });

    test('/30, /31 and /32 edge cases', () {
      expect(Subnet('10.0.0.5', 30).hosts().toList(), ['10.0.0.5', '10.0.0.6']);
      expect(Subnet('10.0.0.5', 31).hosts().toList(), ['10.0.0.4', '10.0.0.5']);
      expect(Subnet('10.0.0.5', 32).hosts().toList(), ['10.0.0.5']);
    });

    test('large subnets are clamped to the /24 around the device', () {
      final s = Subnet('10.8.3.77', 16);
      expect(s.hostCount, 65534);
      expect(s.clampAround('10.8.3.77').cidr, '10.8.3.0/24');
      expect(Subnet('192.168.1.10', 26).clampAround('192.168.1.10').cidr, '192.168.1.0/26');
    });

    test('parse CIDR', () {
      expect(Subnet.parse('192.168.5.9/28').cidr, '192.168.5.0/28');
      expect(() => Subnet.parse('192.168.5.9'), throwsFormatException);
    });
  });

  group('parseTargets', () {
    test('single IPs, ranges and CIDRs, de-duplicated', () {
      final t = parseTargets('192.168.1.10, 192.168.1.10-12 192.168.1.20-192.168.1.21;192.168.1.32/30');
      expect(t, [
        '192.168.1.10',
        '192.168.1.11',
        '192.168.1.12',
        '192.168.1.20',
        '192.168.1.21',
        '192.168.1.33',
        '192.168.1.34',
      ]);
    });

    test('rejects bad input and oversized ranges', () {
      expect(() => parseTargets('192.168.1.300'), throwsFormatException);
      expect(() => parseTargets('192.168.1.20-10'), throwsFormatException);
      expect(() => parseTargets('10.0.0.0/16'), throwsArgumentError);
      expect(() => parseTargets('10.0.0.1-10.0.10.1'), throwsArgumentError);
    });
  });
}
