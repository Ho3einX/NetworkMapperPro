import 'package:sqflite/sqflite.dart';

import '../domain/monitoring_models.dart';

class MonitoringRepository {
  MonitoringRepository(this.db);
  final Database db;

  /// Samples kept per session; older samples are pruned (transitions are kept).
  static const maxSamplesPerSession = 2000;

  Future<int> add(int deviceId, {int intervalSec = 60, DateTime? now}) async {
    final existing = await db.query('monitoring_sessions', where: 'device_id = ?', whereArgs: [deviceId]);
    if (existing.isNotEmpty) {
      await db.update(
        'monitoring_sessions',
        {'active': 1, 'interval_sec': intervalSec},
        where: 'device_id = ?',
        whereArgs: [deviceId],
      );
      return existing.first['id'] as int;
    }
    return db.insert('monitoring_sessions', {
      'device_id': deviceId,
      'interval_sec': intervalSec,
      'active': 1,
      'notify': 1,
      'created_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
      'last_state': Availability.unknown.name,
    });
  }

  Future<void> remove(int sessionId) => db.delete('monitoring_sessions', where: 'id = ?', whereArgs: [sessionId]);

  Future<void> update(int sessionId, {bool? active, int? intervalSec, bool? notify}) => db.update(
    'monitoring_sessions',
    {
      if (active != null) 'active': active ? 1 : 0,
      'interval_sec': ?intervalSec,
      if (notify != null) 'notify': notify ? 1 : 0,
    },
    where: 'id = ?',
    whereArgs: [sessionId],
  );

  Future<List<MonitoringSession>> sessions({bool activeOnly = false}) async {
    final rows = await db.query('monitoring_sessions', where: activeOnly ? 'active = 1' : null, orderBy: 'created_at');
    return rows.map(MonitoringSession.fromMap).toList();
  }

  Future<MonitoringSession?> forDevice(int deviceId) async {
    final r = await db.query('monitoring_sessions', where: 'device_id = ?', whereArgs: [deviceId]);
    return r.isEmpty ? null : MonitoringSession.fromMap(r.first);
  }

  /// Records one check; returns the decision so the caller can notify.
  Future<TransitionDecision> recordCheck(
    MonitoringSession s,
    Availability result,
    int? responseMs,
    DateTime now,
  ) async {
    final d = TransitionDecision.evaluate(s, result, now);
    await db.transaction((txn) async {
      await txn.insert('monitoring_events', {
        'session_id': s.id,
        'device_id': s.deviceId,
        'ts': now.millisecondsSinceEpoch,
        'kind': 'sample',
        'state': result.name,
        'response_ms': responseMs,
      });
      if (d.transition) {
        await txn.insert('monitoring_events', {
          'session_id': s.id,
          'device_id': s.deviceId,
          'ts': now.millisecondsSinceEpoch,
          'kind': 'transition',
          'state': result.name,
          'outage_ms': d.outage?.inMilliseconds,
        });
      }
      await txn.update(
        'monitoring_sessions',
        {
          'last_checked_at': now.millisecondsSinceEpoch,
          if (result != Availability.unknown) 'last_state': result.name,
          if (d.transition) 'last_change_at': now.millisecondsSinceEpoch,
          if (result == Availability.up) 'last_success_at': now.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [s.id],
      );
      // Prune old samples.
      await txn.rawDelete(
        '''DELETE FROM monitoring_events WHERE session_id = ? AND kind = 'sample' AND id NOT IN (
             SELECT id FROM monitoring_events WHERE session_id = ? AND kind = 'sample' ORDER BY ts DESC LIMIT ?)''',
        [s.id, s.id, maxSamplesPerSession],
      );
    });
    return d;
  }

  Future<List<MonitoringEvent>> samples(int sessionId, {int limit = 120}) async {
    final rows = await db.query(
      'monitoring_events',
      where: "session_id = ? AND kind = 'sample'",
      whereArgs: [sessionId],
      orderBy: 'ts DESC',
      limit: limit,
    );
    return rows.map(MonitoringEvent.fromMap).toList().reversed.toList();
  }

  Future<List<MonitoringEvent>> transitions({int? sessionId, int limit = 100}) async {
    final rows = await db.query(
      'monitoring_events',
      where: sessionId == null ? "kind = 'transition'" : "kind = 'transition' AND session_id = ?",
      whereArgs: sessionId == null ? null : [sessionId],
      orderBy: 'ts DESC',
      limit: limit,
    );
    return rows.map(MonitoringEvent.fromMap).toList();
  }
}
