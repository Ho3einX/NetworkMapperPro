/// MAC helpers and a small, offline OUI → vendor table.
///
/// The table is intentionally small (common home/office vendors) and was curated
/// from the public IEEE MA-L registry. Vendors own many prefixes, so a miss simply
/// means "unknown" — the app never guesses a vendor from anything other than a
/// real, globally-administered MAC address.
class Mac {
  Mac._();

  static final _hex = RegExp(r'^[0-9a-f]{12}$');

  /// Normalises "AA-BB-CC-DD-EE-FF" / "aabb.ccdd.eeff" to "aa:bb:cc:dd:ee:ff"; null if invalid
  /// or the all-zero placeholder Android/Linux report for incomplete ARP entries.
  static String? normalize(String? raw) {
    if (raw == null) return null;
    final h = raw.toLowerCase().replaceAll(RegExp(r'[^0-9a-f]'), '');
    if (!_hex.hasMatch(h)) return null;
    if (h == '000000000000' || h == 'ffffffffffff') return null;
    return [for (var i = 0; i < 12; i += 2) h.substring(i, i + 2)].join(':');
  }

  /// Locally-administered bit set: typically a randomized/private Wi-Fi MAC (Android 10+, iOS 14+).
  static bool isLocallyAdministered(String mac) => (int.parse(mac.substring(0, 2), radix: 16) & 0x02) != 0;

  static String oui(String mac) => mac.substring(0, 8).toUpperCase();
}

class OuiVendors {
  OuiVendors._();

  static const Map<String, String> table = {
    // Apple
    '00:03:93': 'Apple', '00:0A:95': 'Apple', '00:1E:C2': 'Apple', '28:CF:E9': 'Apple',
    // Google / Nest
    '00:1A:11': 'Google', 'F4:F5:D8': 'Google', '3C:5A:B4': 'Google', '18:B4:30': 'Nest Labs',
    // Raspberry Pi
    'B8:27:EB': 'Raspberry Pi', 'DC:A6:32': 'Raspberry Pi', 'E4:5F:01': 'Raspberry Pi',
    // Virtualisation
    '00:50:56': 'VMware', '00:0C:29': 'VMware', '00:05:69': 'VMware', '08:00:27': 'VirtualBox',
    '00:15:5D': 'Microsoft (Hyper-V)', '00:50:F2': 'Microsoft',
    // Espressif (ESP8266/ESP32 IoT modules)
    '24:0A:C4': 'Espressif', '30:AE:A4': 'Espressif', '84:F3:EB': 'Espressif', 'EC:FA:BC': 'Espressif',
    // Routers / network gear
    '50:C7:BF': 'TP-Link', 'F4:F2:6D': 'TP-Link', '14:CC:20': 'TP-Link',
    '00:14:6C': 'Netgear', '00:09:5B': 'Netgear', 'A0:63:91': 'Netgear',
    '00:1C:10': 'Cisco-Linksys', '00:18:39': 'Cisco-Linksys', '00:25:9C': 'Cisco-Linksys', '00:00:0C': 'Cisco',
    '00:0C:42': 'MikroTik', '4C:5E:0C': 'MikroTik',
    '00:15:6D': 'Ubiquiti', '00:27:22': 'Ubiquiti', '24:A4:3C': 'Ubiquiti', '80:2A:A8': 'Ubiquiti',
    'F0:9F:C2': 'Ubiquiti', 'DC:9F:DB': 'Ubiquiti',
    '00:04:0E': 'AVM (FRITZ!Box)', 'C0:25:06': 'AVM (FRITZ!Box)',
    '00:05:5D': 'D-Link', '00:1B:11': 'D-Link', '00:1A:92': 'ASUS',
    '00:E0:FC': 'Huawei', '00:18:82': 'Huawei', '00:15:EB': 'ZTE', '00:0D:B9': 'PC Engines',
    // Chipsets / PCs
    '00:E0:4C': 'Realtek', '00:1B:21': 'Intel',
    // Phones / consumer
    '00:16:32': 'Samsung', '64:09:80': 'Xiaomi', '28:6C:07': 'Xiaomi',
    // Storage / media / IoT
    '00:11:32': 'Synology', '00:08:9B': 'QNAP', '00:90:A9': 'Western Digital',
    '00:0E:58': 'Sonos', '5C:AA:FD': 'Sonos', 'B0:A7:37': 'Roku', 'DC:3A:5E': 'Roku',
    '00:17:88': 'Philips Hue (Signify)', '00:24:E4': 'Withings',
    // Printers
    '00:80:77': 'Brother',
  };

  /// Vendor for a normalised MAC, or null when the MAC is randomized or not in the table.
  static String? lookup(String? mac) {
    if (mac == null) return null;
    if (Mac.isLocallyAdministered(mac)) return null;
    return table[Mac.oui(mac)];
  }

  /// Vendors whose products in this table are almost always IoT modules.
  static const iotVendors = {'Espressif', 'Philips Hue (Signify)', 'Withings', 'Nest Labs'};
  static const routerVendors = {
    'TP-Link',
    'Netgear',
    'Cisco-Linksys',
    'Cisco',
    'MikroTik',
    'Ubiquiti',
    'AVM (FRITZ!Box)',
    'D-Link',
    'ASUS',
    'Huawei',
    'ZTE',
    'PC Engines',
  };
}
