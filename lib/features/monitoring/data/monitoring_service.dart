import 'dart:async';

import '../../../core/net/port_services.dart';
import '../../../core/net/tcp_probe.dart';
import '../../../core/notifications.dart';
import '../../../core/utils/fmt.dart';
import '../../devices/data/device_repository.dart';
import '../../ports/data/port_repository.dart';
import '../domain/monitoring_models.dart';
import 'monitoring_repository.dart';

/// Conservative, foreground-only availability polling.
///
/// A single [Timer] ticks every [tick]; on each tick only sessions whose interval has
/// elapsed are checked (minimum interval 30 s). The timer is paused while the app is in
/// the background ([setForeground]) because Android may freeze or kill background Dart
/// isolates anyway (Doze, App Standby, OEM battery savers) — we would rather show a gap
/// than pretend we kept monitoring. See docs/LIMITATIONS.md.
class MonitoringService {
  MonitoringService({
    required this.repo,
    required this.devices,
    required this.ports,
    required this.notifications,
    this.prober = const SocketTcpProber(),
    this.tick = const Duration(seconds: 15),
    this.onChanged,
  });

  final MonitoringRepository repo;
  final DeviceRepository devices;
  final PortRepository ports;
  final NotificationService notifications;
  final TcpProber prober;
  final Duration tick;
  void Function()? onChanged;

  static const minIntervalSec = 30;

  Timer? _timer;
  bool _busy = false;
  bool _foreground = true;
  bool notificationsEnabled = true;

  bool get running => _timer != null;

  void start() {
    _timer ??= Timer.periodic(tick, (_) => runDueChecks());
    unawaited(runDueChecks());
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  void setForeground(bool fg) {
    _foreground = fg;
    if (fg) {
      start();
    } else {
      stop();
    }
  }

  /// Checks every active session whose interval elapsed. Returns how many were checked.
  Future<int> runDueChecks({DateTime? now, bool force = false}) async {
    if (_busy || (!_foreground && !force)) return 0;
    _busy = true;
    var checked = 0;
    try {
      final t = now ?? DateTime.now();
      final sessions = await repo.sessions(activeOnly: true);
      for (final s in sessions) {
        if (!force && !s.isDue(t)) continue;
        await checkSession(s, now: t);
        checked++;
      }
    } finally {
      _busy = false;
    }
    if (checked > 0) onChanged?.call();
    return checked;
  }

  Future<void> checkSession(MonitoringSession s, {DateTime? now}) async {
    final device = await devices.byId(s.deviceId);
    if (device == null) return;
    final t = now ?? DateTime.now();
    final (state, ms) = await checkHost(device.ip, await _portsFor(s.deviceId));
    final decision = await repo.recordCheck(s, state, ms, t);
    if (state != Availability.unknown) {
      await devices.setOnline(device.id!, state == Availability.up, responseMs: ms, seen: t);
    }
    if (decision.transition && s.lastState != Availability.unknown && s.notify && notificationsEnabled) {
      final name = device.displayName;
      if (state == Availability.down) {
        await notifications.show(device.id!, 'دستگاه از دسترس خارج شد', '$name (${device.ip}) پاسخ نمی‌دهد');
      } else {
        final o = decision.outage == null ? '' : ' — قطعی تقریبی: ${Fmt.duration(decision.outage!)}';
        await notifications.show(device.id!, 'دستگاه دوباره در دسترس است', '$name (${device.ip})$o');
      }
    }
  }

  Future<List<int>> _portsFor(int deviceId) async {
    final latest = await ports.latest(deviceId);
    final open = [
      for (final r in latest)
        if (r.state == PortState.open) r.port,
    ];
    return {...open.take(4), ...PortServices.discoveryQuick}.toList();
  }

  /// Up if any port completes a handshake or refuses; down if every probe times out or is
  /// unreachable. (A device that drops all TCP looks "down" — documented limitation.)
  Future<(Availability, int?)> checkHost(String ip, List<int> ports) async {
    final results = await Future.wait([for (final p in ports) prober.probe(ip, p, const Duration(milliseconds: 1500))]);
    int? best;
    for (final r in results) {
      if (r.hostAlive) {
        final ms = r.elapsed.inMilliseconds;
        if (best == null || ms < best) best = ms;
      }
    }
    return best != null ? (Availability.up, best) : (Availability.down, null);
  }
}
