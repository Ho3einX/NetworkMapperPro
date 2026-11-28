import 'package:material_ui/material_ui.dart';

import '../../../core/net/oui.dart';

enum DeviceCategory {
  router('روتر / گیت‌وی', Icons.router),
  smartphone('گوشی هوشمند', Icons.smartphone),
  computer('رایانه', Icons.computer),
  printer('چاپگر', Icons.print),
  smartTv('تلویزیون هوشمند', Icons.tv),
  iot('اینترنت اشیا', Icons.sensors),
  unknown('ناشناخته', Icons.device_unknown);

  const DeviceCategory(this.label, this.icon);
  final String label;
  final IconData icon;

  static DeviceCategory parse(String? s) =>
      DeviceCategory.values.firstWhere((e) => e.name == s, orElse: () => DeviceCategory.unknown);
}

/// Best-effort category from evidence we actually observed (gateway role, open ports,
/// OUI vendor, reverse-DNS name). Returns [DeviceCategory.unknown] rather than guessing.
/// The UI labels this as "inferred" and the user can override it.
DeviceCategory inferCategory({
  required bool isGateway,
  Set<int> openPorts = const {},
  String? vendor,
  String? hostname,
}) {
  if (isGateway) return DeviceCategory.router;
  final h = (hostname ?? '').toLowerCase();
  bool hn(List<String> keys) => keys.any(h.contains);

  if (openPorts.contains(9100) ||
      openPorts.contains(631) ||
      openPorts.contains(515) ||
      hn(['printer', 'epson', 'canon', 'brother', 'laserjet', 'officejet'])) {
    return DeviceCategory.printer;
  }
  if (vendor == 'Brother') return DeviceCategory.printer;
  if (openPorts.contains(62078) ||
      hn(['iphone', 'ipad', 'android', 'galaxy', 'pixel', 'redmi', 'xiaomi', 'oneplus', 'huawei-p', 'phone'])) {
    return DeviceCategory.smartphone;
  }
  if (openPorts.contains(8009) || hn(['tv', 'roku', 'chromecast', 'appletv', 'bravia', 'firetv']) || vendor == 'Roku') {
    return DeviceCategory.smartTv;
  }
  if (OuiVendors.iotVendors.contains(vendor) ||
      openPorts.contains(1883) ||
      openPorts.contains(8883) ||
      hn(['esp', 'tasmota', 'shelly', 'sonoff', 'hue', 'nest', 'camera', 'cam'])) {
    return DeviceCategory.iot;
  }
  if (OuiVendors.routerVendors.contains(vendor) &&
      (openPorts.contains(80) || openPorts.contains(443)) &&
      openPorts.contains(53)) {
    return DeviceCategory.router;
  }
  if (openPorts.contains(3389) ||
      openPorts.contains(445) ||
      openPorts.contains(139) ||
      openPorts.contains(5900) ||
      hn(['desktop', 'laptop', 'macbook', 'imac', 'pc', 'workstation'])) {
    return DeviceCategory.computer;
  }
  return DeviceCategory.unknown;
}

@immutable
class Device {
  const Device({
    this.id,
    required this.networkKey,
    required this.ip,
    this.mac,
    this.hostname,
    this.vendor,
    this.category = DeviceCategory.unknown,
    this.categoryManual = false,
    this.customName,
    this.isGateway = false,
    this.isSelf = false,
    required this.firstSeen,
    required this.lastSeen,
    this.isOnline = true,
    this.lastResponseMs,
    this.detectionMethod,
    this.notes,
    this.favorite = false,
  });

  final int? id;
  final String networkKey;
  final String ip;
  final String? mac;
  final String? hostname;
  final String? vendor;
  final DeviceCategory category;
  final bool categoryManual;
  final String? customName;
  final bool isGateway;
  final bool isSelf;
  final DateTime firstSeen;
  final DateTime lastSeen;
  final bool isOnline;
  final int? lastResponseMs;
  final String? detectionMethod;
  final String? notes;
  final bool favorite;

  /// Display name: user name → hostname → IP.
  String get displayName => (customName?.isNotEmpty ?? false) ? customName! : (hostname ?? ip);

  Map<String, Object?> toMap() => {
    'id': ?id,
    'network_key': networkKey,
    'ip': ip,
    'mac': mac,
    'hostname': hostname,
    'vendor': vendor,
    'category': category.name,
    'category_manual': categoryManual ? 1 : 0,
    'custom_name': customName,
    'is_gateway': isGateway ? 1 : 0,
    'is_self': isSelf ? 1 : 0,
    'first_seen': firstSeen.millisecondsSinceEpoch,
    'last_seen': lastSeen.millisecondsSinceEpoch,
    'is_online': isOnline ? 1 : 0,
    'last_response_ms': lastResponseMs,
    'detection_method': detectionMethod,
    'notes': notes,
    'favorite': favorite ? 1 : 0,
  };

  factory Device.fromMap(Map<String, Object?> m) => Device(
    id: m['id'] as int?,
    networkKey: m['network_key'] as String,
    ip: m['ip'] as String,
    mac: m['mac'] as String?,
    hostname: m['hostname'] as String?,
    vendor: m['vendor'] as String?,
    category: DeviceCategory.parse(m['category'] as String?),
    categoryManual: (m['category_manual'] as int? ?? 0) == 1,
    customName: m['custom_name'] as String?,
    isGateway: (m['is_gateway'] as int? ?? 0) == 1,
    isSelf: (m['is_self'] as int? ?? 0) == 1,
    firstSeen: DateTime.fromMillisecondsSinceEpoch(m['first_seen'] as int),
    lastSeen: DateTime.fromMillisecondsSinceEpoch(m['last_seen'] as int),
    isOnline: (m['is_online'] as int? ?? 0) == 1,
    lastResponseMs: m['last_response_ms'] as int?,
    detectionMethod: m['detection_method'] as String?,
    notes: m['notes'] as String?,
    favorite: (m['favorite'] as int? ?? 0) == 1,
  );
}
