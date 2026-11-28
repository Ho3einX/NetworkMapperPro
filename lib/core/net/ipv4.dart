/// IPv4 arithmetic used by discovery: parsing, masks, subnet ranges.
class Ipv4 {
  Ipv4._();

  static final _re = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$');

  static bool isValid(String? s) {
    if (s == null) return false;
    final m = _re.firstMatch(s.trim());
    if (m == null) return false;
    for (var i = 1; i <= 4; i++) {
      final v = int.parse(m.group(i)!);
      if (v > 255) return false;
      if (m.group(i)!.length > 1 && m.group(i)!.startsWith('0')) return false;
    }
    return true;
  }

  static int toInt(String s) {
    if (!isValid(s)) throw FormatException('Invalid IPv4 address', s);
    final p = s.trim().split('.').map(int.parse).toList();
    return (p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3];
  }

  static String fromInt(int v) => '${(v >> 24) & 255}.${(v >> 16) & 255}.${(v >> 8) & 255}.${v & 255}';

  static int maskFromPrefix(int prefix) {
    if (prefix < 0 || prefix > 32) throw RangeError.range(prefix, 0, 32, 'prefix');
    if (prefix == 0) return 0;
    return (0xFFFFFFFF << (32 - prefix)) & 0xFFFFFFFF;
  }

  /// Converts a dotted netmask to a prefix length; throws for non-contiguous masks.
  static int prefixFromMask(String mask) {
    final m = toInt(mask);
    var prefix = 0;
    var seenZero = false;
    for (var i = 31; i >= 0; i--) {
      final bit = (m >> i) & 1;
      if (bit == 1) {
        if (seenZero) throw FormatException('Non-contiguous netmask', mask);
        prefix++;
      } else {
        seenZero = true;
      }
    }
    return prefix;
  }

  /// RFC 1918 private ranges, plus CGNAT 100.64/10 and link-local 169.254/16.
  static bool isPrivate(String ip) {
    final v = toInt(ip);
    bool inNet(String net, int prefix) => (v & maskFromPrefix(prefix)) == (toInt(net) & maskFromPrefix(prefix));
    return inNet('10.0.0.0', 8) ||
        inNet('172.16.0.0', 12) ||
        inNet('192.168.0.0', 16) ||
        inNet('100.64.0.0', 10) ||
        inNet('169.254.0.0', 16);
  }

  static bool isLoopback(String ip) => (toInt(ip) >> 24) == 127;
}

/// An IPv4 subnet in CIDR form.
class Subnet {
  Subnet(String address, this.prefix) : network = Ipv4.toInt(address) & Ipv4.maskFromPrefix(prefix) {
    if (prefix < 0 || prefix > 32) throw RangeError.range(prefix, 0, 32, 'prefix');
  }

  factory Subnet.fromMask(String ip, String mask) => Subnet(ip, Ipv4.prefixFromMask(mask));

  /// Parses "192.168.1.0/24" (host bits are cleared).
  factory Subnet.parse(String cidr) {
    final parts = cidr.trim().split('/');
    if (parts.length != 2) throw FormatException('Expected a.b.c.d/nn', cidr);
    final prefix = int.tryParse(parts[1]);
    if (prefix == null) throw FormatException('Invalid prefix', cidr);
    return Subnet(parts[0], prefix);
  }

  final int network;
  final int prefix;

  int get mask => Ipv4.maskFromPrefix(prefix);
  int get broadcast => network | (~mask & 0xFFFFFFFF);
  String get networkAddress => Ipv4.fromInt(network);
  String get broadcastAddress => Ipv4.fromInt(broadcast);
  String get maskAddress => Ipv4.fromInt(mask);
  String get cidr => '$networkAddress/$prefix';

  /// Number of usable host addresses (RFC 3021 /31 has 2, /32 has 1).
  int get hostCount {
    if (prefix == 32) return 1;
    if (prefix == 31) return 2;
    return (1 << (32 - prefix)) - 2;
  }

  bool contains(String ip) => Ipv4.isValid(ip) && (Ipv4.toInt(ip) & mask) == network;

  /// Usable host addresses in ascending order (network/broadcast excluded for /0-/30).
  Iterable<String> hosts() sync* {
    if (prefix >= 31) {
      for (var v = network; v <= broadcast; v++) {
        yield Ipv4.fromInt(v);
      }
      return;
    }
    for (var v = network + 1; v < broadcast; v++) {
      yield Ipv4.fromInt(v);
    }
  }

  /// Large subnets are clamped to the /24 (or [maxPrefix]) around [ip] so a phone never
  /// sweeps thousands of addresses. Returns this subnet when it is already small enough.
  Subnet clampAround(String ip, {int maxPrefix = 24}) => prefix >= maxPrefix ? this : Subnet(ip, maxPrefix);

  @override
  bool operator ==(Object other) => other is Subnet && other.network == network && other.prefix == prefix;
  @override
  int get hashCode => Object.hash(network, prefix);
  @override
  String toString() => cidr;
}

/// Parses a user-supplied target list: single IPs, CIDRs and ranges like
/// 192.168.1.10-192.168.1.40 or 192.168.1.10-40. Throws [FormatException] on bad input
/// and [ArgumentError] when more than [maxHosts] addresses would be produced.
List<String> parseTargets(String input, {int maxHosts = 1024}) {
  final out = <String>{};
  void add(String ip) {
    out.add(ip);
    if (out.length > maxHosts) throw ArgumentError('Too many targets (max $maxHosts)');
  }

  for (final raw in input.split(RegExp(r'[\s,;]+'))) {
    final t = raw.trim();
    if (t.isEmpty) continue;
    if (t.contains('/')) {
      final s = Subnet.parse(t);
      if (s.hostCount > maxHosts) throw ArgumentError('Subnet $t is too large (max $maxHosts hosts)');
      s.hosts().forEach(add);
    } else if (t.contains('-')) {
      final parts = t.split('-');
      if (parts.length != 2) throw FormatException('Invalid range', t);
      final start = Ipv4.toInt(parts[0]);
      final endStr = parts[1].contains('.')
          ? parts[1]
          : '${parts[0].substring(0, parts[0].lastIndexOf('.'))}.${parts[1]}';
      final end = Ipv4.toInt(endStr);
      if (end < start) throw FormatException('Range end before start', t);
      if (end - start + 1 > maxHosts) throw ArgumentError('Range $t is too large (max $maxHosts hosts)');
      for (var v = start; v <= end; v++) {
        add(Ipv4.fromInt(v));
      }
    } else {
      if (!Ipv4.isValid(t)) throw FormatException('Invalid IPv4 address', t);
      add(t);
    }
  }
  return out.toList();
}
