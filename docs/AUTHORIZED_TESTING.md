# Authorized testing guide

Network Mapper Pro is a **legitimate, local-only** tool for people who administer their own networks and test web applications they own or are explicitly permitted to test.

## Before you start

1. **Get written permission** for every network and web application that you do not personally own. Include scope (hosts/domains, IP ranges), time window, allowed techniques, and a contact person.
2. Prefer a **staging/test environment** over production.
3. Know your local law. Unauthorized scanning or testing can be illegal even if nothing is damaged.

## How the app enforces boundaries

| Control | What it does |
|---|---|
| Private networks only | Discovery and custom scans accept only RFC 1918 / CGNAT / link-local addresses. Public IPs are refused. |
| Authorization confirmation | Custom scan targets and every port assessment require an explicit "I own / I am authorized" confirmation. |
| Polite probing | TCP connect only, bounded concurrency, timeouts, max 1024 ports per run. No exploits, no flooding, no DoS. |
| Explicit scope | A Web Tester session has an explicit allowlist (exact hosts, `*.domain` wildcards, optional scheme/port). Public suffixes (`com`, `co.uk`, `github.io`…) and IP wildcards are rejected. Scope is never widened automatically; adding domains later requires confirmation. |
| Scope everywhere | Capture details, interception, edits and replays only for in-scope URLs. Out-of-scope traffic is recorded as origin only (no path, headers or body). |
| No silent sending | The Repeater never sends on page load; each send shows the destination host and requires confirmation; POST/PUT/PATCH/DELETE need an extra acknowledgement. |
| No credential leakage | Credentials are stripped when replaying to a different origin; redaction is on by default for storage and exports. |
| No TLS tricks | No CA installation, no pinning bypass, TLS errors are never ignored. |
| Local only | No telemetry, no cloud, no automatic upload. Data can be deleted per session or wiped in one tap. |

## Recommended workflow

1. Create a **Testing session** with a clear name and the exact authorized domains.
2. Browse the target in the **embedded browser**; watch the scope indicator.
3. Review **HTTP History**; run **passive analysis** on interesting responses.
4. Use the **Interceptor** sparingly (it pauses real user actions) and the **Repeater** for controlled, confirmed replays.
5. Compare responses to understand behaviour changes; add notes.
6. **Stop** the session, export a **redacted** report (PDF/CSV/JSON), and delete data you no longer need.

## What passive findings mean

Findings are *observations*, each with a severity (Informational / Low / Medium / High), the reasoning, and manual verification steps. A missing header is not a vulnerability by itself. Always verify manually and consider context before reporting.
