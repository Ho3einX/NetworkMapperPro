import 'package:flutter_test/flutter_test.dart';
import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:network_mapper_pro/core/db/migrations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'helpers/test_db.dart';

Future<Set<String>> tables(Database db) async => (await db.rawQuery(
  "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%' AND name != 'android_metadata'",
)).map((r) => r['name'] as String).toSet();

void main() {
  const all = {
    'scans',
    'devices',
    'scan_devices',
    'port_results',
    'monitoring_sessions',
    'monitoring_events',
    'web_testing_sessions',
    'web_requests',
    'web_responses',
    'request_collections',
    'saved_requests',
    'security_findings',
  };

  test('fresh install creates every table of the schema', () async {
    final db = await openTestDb();
    expect(await tables(db.db), containsAll(all));
    expect(await db.db.getVersion(), schemaVersion);
    final fk = await db.db.rawQuery('PRAGMA foreign_keys');
    expect(fk.first.values.first, 1);
    await db.close();
  });

  test('upgrading v1 -> latest keeps existing data', () async {
    sqfliteFfiInit();
    final dir = await databaseFactoryFfiNoIsolate.getDatabasesPath();
    final path = '$dir/nmp_migration_test_${DateTime.now().microsecondsSinceEpoch}.db';
    final v1 = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path, version: 1);
    expect(await tables(v1.db), {
      'scans',
      'devices',
      'scan_devices',
      'port_results',
      'monitoring_sessions',
      'monitoring_events',
    });
    await v1.db.insert('devices', {
      'network_key': 'n',
      'ip': '192.168.1.2',
      'first_seen': 1,
      'last_seen': 2,
      'notes': 'keep me',
    });
    await v1.db.insert('scans', {'started_at': 1, 'scan_type': 'quick', 'subnet': '192.168.1.0/24'});
    await v1.close();

    final v3 = await AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: path);
    expect(await v3.db.getVersion(), schemaVersion);
    expect(await tables(v3.db), containsAll(all));
    final d = await v3.db.query('devices');
    expect(d.single['notes'], 'keep me');
    expect((await v3.db.query('scans')).length, 1);
    await v3.close();
    await databaseFactoryFfiNoIsolate.deleteDatabase(path);
  });

  test('migration steps are contiguous', () {
    for (var v = 1; v <= schemaVersion; v++) {
      expect(migrations.containsKey(v), isTrue, reason: 'step $v');
    }
  });
}
