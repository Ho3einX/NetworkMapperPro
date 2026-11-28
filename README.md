<div dir="rtl">

# نقشه‌بردار شبکه حرفه‌ای (Network Mapper Pro)

برنامه اندرویدی **محلی و آفلاین** برای کشف دستگاه‌های شبکه محلی، ارزیابی پورت‌های TCP، نقشه شبکه، مانیتورینگ دسترس‌پذیری و یک **محیط آزمون امنیت وب مجاز** (مرورگر داخلی، تاریخچه HTTP، اینترسپتور، ویرایشگر درخواست، ریپیتر، مقایسه پاسخ و تحلیل غیرفعال). رابط کاربری کاملاً فارسی، راست‌به‌چپ، با فونت وزیرمتن و تاریخ شمسی.

> ⚠️ فقط برای شبکه‌ها و وب‌سایت‌هایی که مالک آن هستید یا مجوز صریح آزمون آن را دارید. راهنما: [docs/AUTHORIZED_TESTING.md](docs/AUTHORIZED_TESTING.md)

## امکانات

- **داشبورد**: SSID (با اجازه کاربر)، آی‌پی، گیت‌وی، ماسک/زیرشبکه، DNS، تعداد دستگاه‌ها، دستگاه‌های پاسخ‌دهنده و جدید، رویدادهای اخیر، نمودار فعالیت.
- **اسکن شبکه**: سریع / استاندارد / سفارشی، پیشرفت زنده، هم‌زمانی محدود و مهلت‌دار، فقط شبکه‌های خصوصی، تأیید مجوز برای اهداف سفارشی.
- **دستگاه‌ها**: آی‌پی، MAC و سازنده (فقط در صورت دسترسی واقعی)، نام میزبان، نوع (حدسی و قابل تغییر)، اولین/آخرین مشاهده، زمان پاسخ، پورت‌های باز، یادداشت، نشان‌گذاری.
- **ارزیابی پورت TCP**: پورت‌های رایج، فهرست/بازه سفارشی (حداکثر ۱۰۲۴)، وضعیت‌های باز/بسته/بدون پاسخ/نامشخص، مقایسه با ارزیابی قبلی.
- **نقشه شبکه**: زوم/جابه‌جایی، فیلتر نوع و وضعیت، جستجو، پنل جزئیات، چیدمان خودکار و قابل ویرایش؛ بدون رسم اتصال‌های ساختگی.
- **مانیتورینگ**: فاصله قابل تنظیم، تاریخچه زمان پاسخ، تغییرات وضعیت، آخرین پاسخ موفق، مدت قطعی تخمینی، اعلان محلی.
- **تاریخچه**: ذخیره همه اسکن‌ها و **مقایسه دو اسکن**.
- **وب تستر**: جلسات آزمون با محدوده صریح، مرورگر داخلی با نشانگر HTTPS و محدوده، ثبت ناوبری و fetch/XHR، فیلترهای حرفه‌ای، اینترسپتور با مهلت ایمن، ویرایشگر کامل درخواست، ریپیتر چندتبی با تأیید قبل از ارسال، نمایشگر پاسخ (Pretty/Raw/Headers/JSON/HTML/Preview)، مقایسه پاسخ‌ها، مجموعه‌ها، تحلیل غیرفعال.
- **گزارش**: PDF فارسی (وزیرمتن)، CSV و JSON؛ حذف اطلاعات حساس به‌طور پیش‌فرض.
- **حریم خصوصی**: بدون سرور، بدون تله‌متری، حذف یک‌مرحله‌ای داده‌ها.

## محدودیت‌های مهم (صادقانه)

- اندروید ۱۰ به بعد خواندن جدول ARP را مسدود می‌کند؛ بنابراین **MAC و سازنده معمولاً در دسترس نیست** و ساخته نمی‌شود.
- دستگاه‌هایی که همه بسته‌های TCP را بی‌پاسخ می‌گذارند کشف نمی‌شوند.
- وب تستر **پراکسی نیست**: فقط ترافیک مرورگر داخلی خود برنامه را می‌بیند؛ هدرهای ناوبری، تصاویر/CSS، Service Worker، WebSocket و کوکی‌های fetch قابل مشاهده نیستند.
- مانیتورینگ فقط وقتی برنامه باز است اجرا می‌شود.

جزئیات کامل: [docs/LIMITATIONS.md](docs/LIMITATIONS.md)

## نصب

فایل APK هر بیلد در GitHub Actions (Artifacts) موجود است. ساخت از سورس: [docs/INSTALL.md](docs/INSTALL.md)

</div>

---

# Network Mapper Pro (English)

