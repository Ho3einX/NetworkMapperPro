import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sqflite/sqflite.dart';

import '../features/devices/data/device_repository.dart';
import '../features/monitoring/data/monitoring_repository.dart';
import '../features/monitoring/data/monitoring_service.dart';
import '../features/network/data/network_info_service.dart';
import '../features/network/domain/network_snapshot.dart';
import '../features/ports/data/port_repository.dart';
import '../features/scan/data/discovery_service.dart';
import '../features/scan/data/scan_repository.dart';
import '../features/web_tester/data/web_repository.dart';
import 'db/app_database.dart';
import 'notifications.dart';
import 'settings/app_settings.dart';

/// Opened in main() and injected with overrideWithValue (tests inject an FFI database).
final appDatabaseProvider = Provider<AppDatabase>((ref) => throw UnimplementedError('AppDatabase not opened'));
final dbProvider = Provider<Database>((ref) => ref.watch(appDatabaseProvider).db);

final deviceRepositoryProvider = Provider((ref) => DeviceRepository(ref.watch(dbProvider)));
final scanRepositoryProvider = Provider(
  (ref) => ScanRepository(ref.watch(dbProvider), ref.watch(deviceRepositoryProvider)),
);
final portRepositoryProvider = Provider((ref) => PortRepository(ref.watch(dbProvider)));
final monitoringRepositoryProvider = Provider((ref) => MonitoringRepository(ref.watch(dbProvider)));
final webRepositoryProvider = Provider((ref) => WebRepository(ref.watch(dbProvider)));

final discoveryServiceProvider = Provider((ref) => DiscoveryService());
final networkInfoServiceProvider = Provider((ref) => NetworkInfoService());
final notificationServiceProvider = Provider((ref) => NotificationService());
final settingsServiceProvider = Provider((ref) => SettingsService());

// ---- Settings ----------------------------------------------------------------

class SettingsController extends AsyncNotifier<AppSettings> {
  @override
  Future<AppSettings> build() => ref.read(settingsServiceProvider).load();

  Future<void> save(AppSettings s) async {
    state = AsyncData(s);
    await ref.read(settingsServiceProvider).save(s);
  }
}

final settingsProvider = AsyncNotifierProvider<SettingsController, AppSettings>(SettingsController.new);
final effectiveSettingsProvider = Provider<AppSettings>(
  (ref) => ref.watch(settingsProvider).value ?? const AppSettings(),
);

// ---- Network -----------------------------------------------------------------

final networkSnapshotProvider = FutureProvider<NetworkSnapshot>((ref) async {
  final svc = ref.watch(networkInfoServiceProvider);
  final sub = svc.changes.listen((_) => ref.invalidateSelf());
  ref.onDispose(sub.cancel);
  return svc.read();
});

/// Bumped whenever stored network data changes, so list providers re-query.
class DataVersion extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

final networkDataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);
final webDataVersionProvider = NotifierProvider<DataVersion, int>(DataVersion.new);

// ---- Monitoring --------------------------------------------------------------

final monitoringServiceProvider = Provider<MonitoringService>((ref) {
  final svc = MonitoringService(
    repo: ref.watch(monitoringRepositoryProvider),
    devices: ref.watch(deviceRepositoryProvider),
    ports: ref.watch(portRepositoryProvider),
    notifications: ref.watch(notificationServiceProvider),
  );
  svc.onChanged = () => ref.read(networkDataVersionProvider.notifier).bump();
  ref.listen(effectiveSettingsProvider, (_, s) => svc.notificationsEnabled = s.notifications, fireImmediately: true);
  ref.onDispose(svc.stop);
  return svc;
});

// ---- Navigation --------------------------------------------------------------

class TabController2 extends Notifier<int> {
  @override
  int build() => 0;
  void go(int i) => state = i;
}

final tabProvider = NotifierProvider<TabController2, int>(TabController2.new);

/// Theme mode from settings.
final themeModeProvider = Provider<ThemeMode>((ref) => ref.watch(effectiveSettingsProvider).themeMode);
