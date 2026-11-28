# Database schema

SQLite file `network_mapper_pro.db` in the app support directory. `PRAGMA foreign_keys = ON`. Schema version **3**, built by additive migrations in `lib/core/db/migrations.dart` (each step only creates tables/indexes; shipped steps are never edited, nothing is dropped on upgrade). A fresh install runs steps 1→3; an upgrade runs only the missing steps inside a transaction.

| Step | Adds |
|---|---|
| v1 | `scans`, `devices`, `scan_devices`, `port_results`, `monitoring_sessions`, `monitoring_events` |
| v2 | `web_testing_sessions`, `web_requests`, `web_responses` |
| v3 | `request_collections`, `saved_requests`, `security_findings` |

## Network tables

**scans** — one discovery run. `id`, `started_at`, `finished_at`, `scan_type` (quick/standard/custom), `subnet`, `local_ip`, `gateway`, `ssid` (only if the user granted location), `ports_probed`, `hosts_probed`, `hosts_alive`, `new_devices`, `status` (running/completed/cancelled/failed), `mac_source` (arp/unavailable). Index: `started_at`.

**devices** — one per (network, IPv4). `network_key` (`cidr|gateway`), `ip`, `mac`*, `hostname`*, `vendor`*, `category`, `category_manual`, `custom_name`, `is_gateway`, `is_self`, `first_seen`, `last_seen`, `is_online`, `last_response_ms`, `detection_method` (e.g. `tcp-refused:22`, `arp`, `self`), `notes`, `favorite`. Unique index `(network_key, ip)`; index `mac`. (*null when not genuinely available.)

**scan_devices** — devices seen in a scan. PK `(scan_id, device_id)`, FKs → `scans`, `devices` (CASCADE). `ip`, `hostname`, `response_ms`, `detection_method`, `is_new`. Index `device_id`.

**port_results** — TCP assessment results. FK `device_id` (CASCADE), `run_at` (groups one run), `port`, `protocol` ('tcp'), `state` (open/closed/timeout/unknown), `response_ms`, `service`. Index `(device_id, run_at)`.

**monitoring_sessions** — one per monitored device (UNIQUE `device_id`, CASCADE). `interval_sec`, `active`, `notify`, `created_at`, `last_state`, `last_change_at`, `last_success_at`, `last_checked_at`.

**monitoring_events** — FK `session_id`, `device_id` (CASCADE). `ts`, `kind` (`sample` | `transition`), `state`, `response_ms`, `outage_ms`. Samples are pruned to 2000 per session; transitions are kept. Indexes `(session_id, ts)`, `(kind, ts)`.

## Web Tester tables

**web_testing_sessions** — `name`, `authorized_domains` (one scope rule per line, canonical form), `status` (active/paused/stopped), `started_at`, `ended_at`, `notes`.

**web_requests** — FK `session_id` (CASCADE), self-FK `parent_request_id` (SET NULL; replays point at their original). `source_type` (navigation/fetch/xhr/resourceError/repeater/manual), `method`, `url`, `host`, `path`, `query`, `request_headers` (JSON `[[name,value],…]`, order and duplicates preserved), `content_type`, `body`, `resource_type`, `timestamp`, `scope_result` (in_scope/out_of_scope), `intercept_action`, `was_modified`, `redacted`, `http_version`. Indexes `(session_id, timestamp)`, `host`, `method`.

**web_responses** — 1:1 with a request (UNIQUE `request_id`, CASCADE). `status_code`, `status_message`, `headers` (JSON), `content_type`, `body`, `body_truncated`, `size`, `duration_ms`, `error`, `received_at`. Index `status_code`.

**request_collections** — `name`, `notes`, `created_at`.

**saved_requests** — FK `collection_id` (CASCADE), `source_request_id` (SET NULL), `name`, `method`, `url`, `headers` (JSON), `body`, `notes`, `created_at`, `updated_at`.

**security_findings** — FK `request_id`, `session_id` (CASCADE). `rule_id`, `severity` (informational/low/medium/high), `title`, `description`, `verification`, `evidence`, `created_at`. Unique `(request_id, rule_id, evidence)` so re-running analysis does not duplicate.

## What is stored, and what is not

* Bodies are stored only if enabled in settings, capped (default 256 KB).
* Redaction (default on) runs before insert; `Cookie` is not stored unless "store cookies" is enabled; `Set-Cookie` keeps only name + attributes.
* Out-of-scope requests keep only `scheme://host/`.
* Nothing in the database is ever uploaded. Settings → "delete all Web Tester data" / "delete network data" wipe the respective tables.