A **local-first, offline** Android app (Flutter) for home/lab network administration and **authorized** web application testing. Persian (fa-IR) RTL UI with the Vazirmatn font and Jalali dates.

> ⚠️ Use only on networks and web applications you own or are explicitly authorized to test. See [docs/AUTHORIZED_TESTING.md](docs/AUTHORIZED_TESTING.md).

## Features

| Area | What it does |
|---|---|
| Dashboard | SSID (opt-in), local IP, gateway, subnet/mask, DNS servers (via `LinkProperties`), device counts, new devices, monitored devices, recent events, activity chart, "Start network scan". |
| Discovery | Quick / standard / custom scans of the active private subnet (clamped to /24), TCP connect probes where *open* **or** *refused* proves a host is alive, bounded concurrency, timeouts, live progress, reverse DNS, ARP MACs only if readable. |
| Devices | Deduplicated device records (IP, MAC*, hostname*, vendor*, category inferred & overridable, first/last seen, availability, response time, open ports, notes, favourite) and a full detail screen. |
| TCP ports | Authorized single-device checks: common ports or custom lists/ranges (≤ 1024), configurable timeout, Open / Closed / Timeout / Unknown, local service names, diff against the previous run. |
| Topology | Zoom/pan canvas, category & online filters, search, node panel, auto layout, draggable nodes, reset. Only the phone→gateway default route is drawn; nothing is fabricated. |
| Monitoring | Per-device interval, availability checks, response-time chart, state transitions, last success, estimated outage, local notifications; conservative foreground-only polling. |
| History | All scans persisted; scan-to-scan comparison (appeared / disappeared / changed). |
| Web Tester | Sessions with explicit scope allowlists; embedded browser (URL bar, back/forward/reload/stop/home, HTTPS & scope indicators, nav history); HTTP history with method/domain/status/content-type/source/URL filters; interceptor (forward / drop / edit / send to repeater, safe timeout); request editor (method, URL, headers, query params with encode/decode, JSON/text/form bodies, highlighted JSON, change warnings); multi-tab repeater (confirmation, scope check, cross-origin credential stripping, cancel, timeout); response viewer (Pretty/Raw/Headers/JSON tree/escaped HTML/isolated preview); response comparison; collections; passive analysis with severities and manual verification steps. |
| Reports | PDF (Persian, Vazirmatn), CSV (formula-injection safe), JSON — network and web reports, redacted by default. |
| Privacy | No backend, no telemetry, system-CA-only trust, redaction by default, per-session and one-tap deletion. |

\* only when genuinely available.

## Honest limitations

Highlights (full list in [docs/LIMITATIONS.md](docs/LIMITATIONS.md)):

* Android 10+ blocks `/proc/net/arp` → MAC/vendor usually unavailable (never invented).
* Hosts that drop all TCP probes are invisible to an unprivileged app.
* The Web Tester is **not a proxy**: it sees the embedded WebView's navigations (URL only), HTTP errors, and instrumented `fetch`/XHR from in-scope pages. Native sub-resources, service workers, WebSockets, beacons, form posts and fetch cookies are not visible; requests issued before script injection can be missed.
* No TLS bypass, no CA installation, no pinning bypass, no interception of other apps.
* Monitoring pauses when the app is in the background.

## Documentation

* [Architecture](docs/ARCHITECTURE.md) · [Database schema](docs/DATABASE.md) · [Limitations (Android + WebView)](docs/LIMITATIONS.md)
* [Authorized testing guide](docs/AUTHORIZED_TESTING.md) · [Install & build](docs/INSTALL.md) · [Example testing session](docs/EXAMPLE_SESSION.md)
* Screenshots: see [docs/screenshots](docs/screenshots/README.md) (must be captured on a real device; none are fabricated).

## Tech stack

Flutter 3.50.1 / Dart 3.14 · Material 3 (`material_ui`) · Riverpod 3 · sqflite (+ `sqflite_common_ffi` for tests) · fl_chart · flutter_svg · connectivity_plus · network_info_plus · webview_flutter · Dio · flutter_local_notifications · pdf · share_plus · shamsi_date · a small Kotlin MethodChannel for `LinkProperties`.

## Development

```bash
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test          # needs libsqlite3-dev on Linux
node tool/instrumentation_test.js   # behavioural test of the injected fetch/XHR script
flutter build apk --release
```

CI (`.github/workflows/android.yml`): format check, analyze, Flutter tests, Node test of the instrumentation script, release APK artifact; tags `v*` publish a GitHub Release.

## License

[MIT](LICENSE). Vazirmatn font: SIL Open Font License ([assets/fonts/OFL.txt](assets/fonts/OFL.txt)).
