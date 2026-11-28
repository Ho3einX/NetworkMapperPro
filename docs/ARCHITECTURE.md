# Architecture

Flutter (Dart 3.14, Flutter 3.50.1), Material 3 via `material_ui`, Riverpod 3 for state/DI, SQLite via `sqflite`. Feature-based layout:

```
lib/
  main.dart                     opens the DB, injects it into ProviderScope
  app/                          MaterialApp (fa-IR, RTL, Vazirmatn, light/dark), navigation shell
  core/
    db/                         AppDatabase + versioned additive migrations
    net/                        IPv4/subnet math, TCP prober + bounded concurrency, port names, OUI table
    settings/                   AppSettings (shared_preferences)
    theme/ utils/ widgets/      design system, Persian/Jalali formatting, shared widgets
    notifications.dart          flutter_local_notifications wrapper
    providers.dart              repositories/services as Riverpod providers
  features/
    network/   data: NetworkInfoService (MethodChannel + network_info_plus + connectivity_plus)
    scan/      data: DiscoveryService, ArpTable, ScanRepository · domain: scan models, comparison · presentation
    devices/   data: DeviceRepository (dedupe) · domain: Device, category inference · presentation
    ports/     data: PortScanner, PortRepository · domain: PortResult, PortDiff · presentation
    topology/  domain: deterministic layout (no fabricated links) · presentation: InteractiveViewer canvas
    monitoring/ data: MonitoringRepository, MonitoringService (foreground Timer) · domain: state machine
    history/   scan history, details, scan comparison
    reports/   CSV/JSON/PDF builders (pdf + Vazirmatn), share sheet
    web_tester/
      domain:  scope, HTTP models, redaction, RequestDraft (editor model), URL validation,
               text diff, response comparison, passive analyzer, JS bridge message parser
      data:    WebRepository, RepeaterClient (Dio), StoragePolicy, WebCaptureController,
               instrumentation script
      presentation: browser, history, request detail, interceptor, editor, repeater,
               response viewer, compare, sessions, collections
    settings/  settings screen
android/app/src/main/kotlin/.../LinkInfo.kt   read-only LinkProperties MethodChannel
```

Rules: `domain` is pure Dart (no Flutter/plugins where possible) and carries most of the unit tests; `data` talks to SQLite, sockets, Dio and platform channels; `presentation` holds widgets and Riverpod notifiers. Repositories take a `Database`, so tests inject an in-memory `sqflite_common_ffi` database.

## Network discovery pipeline

```
NetworkInfoService ──► subnet (IP + prefix) ──► target list (≤ /24, private only)
        │
        ▼
DiscoveryService
  1. per host: TCP connect to N common ports in parallel (Socket.startConnect + timeout)
     open ⇒ alive, ECONNREFUSED ⇒ alive, timeout/unreachable ⇒ unknown
     concurrency bounded by a socket budget (hosts in flight = budget / ports)
  2. /proc/net/arp (if readable) ⇒ MAC + ARP-only hosts
  3. reverse DNS (8 at a time, 1.5 s timeout)
        │
        ▼
ScanRepository.complete (one transaction)
  upsert devices by (network_key, ip) · scan_devices rows · mark unseen devices offline (not for cancelled scans)
```

## Web Tester hybrid capture

```
           ┌──────────────── Android System WebView ────────────────┐
 user ───► │ page JS ──fetch/XHR──► [instrumentation wrapper] ──► net │
           │                         │  ▲  (await decision when      │
           │                         │  │   interceptor on; timeout  │
           │                         │  │   ⇒ forward)               │
           └─────────────────────────┼──┼─────────────────────────────┘
               NMPBridge.postMessage │  │ runJavaScript(__nmp.resolve)
                                     ▼  │
 NavigationDelegate ──► WebCaptureController ──► StoragePolicy (redact, caps) ──► SQLite
 (navigation, HTTP errors,         │ scope check (session allowlist)
  TLS errors)                      │ interceptor queue + Dart-side timeout
                                   │ RawVault (memory-only originals)
                                   ▼
                        Repeater (Dio, TLS-validating) ──► storeReplay (separate record, parent link)
```

* **(A) Observation**: `NavigationDelegate` callbacks (navigation URL, `onHttpError` status+headers, `onWebResourceError`, `onSslAuthError` → always `cancel()`).
* **(B) Instrumentation**: `lib/features/web_tester/data/instrumentation_script.dart`, injected only into in-scope pages while a session is capturing. It wraps `window.fetch` and `XMLHttpRequest.prototype.open/setRequestHeader/send`, reports metadata as JSON, and — when the interceptor is enabled — awaits a decision with a safety timeout.
* **(C) App-owned client**: `RepeaterClient.plan()` validates the URL, enforces scope, refuses redaction placeholders/CRLF/invalid header names, strips credentials across origins, and returns warnings for the confirmation dialog; `send()` performs the request with normal TLS, no redirects, no cookie jar.

The script's behaviour (reporting, edit, drop, safety timeout, release-all, sync-XHR exemption, non-text bodies) is tested in a simulated browser environment by `tool/instrumentation_test.js`, which extracts the exact string shipped in the app.

The JS channel exists on every page loaded in the WebView; Dart ignores messages whose page is out of scope, and the parser type-checks and size-caps every field.

## State management

* Repositories/services are plain classes exposed as `Provider`s.
* Read models are `FutureProvider`s that watch a `DataVersion` counter (`networkDataVersionProvider`, `webDataVersionProvider`); writers bump it to refresh lists.
* Long-lived controllers: `ScanController` (Notifier), `MonitoringService` (Timer, paused on `AppLifecycleState != resumed`), `WebCaptureController` (ChangeNotifier shared by browser/interceptor/repeater), `RepeaterController` (tabs).

## Security & privacy design

See [AUTHORIZED_TESTING.md](AUTHORIZED_TESTING.md) and [LIMITATIONS.md](LIMITATIONS.md). Summary: no backend, no telemetry, system-CA-only trust, explicit scope, confirmation before replay, redaction by default, one-tap deletion.

### Why there is no secure-storage dependency

The spec suggests secure storage for sensitive settings. The app deliberately stores **no** credentials, API keys or tokens in settings: preferences (theme, timeouts, storage toggles) are non-sensitive and live in `shared_preferences`; captured secrets are redacted before they reach SQLite, and unredacted originals live only in memory (`RawVault`). Adding `flutter_secure_storage` would protect nothing, so it was left out. If a future feature needs to persist a secret (e.g. an API key for a target), it should be stored with Android Keystore-backed storage, never in SQLite or preferences.

### PDF reports

`pdf` renders Persian with Vazirmatn (Arabic shaping + bidi). Its text engine has no ZWNJ support and Vazirmatn lacks arrow glyphs, so report text is normalised (ZWNJ → space, `→` → `->`) and table columns are emitted in right-to-left order. `test/pdf_report_test.dart` generates both reports on the host.
