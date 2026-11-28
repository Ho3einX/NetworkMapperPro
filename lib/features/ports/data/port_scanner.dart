import '../../../core/net/port_services.dart';
import '../../../core/net/tcp_probe.dart';
import '../domain/port_models.dart';

/// Polite TCP connect checks against ONE authorized device.
/// No banners are grabbed, no payloads sent, no exploits — just connect + close.
class PortScanner {
  PortScanner({this.prober = const SocketTcpProber()});
  final TcpProber prober;

  Future<List<PortResult>> scan({
    required int deviceId,
    required String ip,
    required List<int> ports,
    Duration timeout = const Duration(milliseconds: 1200),
    int concurrency = 32,
    bool Function()? isCancelled,
    void Function(int done, int total, PortResult r)? onResult,
    DateTime? runAt,
  }) async {
    if (ports.length > PortServices.maxPortsPerRun) {
      throw ArgumentError('At most ${PortServices.maxPortsPerRun} ports per run');
    }
    final at = runAt ?? DateTime.now();
    final out = <PortResult>[];
    await runBounded<int, ProbeResult>(
      ports,
      concurrency,
      (p) => prober.probe(ip, p, timeout),
      isCancelled: isCancelled,
      onResult: (p, r) {
        final pr = PortResult(
          deviceId: deviceId,
          runAt: at,
          port: p,
          state: r.state,
          responseMs: r.state == PortState.open || r.state == PortState.closed ? r.elapsed.inMilliseconds : null,
          service: PortServices.nameFor(p),
        );
        out.add(pr);
        onResult?.call(out.length, ports.length, pr);
      },
    );
    out.sort((a, b) => a.port.compareTo(b.port));
    return out;
  }
}
