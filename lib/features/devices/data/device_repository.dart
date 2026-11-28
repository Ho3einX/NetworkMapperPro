import 'package:sqflite/sqflite.dart';

import '../../../core/net/oui.dart';
import '../../scan/domain/scan_models.dart';
import '../domain/device.dart';

/// Result of merging one discovered host into the device table.
class UpsertResult {
  const UpsertResult(this.device, {required this.isNew});
  final Device device;
  final bool isNew;
}

/// Devices are identified by (network, IPv4). A MAC, when the OS lets us read it,
/// refines identity: if a different MAC shows up at a known IP the record is treated
/// as a new device (DHCP reassignment) instead of silently merging two devices.
class DeviceRepository {
  DeviceRepository(this.db);
  final Database db;

  Future<UpsertResult> upsertDiscovered(
    DatabaseExecutor ex,
    String networkKey,
    DiscoveredHost h, {
    required DateTime now,
    String? gatewayIp,
    String? selfIp,
  }) async {
    final rows = await ex.query(
      'devices',
      where: 'network_key = ? AND ip = ?',
      whereArgs: [networkKey, h.ip],
      limit: 1,
    );
    final vendor = OuiVendors.lookup(h.mac);
    final isGateway = h.ip == gatewayIp;
    final isSelf = h.ip == selfIp;

    if (rows.isEmpty) {
      final d = Device(
        networkKey: networkKey,
        ip: h.ip,
        mac: h.mac,
        hostname: h.hostname,
        vendor: vendor,
        category: inferCategory(isGateway: isGateway, openPorts: h.openPorts, vendor: vendor, hostname: h.hostname),
        isGateway: isGateway,
        isSelf: isSelf,
        firstSeen: now,
        lastSeen: now,
        lastResponseMs: h.responseMs,
        detectionMethod: h.method,
      );
      final id = await ex.insert('devices', d.toMap());
      return UpsertResult(Device.fromMap({...d.toMap(), 'id': id}), isNew: true);
    }

    final old = Device.fromMap(rows.first);
    final macChanged = h.mac != null && old.mac != null && h.mac != old.mac;
    final mac = h.mac ?? old.mac;
    final v = vendor ?? (macChanged ? null : old.vendor);
    final hostname = h.hostname ?? (macChanged ? null : old.hostname);
    final category = old.categoryManual && !macChanged
        ? old.category
        : inferCategory(isGateway: isGateway, openPorts: h.openPorts, vendor: v, hostname: hostname);
    final keepCategory = !old.categoryManual && category == DeviceCategory.unknown && !macChanged;
    final values = <String, Object?>{
      'mac': mac,
      'vendor': v,
      'hostname': hostname,
      'category': keepCategory ? old.category.name : category.name,
      'is_gateway': isGateway ? 1 : 0,
      'is_self': isSelf ? 1 : 0,
      'last_seen': now.millisecondsSinceEpoch,
      'is_online': 1,
      'last_response_ms': h.responseMs,
      'detection_method': h.method,
      if (macChanged) 'first_seen': now.millisecondsSinceEpoch,
      if (macChanged) 'category_manual': 0,
    };
    await ex.update('devices', values, where: 'id = ?', whereArgs: [old.id]);
    final updated = await ex.query('devices', where: 'id = ?', whereArgs: [old.id]);
    return UpsertResult(Device.fromMap(updated.first), isNew: macChanged);
  }

  /// Marks devices of [networkKey] that were not seen in this scan as offline.
  Future<void> markOthersOffline(DatabaseExecutor ex, String networkKey, Set<int> seenIds) async {
    if (seenIds.isEmpty) {
      await ex.update('devices', {'is_online': 0}, where: 'network_key = ?', whereArgs: [networkKey]);
      return;
    }
    final placeholders = List.filled(seenIds.length, '?').join(',');
    await ex.rawUpdate('UPDATE devices SET is_online = 0 WHERE network_key = ? AND id NOT IN ($placeholders)', [
      networkKey,
      ...seenIds,
    ]);
  }

  Future<List<Device>> all({String? networkKey}) async {
    final rows = await db.query(
      'devices',
      where: networkKey == null ? null : 'network_key = ?',
      whereArgs: networkKey == null ? null : [networkKey],
      orderBy: 'is_gateway DESC, is_self DESC, favorite DESC, last_seen DESC',
    );
    return rows.map(Device.fromMap).toList();
  }

  Future<Device?> byId(int id) async {
    final r = await db.query('devices', where: 'id = ?', whereArgs: [id], limit: 1);
    return r.isEmpty ? null : Device.fromMap(r.first);
  }

  Future<void> update(int id, {String? notes, bool? favorite, DeviceCategory? category, String? customName}) async {
    await db.update(
      'devices',
      {
        'notes': ?notes,
        if (favorite != null) 'favorite': favorite ? 1 : 0,
        if (category != null) 'category': category.name,
        if (category != null) 'category_manual': 1,
        'custom_name': ?customName,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> setOnline(int id, bool online, {int? responseMs, DateTime? seen}) async {
    await db.update(
      'devices',
      {
        'is_online': online ? 1 : 0,
        if (online) 'last_response_ms': responseMs,
        if (online && seen != null) 'last_seen': seen.millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> delete(int id) => db.delete('devices', where: 'id = ?', whereArgs: [id]);
}
