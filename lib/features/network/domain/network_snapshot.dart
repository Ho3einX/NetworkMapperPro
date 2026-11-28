import 'package:material_ui/material_ui.dart';

import '../../../core/net/ipv4.dart';

/// What we could learn about the active network. Every field is nullable because
/// Android may hide it (no permission, not Wi-Fi, OEM restrictions).
@immutable
class NetworkSnapshot {
  const NetworkSnapshot({
    required this.connected,
    this.transport = 'unknown',
    this.ssid,
    this.bssid,
    this.ip,
    this.prefixLength,
    this.gateway,
    this.dnsServers = const [],
    this.interfaceName,
    this.privateDnsActive,
    this.ssidNeedsPermission = false,
  });

  final bool connected;
  final String transport;
  final String? ssid;
  final String? bssid;
  final String? ip;
  final int? prefixLength;
  final String? gateway;
  final List<String> dnsServers;
  final String? interfaceName;
  final bool? privateDnsActive;
  final bool ssidNeedsPermission;

  Subnet? get subnet {
    if (ip == null || prefixLength == null || !Ipv4.isValid(ip)) return null;
    return Subnet(ip!, prefixLength!);
  }

  String? get mask => prefixLength == null ? null : Ipv4.fromInt(Ipv4.maskFromPrefix(prefixLength!));

  /// Only local, private networks may be scanned.
  bool get scannable => connected && subnet != null && Ipv4.isPrivate(ip!) && transport != 'cellular';

  /// Stable key used to keep devices of different networks apart.
  String? get networkKey => subnet == null ? null : '${subnet!.cidr}|${gateway ?? '-'}';

  String get transportLabel => switch (transport) {
    'wifi' => 'وای‌فای',
    'ethernet' => 'اترنت',
    'cellular' => 'داده همراه',
    'vpn' => 'VPN',
    _ => 'نامشخص',
  };
}
