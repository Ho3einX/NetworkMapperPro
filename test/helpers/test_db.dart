import 'package:network_mapper_pro/core/db/app_database.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Fresh in-memory SQLite database (host-side via sqflite_common_ffi). Close it in tearDown.
Future<AppDatabase> openTestDb({int? version}) {
  sqfliteFfiInit();
  return version == null
      ? AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath)
      : AppDatabase.open(factory: databaseFactoryFfiNoIsolate, path: inMemoryDatabasePath, version: version);
}
