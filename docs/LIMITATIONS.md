# Limitations (Android + WebView)

This document lists what Network Mapper Pro **cannot** do, or can only do partially. The app is designed to show "unavailable" rather than guess.

## Network discovery (Android, no root)

| Topic | Reality |
|---|---|
| ICMP ping | Not used. Unprivileged apps cannot send raw ICMP reliably, and `/system/bin/ping` behaviour varies by OEM. |
| How hosts are found | TCP connect probes to a few common ports per address. A completed handshake (*open*) **or** a reset (*connection refused*) proves the host is alive. |
| Hosts that are missed | Devices that silently drop every probe (firewalled PCs, many phones in Doze, some IoT devices) are not discovered. A device missing from one scan is reported as "did not respond", never as "removed". |
| MAC addresses | Read only from `/proc/net/arp`. **Android 10+ (API 29) blocks this file for normal apps**, so on most modern phones MAC is "unavailable". The app never fabricates a MAC. |
| Vendor | Only from a real, globally-administered MAC found in a small offline OUI table. Randomized/private MACs (locally-administered bit) never get a vendor. The table is intentionally small; a miss means "unknown". |
| Hostnames | Reverse DNS (PTR) via the system resolver. Works when the router's DNS knows DHCP names; mDNS/NetBIOS names are not queried. |
| Device category | A best-effort *inference* from observed evidence (gateway role, open ports, vendor, hostname). Shown as "حدسی" (inferred) and user-overridable. |
| OS detection | Not implemented (would require raw packets / fingerprinting). Never guessed. |
| Large subnets | Subnets larger than /24 are clamped to the /24 around the phone. Custom targets are limited to 1024 private addresses. |
| Public networks | Scanning public IP space is refused. Cellular connections are not scannable. |
| Device identity | Devices are identified by (subnet + gateway, IPv4). DHCP re-assignment can make one device appear under a new IP, or (rarely) two devices share a history. A different MAC at a known IP — when MACs are readable — starts a new identity. |
| SSID | Android requires location permission (and location services on) to reveal the SSID. Asked only when the user taps "show SSID". |
| DNS servers / prefix length | Read via a small Kotlin MethodChannel using `ConnectivityManager.getLinkProperties()` (read-only). Falls back to `network_info_plus`. |

## TCP port assessment

* Plain TCP connect, immediately closed; no banner grabbing, no payloads, no UDP.
* States: Open, Closed (RST), Timeout/No response (filtered *or* host down — **not** closed), Unknown (other errors).
* Service names come from a local well-known-ports table; they describe what *usually* listens there, not a fingerprint.
* At most 1024 ports per run, 32 concurrent connections. An open port is not a vulnerability.

## Topology

* Only one relationship is drawn as a line: this phone's **default route** to the gateway (read from the OS routing table).
* All other devices are *grouped* around the gateway by category. Switches, access points, mesh nodes and cabling cannot be detected by TCP probes, so no physical links are drawn.

## Monitoring

* Foreground-only, conservative polling (minimum interval 30 s, single 15 s ticker that checks only sessions whose interval elapsed).
* The ticker pauses when the app goes to the background. Android Doze, App Standby and OEM battery savers would otherwise freeze or kill it unpredictably; we prefer an honest gap in the history over pretending.
* A WorkManager/foreground-service implementation was deliberately not added: WorkManager's minimum period is 15 minutes, and a permanent foreground service for LAN pings is hard to justify to users and to Play policy.
* "Outage duration" is an estimate bounded by the polling interval.
* A device that drops all TCP looks "down" even if it is on.

## Web Tester — what is and is not visible

The Web Tester only ever looks at traffic of **the app's own embedded WebView** and requests the user creates manually. It is not a proxy.

| Traffic | Visible? |
|---|---|
| Main-frame and sub-frame navigations | URL only, via `NavigationDelegate.onNavigationRequest`. **Request/response headers and bodies of navigations are not exposed by Android WebView.** |
| HTTP error responses (4xx/5xx) for any resource | Status + response headers via `onHttpError`. |
| Load errors incl. TLS errors | Via `onWebResourceError` / `onSslAuthError` (always cancelled). |
| `fetch()` and `XMLHttpRequest` from in-scope pages | Method, URL, headers set by the page, text bodies, status, CORS-exposed response headers, text response bodies — via the injected instrumentation script. |
| Cookies on fetch/XHR | **Not visible** — the browser adds them after our hook (forbidden header). |
| Requests made before injection | Can be missed: Android WebView has no document-start user scripts in `webview_flutter`, so the script is injected at `onPageStarted` and again at `onPageFinished`. |
| Images, CSS, scripts, fonts, media (native sub-resources) | **Not captured** (only errors are). |
| Service worker requests, `navigator.sendBeacon`, `<form>` posts, prefetch, browser-generated requests | **Not captured.** |
| WebSocket, EventSource/streaming, WebRTC | **Not captured.** |
| HTTP/2, HTTP/3 details | Not visible; the WebView negotiates them internally. The Repeater uses HTTP/1.1 (Dart `HttpClient`). |
| Opaque (no-cors) responses | Status and body are hidden by the browser; recorded as "opaque". |
| Cross-origin response headers | Only CORS-exposed headers are readable from JS. |
| Certificate-pinned / TLS-invalid sites | Not bypassed. The connection fails and is recorded as a TLS error. |
| Other apps' traffic | Never. No VPN, no proxy, no CA installation. |

### Interceptor

* Only instrumented `fetch`/XHR from **in-scope pages** to **in-scope URLs** are paused; everything else is released immediately.
* Every paused request has a safety timeout (default 30 s, configurable 5–120 s) after which it is forwarded unchanged.
* Synchronous XHR is never paused. Non-text bodies (FormData, Blob, streams) cannot be edited.
* Forbidden headers (Cookie, Host, Origin, …) set in an edit are silently ignored by the browser itself.
* Turning the interceptor off releases every paused request.

### Repeater

* Dart `HttpClient` via Dio with **normal TLS validation** (system trust store only; user-installed CAs are not trusted by the app's network security config).
* Redirects are not followed automatically; no cookie jar.
* Cookie / Authorization / Proxy-Authorization are stripped when the destination origin differs from the original request's origin.
* Requests containing `[REDACTED]` placeholders are refused; the user must enter real values (or reveal the in-memory original during an active session).
* "Cancel" aborts the Dart request; the server may already have processed it.

### Storage & redaction

* Redaction is on by default: `Authorization`, `Proxy-Authorization`, `Cookie` (dropped), `Set-Cookie` (value removed, attributes kept), API-key/CSRF/token headers, password/token/secret-like fields in query strings, form and JSON bodies, and JWT/Bearer-looking strings.
* Heuristic: unusual field names may not be recognised. Review exports before sharing.
* Unredacted copies of the latest 200 captured requests are kept **in memory only** for explicit, temporary inspection during the active session; they are cleared when the session stops or the app exits.
* Cleartext HTTP is allowed app-wide because authorized targets (e.g. a router admin page) are chosen at runtime and Android's network security config cannot express runtime scope. The app enforces scope itself and flags plain HTTP in passive analysis.

## Not tested on a physical device by the author's CI

CI builds the release APK and runs host-side unit/integration tests. WebView behaviour, notifications, the MethodChannel and real LAN discovery must be validated on real devices; see the main README's status table.
