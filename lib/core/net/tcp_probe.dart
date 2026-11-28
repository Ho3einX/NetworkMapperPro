import 'dart:async';
import 'dart:io';

/// Outcome of a single TCP connect attempt.
enum PortState {
  /// The three-way handshake completed: something is listening.
  open,

  /// The host answered with a reset (connection refused): host is up, port closed.
  closed,

  /// No answer before the timeout: filtered, dropped, or host down. NOT the same as closed.
  timeout,

  /// Any other error (unreachable, permission, …) — we cannot say.
  unknown;

  static PortState parse(String s) => PortState.values.firstWhere((e) => e.name == s, orElse: () => PortState.unknown);
}

class ProbeResult {
  const ProbeResult(this.state, this.elapsed, {this.error});
  final PortState state;
  final Duration elapsed;
  final String? error;

  /// A completed handshake or an explicit refusal both prove the host is alive.
  bool get hostAlive => state == PortState.open || state == PortState.closed;
}

/// POSIX errno values for "connection refused" (Linux/Android 111, macOS/BSD 61, Windows 10061).
const _refusedCodes = {111, 61, 10061};

/// Classifies a connect failure without depending on the error message language.
PortState classifySocketError(Object error) {
  if (error is TimeoutException) return PortState.timeout;
  if (error is SocketException) {
    final code = error.osError?.errorCode;
    if (code != null && _refusedCodes.contains(code)) return PortState.closed;
    final msg = '${error.message} ${error.osError?.message}'.toLowerCase();
    if (msg.contains('refused')) return PortState.closed;
    if (msg.contains('timed out')) return PortState.timeout;
    return PortState.unknown;
  }
  return PortState.unknown;
}

/// Interface so discovery/port logic can be unit-tested with a fake network.
abstract class TcpProber {
  Future<ProbeResult> probe(String host, int port, Duration timeout);
}

/// Real implementation: a plain TCP connect (SYN → SYN/ACK or RST), immediately closed.
/// No payload is ever sent.
class SocketTcpProber implements TcpProber {
  const SocketTcpProber();

  @override
  Future<ProbeResult> probe(String host, int port, Duration timeout) async {
    final sw = Stopwatch()..start();
    ConnectionTask<Socket>? task;
    try {
      task = await Socket.startConnect(host, port);
      final socket = await task.socket.timeout(timeout);
      sw.stop();
      socket.destroy();
      return ProbeResult(PortState.open, sw.elapsed);
    } catch (e) {
      sw.stop();
      task?.cancel();
      return ProbeResult(classifySocketError(e), sw.elapsed, error: '$e');
    }
  }
}

/// Runs [tasks] with at most [concurrency] in flight. Stops scheduling new work when
/// [isCancelled] returns true. Results are delivered through [onResult] as they finish.
Future<void> runBounded<T, R>(
  List<T> items,
  int concurrency,
  Future<R> Function(T item) task, {
  void Function(T item, R result)? onResult,
  bool Function()? isCancelled,
}) async {
  var next = 0;
  Future<void> worker() async {
    while (true) {
      if (isCancelled?.call() ?? false) return;
      if (next >= items.length) return;
      final item = items[next++];
      final r = await task(item);
      onResult?.call(item, r);
    }
  }

  final n = concurrency.clamp(1, items.isEmpty ? 1 : items.length);
  await Future.wait([for (var i = 0; i < n; i++) worker()]);
}
