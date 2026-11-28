import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/net/ipv4.dart';
import '../../../core/net/port_services.dart';
import '../../../core/providers.dart';
import '../../devices/domain/device.dart';
import '../../network/domain/network_snapshot.dart';
import '../data/discovery_service.dart';
import '../domain/scan_models.dart';

class ScanState {
  const ScanState({
    this.running = false,
    this.progress,
    this.scanId,
    this.alive,
    this.newDevices,
    this.macAvailable,
    this.error,
    this.cancelled = false,
    this.subnet,
    this.unresponsive = const [],
  });
  final bool running;
  final DiscoveryProgress? progress;
  final int? scanId;
  final int? alive;
  final int? newDevices;
  final bool? macAvailable;
  final String? error;
  final bool cancelled;
  final String? subnet;

  /// Addresses that gave no answer. Possibly free — or a device that ignores probes.
  final List<String> unresponsive;
}

/// Runs discovery scans and persists results.
class ScanController extends Notifier<ScanState> {
  CancelFlag? _cancel;

  @override
  ScanState build() => const ScanState();

  void cancel() => _cancel?.cancel();

  /// [customTargets] is used for [ScanType.custom]: only private/local IPv4 addresses
  /// are accepted (the UI also requires an explicit authorization confirmation).
  Future<void> start(ScanType type, {List<String>? customTargets, List<int>? customPorts}) async {
    if (state.running) return;
    final settings = ref.read(effectiveSettingsProvider);
    NetworkSnapshot net;
    try {
      net = await ref.read(networkInfoServiceProvider).read();
    } catch (e) {
      state = ScanState(error: 'خواندن اطلاعات شبکه ممکن نشد: $e');
      return;
    }
    if (!net.scannable || net.networkKey == null) {
      state = const ScanState(error: 'به یک شبکه محلی خصوصی (وای‌فای/اترنت) متصل نیستید یا زیرشبکه قابل تشخیص نیست.');
      return;
    }

    final subnet = net.subnet!;
    List<String> targets;
    String subnetLabel;
    if (type == ScanType.custom) {
      targets = customTargets ?? const [];
      final bad = targets.where((t) => !Ipv4.isPrivate(t) || Ipv4.isLoopback(t)).toList();
      if (targets.isEmpty || bad.isNotEmpty) {
        state = ScanState(
          error: bad.isEmpty ? 'هدفی مشخص نشده است' : 'فقط آدرس‌های شبکه خصوصی مجاز است: ${bad.take(3).join(', ')}',
        );
        return;
      }
      subnetLabel = 'custom (${targets.length})';
    } else {
      final effective = subnet.clampAround(net.ip!);
      targets = effective.hosts().toList();
      subnetLabel = effective.cidr;
    }
    final ports =
        customPorts ?? (type == ScanType.standard ? PortServices.discoveryStandard : PortServices.discoveryQuick);
    final timeout = Duration(
      milliseconds: type == ScanType.quick ? (settings.scanTimeoutMs * 0.7).round() : settings.scanTimeoutMs,
    );

    final scans = ref.read(scanRepositoryProvider);
    final scanId = await scans.start(
      type: type,
      subnet: subnetLabel,
      localIp: net.ip,
      gateway: net.gateway,
      ssid: net.ssid,
      ports: ports,
      hostsProbed: targets.length,
    );
    _cancel = CancelFlag();
    state = ScanState(running: true, scanId: scanId, subnet: subnetLabel);

    try {
      final result = await ref
          .read(discoveryServiceProvider)
          .discover(
            targets: targets,
            ports: ports,
            timeout: timeout,
            socketBudget: settings.scanSocketBudget,
            resolveHostnames: settings.resolveHostnames,
            selfIp: net.ip,
            cancel: _cancel,
            onProgress: (p) => state = ScanState(running: true, progress: p, scanId: scanId, subnet: subnetLabel),
          );
      // Make sure the gateway (router) is represented when it answered.
      final newCount = await scans.complete(
        scanId,
        net.networkKey!,
        result.hosts,
        macAvailable: result.macAvailable,
        cancelled: result.cancelled,
        gatewayIp: net.gateway,
        selfIp: net.ip,
      );
      state = ScanState(
        scanId: scanId,
        alive: result.hosts.length,
        newDevices: newCount,
        macAvailable: result.macAvailable,
        cancelled: result.cancelled,
        subnet: subnetLabel,
        unresponsive: result.cancelled
            ? const []
            : [
                for (final t in targets)
                  if (!result.hosts.any((h) => h.ip == t)) t,
              ],
      );
    } catch (e) {
      await scans.fail(scanId, '$e');
      state = ScanState(error: 'اسکن با خطا متوقف شد: $e', scanId: scanId);
    } finally {
      _cancel = null;
      ref.read(networkDataVersionProvider.notifier).bump();
    }
  }
}

final scanControllerProvider = NotifierProvider<ScanController, ScanState>(ScanController.new);

// ---- read models -----------------------------------------------------------------

final devicesProvider = FutureProvider<List<Device>>((ref) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(deviceRepositoryProvider).all();
});

final scansProvider = FutureProvider<List<ScanRecord>>((ref) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(scanRepositoryProvider).list();
});

final scanEntriesProvider = FutureProvider.family<List<ScanDeviceEntry>, int>((ref, scanId) {
  ref.watch(networkDataVersionProvider);
  return ref.watch(scanRepositoryProvider).entries(scanId);
});
