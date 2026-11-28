import 'package:sqflite/sqflite.dart';

import '../domain/port_models.dart';

class PortRepository {
  PortRepository(this.db);
  final Database db;

  Future<void> saveRun(List<PortResult> results) async {
    final batch = db.batch();
    for (final r in results) {
      batch.insert('port_results', r.toMap());
    }
    await batch.commit(noResult: true);
  }

  /// Distinct run timestamps for a device, newest first.
  Future<List<DateTime>> runs(int deviceId) async {
    final rows = await db.rawQuery(
      'SELECT DISTINCT run_at FROM port_results WHERE device_id = ? ORDER BY run_at DESC',
      [deviceId],
    );
    return rows.map((r) => DateTime.fromMillisecondsSinceEpoch(r['run_at'] as int)).toList();
  }

  Future<List<PortResult>> resultsForRun(int deviceId, DateTime runAt) async {
    final rows = await db.query(
      'port_results',
      where: 'device_id = ? AND run_at = ?',
      whereArgs: [deviceId, runAt.millisecondsSinceEpoch],
      orderBy: 'port',
    );
    return rows.map(PortResult.fromMap).toList();
  }

  Future<List<PortResult>> latest(int deviceId) async {
    final r = await runs(deviceId);
    return r.isEmpty ? const [] : resultsForRun(deviceId, r.first);
  }

  /// Open ports from each device's latest run (used by topology/monitoring/export).
  Future<Map<int, List<int>>> latestOpenPortsByDevice() async {
    final rows = await db.rawQuery('''
      SELECT p.device_id, p.port FROM port_results p
      JOIN (SELECT device_id, MAX(run_at) AS m FROM port_results GROUP BY device_id) l
        ON l.device_id = p.device_id AND l.m = p.run_at
      WHERE p.state = 'open' ORDER BY p.port''');
    final out = <int, List<int>>{};
    for (final r in rows) {
      out.putIfAbsent(r['device_id'] as int, () => []).add(r['port'] as int);
    }
    return out;
  }
}
