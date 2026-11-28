import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// User preferences. Defaults are privacy-preserving (redaction on, cookies not stored).
@immutable
class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.dark,
    this.scanSocketBudget = 96,
    this.scanTimeoutMs = 700,
    this.resolveHostnames = true,
    this.monitoringIntervalSec = 60,
    this.notifications = true,
    this.saveRequestBodies = true,
    this.saveResponseBodies = true,
    this.storeCookies = false,
    this.redactSensitive = true,
    this.maxBodyKb = 256,
    this.interceptTimeoutSec = 30,
    this.repeaterTimeoutSec = 20,
    this.homeUrl = '',
  });

  final ThemeMode themeMode;

  /// Maximum simultaneous TCP connect attempts during discovery.
  final int scanSocketBudget;
  final int scanTimeoutMs;
  final bool resolveHostnames;
  final int monitoringIntervalSec;
  final bool notifications;

  // Web Tester storage policy.
  final bool saveRequestBodies;
  final bool saveResponseBodies;
  final bool storeCookies;
  final bool redactSensitive;
  final int maxBodyKb;
  final int interceptTimeoutSec;
  final int repeaterTimeoutSec;
  final String homeUrl;

  int get maxBodyBytes => maxBodyKb * 1024;

  AppSettings copyWith({
    ThemeMode? themeMode,
    int? scanSocketBudget,
    int? scanTimeoutMs,
    bool? resolveHostnames,
    int? monitoringIntervalSec,
    bool? notifications,
    bool? saveRequestBodies,
    bool? saveResponseBodies,
    bool? storeCookies,
    bool? redactSensitive,
    int? maxBodyKb,
    int? interceptTimeoutSec,
    int? repeaterTimeoutSec,
    String? homeUrl,
  }) => AppSettings(
    themeMode: themeMode ?? this.themeMode,
    scanSocketBudget: scanSocketBudget ?? this.scanSocketBudget,
    scanTimeoutMs: scanTimeoutMs ?? this.scanTimeoutMs,
    resolveHostnames: resolveHostnames ?? this.resolveHostnames,
    monitoringIntervalSec: monitoringIntervalSec ?? this.monitoringIntervalSec,
    notifications: notifications ?? this.notifications,
    saveRequestBodies: saveRequestBodies ?? this.saveRequestBodies,
    saveResponseBodies: saveResponseBodies ?? this.saveResponseBodies,
    storeCookies: storeCookies ?? this.storeCookies,
    redactSensitive: redactSensitive ?? this.redactSensitive,
    maxBodyKb: maxBodyKb ?? this.maxBodyKb,
    interceptTimeoutSec: interceptTimeoutSec ?? this.interceptTimeoutSec,
    repeaterTimeoutSec: repeaterTimeoutSec ?? this.repeaterTimeoutSec,
    homeUrl: homeUrl ?? this.homeUrl,
  );
}

class SettingsService {
  static const _p = 'nmp.';

  Future<AppSettings> load() async {
    final sp = await SharedPreferences.getInstance();
    const d = AppSettings();
    return AppSettings(
      themeMode: ThemeMode.values.firstWhere(
        (m) => m.name == sp.getString('${_p}themeMode'),
        orElse: () => d.themeMode,
      ),
      scanSocketBudget: sp.getInt('${_p}scanSocketBudget') ?? d.scanSocketBudget,
      scanTimeoutMs: sp.getInt('${_p}scanTimeoutMs') ?? d.scanTimeoutMs,
      resolveHostnames: sp.getBool('${_p}resolveHostnames') ?? d.resolveHostnames,
      monitoringIntervalSec: sp.getInt('${_p}monitoringIntervalSec') ?? d.monitoringIntervalSec,
      notifications: sp.getBool('${_p}notifications') ?? d.notifications,
      saveRequestBodies: sp.getBool('${_p}saveRequestBodies') ?? d.saveRequestBodies,
      saveResponseBodies: sp.getBool('${_p}saveResponseBodies') ?? d.saveResponseBodies,
      storeCookies: sp.getBool('${_p}storeCookies') ?? d.storeCookies,
      redactSensitive: sp.getBool('${_p}redactSensitive') ?? d.redactSensitive,
      maxBodyKb: sp.getInt('${_p}maxBodyKb') ?? d.maxBodyKb,
      interceptTimeoutSec: sp.getInt('${_p}interceptTimeoutSec') ?? d.interceptTimeoutSec,
      repeaterTimeoutSec: sp.getInt('${_p}repeaterTimeoutSec') ?? d.repeaterTimeoutSec,
      homeUrl: sp.getString('${_p}homeUrl') ?? d.homeUrl,
    );
  }

  Future<void> save(AppSettings s) async {
    final sp = await SharedPreferences.getInstance();
    await sp.setString('${_p}themeMode', s.themeMode.name);
    await sp.setInt('${_p}scanSocketBudget', s.scanSocketBudget);
    await sp.setInt('${_p}scanTimeoutMs', s.scanTimeoutMs);
    await sp.setBool('${_p}resolveHostnames', s.resolveHostnames);
    await sp.setInt('${_p}monitoringIntervalSec', s.monitoringIntervalSec);
    await sp.setBool('${_p}notifications', s.notifications);
    await sp.setBool('${_p}saveRequestBodies', s.saveRequestBodies);
    await sp.setBool('${_p}saveResponseBodies', s.saveResponseBodies);
    await sp.setBool('${_p}storeCookies', s.storeCookies);
    await sp.setBool('${_p}redactSensitive', s.redactSensitive);
    await sp.setInt('${_p}maxBodyKb', s.maxBodyKb);
    await sp.setInt('${_p}interceptTimeoutSec', s.interceptTimeoutSec);
    await sp.setInt('${_p}repeaterTimeoutSec', s.repeaterTimeoutSec);
    await sp.setString('${_p}homeUrl', s.homeUrl);
  }
}
