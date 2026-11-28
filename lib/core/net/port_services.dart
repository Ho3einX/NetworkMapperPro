/// Local, offline mapping of well-known TCP ports to service names.
/// The name only says what usually listens there; it is not a fingerprint.
class PortServices {
  PortServices._();

  static const Map<int, String> names = {
    20: 'FTP-data',
    21: 'FTP',
    22: 'SSH',
    23: 'Telnet',
    25: 'SMTP',
    53: 'DNS',
    67: 'DHCP',
    80: 'HTTP',
    81: 'HTTP-alt',
    88: 'Kerberos',
    110: 'POP3',
    111: 'RPCbind',
    119: 'NNTP',
    123: 'NTP',
    135: 'MS-RPC',
    137: 'NetBIOS-NS',
    139: 'NetBIOS/SMB',
    143: 'IMAP',
    161: 'SNMP',
    389: 'LDAP',
    443: 'HTTPS',
    445: 'SMB',
    465: 'SMTPS',
    515: 'LPD (printer)',
    548: 'AFP',
    554: 'RTSP',
    587: 'SMTP-submission',
    631: 'IPP (printer)',
    636: 'LDAPS',
    853: 'DNS-over-TLS',
    873: 'rsync',
    993: 'IMAPS',
    995: 'POP3S',
    1080: 'SOCKS',
    1194: 'OpenVPN',
    1433: 'MSSQL',
    1521: 'Oracle DB',
    1723: 'PPTP',
    1883: 'MQTT',
    1900: 'UPnP/SSDP',
    2049: 'NFS',
    2375: 'Docker API',
    3000: 'Dev HTTP',
    3128: 'HTTP proxy',
    3306: 'MySQL',
    3389: 'RDP',
    3689: 'DAAP (iTunes)',
    4000: 'HTTP-alt',
    5000: 'UPnP/HTTP-alt',
    5001: 'HTTPS-alt',
    5060: 'SIP',
    5222: 'XMPP',
    5353: 'mDNS',
    5432: 'PostgreSQL',
    5555: 'ADB',
    5900: 'VNC',
    6379: 'Redis',
    6443: 'Kubernetes API',
    7000: 'AirPlay',
    7547: 'TR-069 (CWMP)',
    8000: 'HTTP-alt',
    8008: 'HTTP-alt / Chromecast',
    8009: 'Chromecast (CASTV2)',
    8080: 'HTTP-proxy/alt',
    8081: 'HTTP-alt',
    8443: 'HTTPS-alt',
    8883: 'MQTT over TLS',
    8888: 'HTTP-alt',
    9000: 'HTTP-alt',
    9090: 'HTTP-alt',
    9100: 'JetDirect (printer)',
    9200: 'Elasticsearch',
    10000: 'Webmin',
    27017: 'MongoDB',
    32400: 'Plex',
    49152: 'UPnP',
    62078: 'Apple lockdownd (iPhone/iPad)',
  };

  static String? nameFor(int port) => names[port];

  /// Ports probed when the user picks "common ports".
  static const common = [
    21,
    22,
    23,
    25,
    53,
    80,
    110,
    135,
    139,
    143,
    443,
    445,
    515,
    548,
    554,
    631,
    993,
    1883,
    3306,
    3389,
    5000,
    5353,
    5555,
    5900,
    7000,
    8000,
    8008,
    8009,
    8080,
    8443,
    8883,
    9100,
    32400,
    62078,
  ];

  /// Ports used to decide "is a host alive?" during discovery. A refusal (RST) on any of
  /// these also proves the host is up.
  static const discoveryQuick = [80, 443, 22, 445, 62078, 8080];
  static const discoveryStandard = [80, 443, 22, 445, 139, 53, 62078, 8080, 7000, 8008, 9100, 554, 5000, 1883];

  /// Hard cap on a single port assessment run (keeps checks polite, never a flood).
  static const maxPortsPerRun = 1024;

  /// Parses "22, 80, 8000-8100" into a sorted, de-duplicated list. Throws on bad input
  /// or when more than [maxPortsPerRun] ports would be checked.
  static List<int> parse(String input) {
    final out = <int>{};
    for (final raw in input.split(RegExp(r'[\s,;]+'))) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      if (t.contains('-')) {
        final p = t.split('-');
        if (p.length != 2) throw FormatException('Invalid range', t);
        final a = int.tryParse(p[0]), b = int.tryParse(p[1]);
        if (a == null || b == null || a < 1 || b > 65535 || b < a) throw FormatException('Invalid range', t);
        if (b - a + 1 > maxPortsPerRun) throw ArgumentError('Range too large');
        for (var i = a; i <= b; i++) {
          out.add(i);
        }
      } else {
        final v = int.tryParse(t);
        if (v == null || v < 1 || v > 65535) throw FormatException('Invalid port', t);
        out.add(v);
      }
      if (out.length > maxPortsPerRun) throw ArgumentError('Too many ports (max $maxPortsPerRun)');
    }
    return out.toList()..sort();
  }
}
