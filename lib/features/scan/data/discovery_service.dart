import 'dart:async';
import 'dart:io';

import '../../../core/net/tcp_probe.dart';
import '../domain/scan_models.dart';
import 'arp_table.dart';

/// Live progress of a discovery run.
class DiscoveryProgress {
  const DiscoveryProgress({required this.done, required this.total, required this.phase, required this.found});
  final int done;
  final int total;
  final DiscoveryPhase phase;
  final List<DiscoveredHost> found;
  double get fraction => total == 0 ? 0 : done / total;
}

enum DiscoveryPhase {
  probing('بررسی میزبان‌ها با اتصال TCP'),
  arp('خواندن جدول ARP'),
  hostnames('دریافت نام میزبان‌ها (DNS معکوس)'),
  done('پایان');

  const DiscoveryPhase(this.label);
  final String label;
}

/// Cancels a running discovery.
class CancelFlag {
  bool _cancelled = false;
  bool get cancelled => _cancelled;
  void cancel() => _cancelled = true;
}

typedef ReverseLookup = Future<String?> Function(String ip, Duration timeout);

Future<String?> systemReverseLookup(String ip, Duration timeout) async {
  try {
    final r = await InternetAddress(ip).reverse().timeout(timeout);
    final h = r.host.trim();
    if (h.isEmpty || h == ip) return null;
    return h.endsWith('.') ? h.substring(0, h.length - 1) : h;
  } catch (_) {
    return null;
  }
}

/// Finds responsive hosts without root:
///
/// 1. For every target, TCP connect probes to a few common ports run in parallel.
///    A completed handshake (open) **or** a reset (refused) proves the host is alive.
///    Hosts that drop everything (many phones, firewalled PCs) can't be seen this way
///    and are honestly not reported.
/// 2. The kernel ARP cache is read if the OS allows it (usually blocked on Android 10+);
///    complete entries add MAC addresses and ARP-only hosts.
/// 3. Reverse DNS for alive hosts (router-provided names when available).
///
/// Concurrency is bounded by [socketBudget] simultaneous sockets.
class DiscoveryService {
  DiscoveryService({
    this.prober = const SocketTcpProber(),
    this.arp = const ArpTable(),
    this.reverseLookup = systemReverseLookup,
  });

  final TcpProber prober;
  final ArpTable arp;
  final ReverseLookup reverseLookup;

  /// Result also reports whether MACs could be read.
  Future<DiscoveryResult> discover({
    required List<String> targets,
    required List<int> ports,
    Duration timeout = const Duration(milliseconds: 700),
    int socketBudget = 96,
    bool resolveHostnames = true,
    String? selfIp,
    CancelFlag? cancel,
    void Function(DiscoveryProgress p)? onProgress,
  }) async {
    final found = <String, DiscoveredHost>{};
    var done = 0;
    final hostConcurrency = (socketBudget ~/ (ports.isEmpty ? 1 : ports.length)).clamp(1, 64);

    void emit(DiscoveryPhase phase) => onProgress?.call(
      DiscoveryProgress(done: done, total: targets.length, phase: phase, found: found.values.toList()),
    );

    emit(DiscoveryPhase.probing);
    await runBounded<String, DiscoveredHost?>(
      targets,
      hostConcurrency,
      (ip) => ip == selfIp ? Future.value(DiscoveredHost(ip: ip, method: 'self')) : _probeHost(ip, ports, timeout),
      isCancelled: () => cancel?.cancelled ?? false,
      onResult: (ip, h) {
        done++;
        if (h != null) found[ip] = h;
        emit(DiscoveryPhase.probing);
      },
    );

    // ARP cache: populated by the probes above; often unreadable on modern Android.
    emit(DiscoveryPhase.arp);
    final arpResult = await arp.read();
    final targetSet = targets.toSet();
    for (final e in arpResult.entries) {
      if (!targetSet.contains(e.ip)) continue;
      final existing = found[e.ip];
      found[e.ip] = existing == null
          ? DiscoveredHost(ip: e.ip, method: 'arp', mac: e.mac)
          : existing.copyWith(mac: e.mac);
    }

    if (resolveHostnames && !(cancel?.cancelled ?? false)) {
      emit(DiscoveryPhase.hostnames);
      await runBounded<String, String?>(
        found.keys.toList(),
        8,
        (ip) => reverseLookup(ip, const Duration(milliseconds: 1500)),
        isCancelled: () => cancel?.cancelled ?? false,
        onResult: (ip, name) {
          if (name != null) found[ip] = found[ip]!.copyWith(hostname: name);
        },
      );
    }

    emit(DiscoveryPhase.done);
    final list = found.values.toList()..sort((a, b) => _ipKey(a.ip).compareTo(_ipKey(b.ip)));
    return DiscoveryResult(list, macAvailable: arpResult.available, cancelled: cancel?.cancelled ?? false);
  }

  Future<DiscoveredHost?> _probeHost(String ip, List<int> ports, Duration timeout) async {
    final results = await Future.wait([for (final p in ports) prober.probe(ip, p, timeout)]);
    DiscoveredHost? best;
    final open = <int>{};
    for (var i = 0; i < ports.length; i++) {
      final r = results[i];
      if (r.state == PortState.open) open.add(ports[i]);
      if (!r.hostAlive) continue;
      final ms = r.elapsed.inMilliseconds;
      final method = '${r.state == PortState.open ? 'tcp-open' : 'tcp-refused'}:${ports[i]}';
      if (best == null || ms < (best.responseMs ?? 1 << 30)) {
        best = DiscoveredHost(ip: ip, method: method, responseMs: ms);
      }
    }
    if (best == null) return null;
    return DiscoveredHost(ip: ip, method: best.method, responseMs: best.responseMs, openPorts: open);
  }

  static int _ipKey(String ip) {
    final p = ip.split('.').map(int.parse).toList();
    return (p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3];
  }
}

class DiscoveryResult {
  const DiscoveryResult(this.hosts, {required this.macAvailable, required this.cancelled});
  final List<DiscoveredHost> hosts;
  final bool macAvailable;
  final bool cancelled;
}
