import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'migrations.dart';

/// Owns the single SQLite connection. Repositories receive it via Riverpod.
class AppDatabase {
  AppDatabase._(this.db);
  final Database db;

  static const fileName = 'network_mapper_pro.db';

  /// Opens (and migrates) the database. [factory] and [path] are injectable for tests
  /// (sqflite_common_ffi + inMemoryDatabasePath).
  static Future<AppDatabase> open({DatabaseFactory? factory, String? path, int version = schemaVersion}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join((await getApplicationSupportDirectory()).path, fileName);
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: version,
        onConfigure: (db) async => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, v) => db.transaction((txn) => migrate(txn, 0, v)),
        onUpgrade: (db, from, to) => db.transaction((txn) => migrate(txn, from, to)),
      ),
    );
    return AppDatabase._(db);
  }

  Future<void> close() => db.close();
}
