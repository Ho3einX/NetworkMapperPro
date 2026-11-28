import 'package:material_ui/material_ui.dart';

enum Availability {
  up('در دسترس'),
  down('خارج از دسترس'),
  unknown('نامشخص');

  const Availability(this.label);
  final String label;
  static Availability parse(String? s) =>
      Availability.values.firstWhere((e) => e.name == s, orElse: () => Availability.unknown);
}

@immutable
class MonitoringSession {
  const MonitoringSession({
    required this.id,
    required this.deviceId,
    required this.intervalSec,
    required this.active,
    required this.notify,
    required this.createdAt,
    this.lastState = Availability.unknown,
    this.lastChangeAt,
    this.lastSuccessAt,
    this.lastCheckedAt,
  });

  final int id;
  final int deviceId;
  final int intervalSec;
  final bool active;
  final bool notify;
  final DateTime createdAt;
  final Availability lastState;
  final DateTime? lastChangeAt;
  final DateTime? lastSuccessAt;
  final DateTime? lastCheckedAt;

  /// Current outage length estimate: from the last successful response (or the moment the
  /// device went down) to now. It is an estimate because checks are periodic.
  Duration? currentOutage(DateTime now) {
    if (lastState != Availability.down) return null;
    final since = lastSuccessAt ?? lastChangeAt;
    return since == null ? null : now.difference(since);
  }

  bool isDue(DateTime now) => lastCheckedAt == null || now.difference(lastCheckedAt!).inSeconds >= intervalSec;

  factory MonitoringSession.fromMap(Map<String, Object?> m) {
    DateTime? t(String k) => m[k] == null ? null : DateTime.fromMillisecondsSinceEpoch(m[k] as int);
    return MonitoringSession(
      id: m['id'] as int,
      deviceId: m['device_id'] as int,
      intervalSec: m['interval_sec'] as int,
      active: (m['active'] as int) == 1,
      notify: (m['notify'] as int? ?? 1) == 1,
      createdAt: t('created_at')!,
      lastState: Availability.parse(m['last_state'] as String?),
      lastChangeAt: t('last_change_at'),
      lastSuccessAt: t('last_success_at'),
      lastCheckedAt: t('last_checked_at'),
    );
  }
}

@immutable
class MonitoringEvent {
  const MonitoringEvent({
    required this.id,
    required this.sessionId,
    required this.deviceId,
    required this.ts,
    required this.kind,
    required this.state,
    this.responseMs,
    this.outageMs,
  });

  final int id;
  final int sessionId;
  final int deviceId;
  final DateTime ts;

  /// `sample` (periodic check) or `transition` (state change).
  final String kind;
  final Availability state;
  final int? responseMs;

  /// For an up-transition: how long the device was unreachable (estimated).
  final int? outageMs;

  factory MonitoringEvent.fromMap(Map<String, Object?> m) => MonitoringEvent(
    id: m['id'] as int,
    sessionId: m['session_id'] as int,
    deviceId: m['device_id'] as int,
    ts: DateTime.fromMillisecondsSinceEpoch(m['ts'] as int),
    kind: m['kind'] as String,
    state: Availability.parse(m['state'] as String?),
    responseMs: m['response_ms'] as int?,
    outageMs: m['outage_ms'] as int?,
  );
}

/// Pure state-machine step, unit-tested: given the previous session and a check result,
/// decide whether a transition happened and what the outage length was.
class TransitionDecision {
  const TransitionDecision({required this.transition, this.outage});
  final bool transition;
  final Duration? outage;

  static TransitionDecision evaluate(MonitoringSession s, Availability result, DateTime now) {
    if (result == Availability.unknown || result == s.lastState) return const TransitionDecision(transition: false);
    if (s.lastState == Availability.unknown) {
      // First observation: record it, but it is not a "change" worth an alert.
      return const TransitionDecision(transition: true);
    }
    Duration? outage;
    if (result == Availability.up && s.lastState == Availability.down) {
      final since = s.lastSuccessAt ?? s.lastChangeAt;
      if (since != null) outage = now.difference(since);
    }
    return TransitionDecision(transition: true, outage: outage);
  }
}
