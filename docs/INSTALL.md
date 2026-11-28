# Install & build

## Download (recommended)

Every push to `main` builds a release APK in GitHub Actions (**Actions → Android CI → latest run → Artifacts → `network-mapper-pro-apk`**). Tagged versions (`v*`) attach the APK to a GitHub Release.

The CI APK is signed with the debug key so it installs directly ("Install unknown apps" must be allowed for your file manager/browser). For store distribution, sign with your own keystore — never commit it.

Requirements: Android 7.0 (API 24) or newer, with an up-to-date **Android System WebView**.

### Permissions requested

| Permission | Why | When |
|---|---|---|
| INTERNET | TCP probes, reverse DNS, embedded browser, Repeater | install time |
| ACCESS_NETWORK_STATE / ACCESS_WIFI_STATE | IP, gateway, prefix, DNS, transport | install time |
| ACCESS_FINE/COARSE_LOCATION | Android only reveals the Wi-Fi SSID with location permission | only when you tap "show SSID" |
| POST_NOTIFICATIONS (Android 13+) | Monitoring alerts | when you add a device to monitoring / enable alerts |

## Build from source

```bash
# Flutter 3.50.1 stable (Dart 3.14), Java 21, Android SDK (compileSdk 37)
git clone https://github.com/Ho3einX/NetworkMapperPro.git
cd NetworkMapperPro
flutter pub get
flutter analyze
flutter test            # host-side tests; needs libsqlite3 (sudo apt-get install libsqlite3-dev)
flutter build apk --release
```

The APK is written to `build/app/outputs/flutter-apk/app-release.apk`.

### Notes

* Host-side database tests use `sqflite_common_ffi` with the system SQLite (see `hooks.user_defines` in `pubspec.yaml`).
* `flutter_local_notifications` requires core-library desugaring; it is enabled in `android/app/build.gradle.kts`.
