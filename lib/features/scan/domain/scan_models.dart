import 'package:material_ui/material_ui.dart';

enum ScanType {
  quick('سریع'),
  standard('استاندارد'),
  custom('سفارشی');

  const ScanType(this.label);
  final String label;
  static ScanType parse(String? s) => ScanType.values.firstWhere((e) => e.name == s, orElse: () => ScanType.quick);
}

/// A host that proved it is alive during discovery, with the evidence for it.
@immutable
class DiscoveredHost {
  const DiscoveredHost({
    required this.ip,
    required this.method,
    this.responseMs,
    this.openPorts = const {},
    this.hostname,
    this.mac,
  });

  final String ip;

  /// How we know it is alive: `tcp-open:80`, `tcp-refused:443`, `arp`, `self`.
  final String method;
  final int? responseMs;
  final Set<int> openPorts;
  final String? hostname;
  final String? mac;

  DiscoveredHost copyWith({String? hostname, String? mac, String? method}) => DiscoveredHost(
    ip: ip,
    method: method ?? this.method,
    responseMs: responseMs,
    openPorts: openPorts,
    hostname: hostname ?? this.hostname,
    mac: mac ?? this.mac,
  );
}

@immutable
class ScanRecord {
  const ScanRecord({
    required this.id,
    required this.startedAt,
    this.finishedAt,
    required this.type,
    required this.subnet,
    this.localIp,
    this.gateway,
    this.ssid,
    this.portsProbed,
    required this.hostsProbed,
    required this.hostsAlive,
    required this.newDevices,
    required this.status,
    this.macSource,
  });

  final int id;
  final DateTime startedAt;
  final DateTime? finishedAt;
  final ScanType type;
  final String subnet;
  final String? localIp;
  final String? gateway;
  final String? ssid;
  final String? portsProbed;
  final int hostsProbed;
  final int hostsAlive;
  final int newDevices;
  final String status;
  final String? macSource;

  Duration? get duration => finishedAt?.difference(startedAt);

  factory ScanRecord.fromMap(Map<String, Object?> m) => ScanRecord(
    id: m['id'] as int,
    startedAt: DateTime.fromMillisecondsSinceEpoch(m['started_at'] as int),
    finishedAt: m['finished_at'] == null ? null : DateTime.fromMillisecondsSinceEpoch(m['finished_at'] as int),
    type: ScanType.parse(m['scan_type'] as String?),
    subnet: m['subnet'] as String,
    localIp: m['local_ip'] as String?,
    gateway: m['gateway'] as String?,
    ssid: m['ssid'] as String?,
    portsProbed: m['ports_probed'] as String?,
    hostsProbed: m['hosts_probed'] as int? ?? 0,
    hostsAlive: m['hosts_alive'] as int? ?? 0,
    newDevices: m['new_devices'] as int? ?? 0,
    status: m['status'] as String? ?? 'unknown',
    macSource: m['mac_source'] as String?,
  );
}

/// A device's appearance in one scan.
@immutable
class ScanDeviceEntry {
  const ScanDeviceEntry({
    required this.deviceId,
    required this.ip,
    this.hostname,
    this.responseMs,
    this.method,
    this.isNew = false,
  });
  final int deviceId;
  final String ip;
  final String? hostname;
  final int? responseMs;
  final String? method;
  final bool isNew;

  factory ScanDeviceEntry.fromMap(Map<String, Object?> m) => ScanDeviceEntry(
    deviceId: m['device_id'] as int,
    ip: m['ip'] as String,
    hostname: m['hostname'] as String?,
    responseMs: m['response_ms'] as int?,
    method: m['detection_method'] as String?,
    isNew: (m['is_new'] as int? ?? 0) == 1,
  );
}

/// Difference between two scans of the same network.
@immutable
class ScanComparison {
  const ScanComparison({
    required this.appeared,
    required this.disappeared,
    required this.common,
    required this.changed,
  });
  final List<ScanDeviceEntry> appeared;
  final List<ScanDeviceEntry> disappeared;
  final List<ScanDeviceEntry> common;

  /// Devices present in both scans whose IP or hostname changed (old, new).
  final List<(ScanDeviceEntry, ScanDeviceEntry)> changed;

  static ScanComparison compare(List<ScanDeviceEntry> older, List<ScanDeviceEntry> newer) {
    final o = {for (final e in older) e.deviceId: e};
    final n = {for (final e in newer) e.deviceId: e};
    final appeared = [
      for (final e in newer)
        if (!o.containsKey(e.deviceId)) e,
    ];
    final disappeared = [
      for (final e in older)
        if (!n.containsKey(e.deviceId)) e,
    ];
    final common = [
      for (final e in newer)
        if (o.containsKey(e.deviceId)) e,
    ];
    final changed = <(ScanDeviceEntry, ScanDeviceEntry)>[
      for (final e in common)
        if (o[e.deviceId]!.ip != e.ip || o[e.deviceId]!.hostname != e.hostname) (o[e.deviceId]!, e),
    ];
    return ScanComparison(appeared: appeared, disappeared: disappeared, common: common, changed: changed);
  }
}
