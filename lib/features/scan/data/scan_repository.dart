import 'package:sqflite/sqflite.dart';

import '../../devices/data/device_repository.dart';
import '../domain/scan_models.dart';

/// Persists scans and their device lists; computes scan comparisons.
class ScanRepository {
  ScanRepository(this.db, this.devices);
  final Database db;
  final DeviceRepository devices;

  Future<int> start({
    required ScanType type,
    required String subnet,
    String? localIp,
    String? gateway,
    String? ssid,
    required List<int> ports,
    required int hostsProbed,
    DateTime? now,
  }) => db.insert('scans', {
    'started_at': (now ?? DateTime.now()).millisecondsSinceEpoch,
    'scan_type': type.name,
    'subnet': subnet,
    'local_ip': localIp,
    'gateway': gateway,
    'ssid': ssid,
    'ports_probed': ports.join(','),
    'hosts_probed': hostsProbed,
    'status': 'running',
  });

  /// Stores the discovered hosts, merging them into devices (no duplicates).
  /// Returns the number of new devices.
  Future<int> complete(
    int scanId,
    String networkKey,
    List<DiscoveredHost> hosts, {
    required bool macAvailable,
    required bool cancelled,
    String? gatewayIp,
    String? selfIp,
    DateTime? now,
  }) async {
    final ts = now ?? DateTime.now();
    var newCount = 0;
    await db.transaction((txn) async {
      final seen = <int>{};
      for (final h in hosts) {
        final r = await devices.upsertDiscovered(txn, networkKey, h, now: ts, gatewayIp: gatewayIp, selfIp: selfIp);
        if (!seen.add(r.device.id!)) continue;
        if (r.isNew) newCount++;
        await txn.insert('scan_devices', {
          'scan_id': scanId,
          'device_id': r.device.id,
          'ip': h.ip,
          'hostname': h.hostname,
          'response_ms': h.responseMs,
          'detection_method': h.method,
          'is_new': r.isNew ? 1 : 0,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      // A cancelled scan didn't check every host, so don't mark the rest offline.
      if (!cancelled) await devices.markOthersOffline(txn, networkKey, seen);
      await txn.update(
        'scans',
        {
          'finished_at': ts.millisecondsSinceEpoch,
          'hosts_alive': seen.length,
          'new_devices': newCount,
          'status': cancelled ? 'cancelled' : 'completed',
          'mac_source': macAvailable ? 'arp' : 'unavailable',
        },
        where: 'id = ?',
        whereArgs: [scanId],
      );
    });
    return newCount;
  }

  Future<void> fail(int scanId, String reason) => db.update(
    'scans',
    {'status': 'failed', 'finished_at': DateTime.now().millisecondsSinceEpoch},
    where: 'id = ?',
    whereArgs: [scanId],
  );

  Future<List<ScanRecord>> list({int limit = 100}) async {
    final rows = await db.query('scans', orderBy: 'started_at DESC', limit: limit);
    return rows.map(ScanRecord.fromMap).toList();
  }

  Future<ScanRecord?> byId(int id) async {
    final r = await db.query('scans', where: 'id = ?', whereArgs: [id]);
    return r.isEmpty ? null : ScanRecord.fromMap(r.first);
  }

  Future<List<ScanDeviceEntry>> entries(int scanId) async {
    final rows = await db.query('scan_devices', where: 'scan_id = ?', whereArgs: [scanId], orderBy: 'ip');
    return rows.map(ScanDeviceEntry.fromMap).toList();
  }

  Future<ScanComparison> compare(int olderScanId, int newerScanId) async =>
      ScanComparison.compare(await entries(olderScanId), await entries(newerScanId));

  /// Scans a device appeared in (newest first).
  Future<List<ScanRecord>> scansForDevice(int deviceId, {int limit = 20}) async {
    final rows = await db.rawQuery(
      'SELECT s.* FROM scans s JOIN scan_devices sd ON sd.scan_id = s.id WHERE sd.device_id = ? ORDER BY s.started_at DESC LIMIT ?',
      [deviceId, limit],
    );
    return rows.map(ScanRecord.fromMap).toList();
  }

  Future<void> delete(int id) => db.delete('scans', where: 'id = ?', whereArgs: [id]);

  /// Deletes all network data (scans, devices, ports, monitoring) — cascades via FKs.
  Future<void> deleteAllNetworkData() async {
    await db.transaction((txn) async {
      await txn.delete('monitoring_events');
      await txn.delete('monitoring_sessions');
      await txn.delete('port_results');
      await txn.delete('scan_devices');
      await txn.delete('scans');
      await txn.delete('devices');
    });
  }
}
