import 'dart:io';

import '../../../core/net/oui.dart';

/// One complete entry of the kernel ARP cache.
class ArpEntry {
  const ArpEntry(this.ip, this.mac, this.device);
  final String ip;
  final String mac;
  final String device;
}

/// Reads `/proc/net/arp`.
///
/// On Android 10+ (API 29) this file is not readable by normal apps (SELinux), so the
/// result is usually [ArpReadResult.unavailable] and MAC addresses / vendors simply
/// stay unknown. We never invent them.
class ArpTable {
  const ArpTable({this.path = '/proc/net/arp'});
  final String path;

  Future<ArpReadResult> read() async {
    try {
      final text = await File(path).readAsString();
      return ArpReadResult(parse(text), available: true);
    } catch (_) {
      return const ArpReadResult([], available: false);
    }
  }

  /// Parses the Linux ARP table format. Only "complete" entries (flags 0x2) with a
  /// real MAC are returned.
  static List<ArpEntry> parse(String text) {
    final out = <ArpEntry>[];
    final lines = text.split('\n');
    for (final line in lines.skip(1)) {
      final cols = line.trim().split(RegExp(r'\s+'));
      if (cols.length < 6) continue;
      final flags = int.tryParse(cols[2].replaceFirst('0x', ''), radix: 16) ?? 0;
      if (flags & 0x2 == 0) continue;
      final mac = Mac.normalize(cols[3]);
      if (mac == null) continue;
      out.add(ArpEntry(cols[0], mac, cols[5]));
    }
    return out;
  }
}

class ArpReadResult {
  const ArpReadResult(this.entries, {required this.available});
  final List<ArpEntry> entries;
  final bool available;
}
