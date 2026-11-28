import 'package:sqflite/sqflite.dart';

/// Versioned, additive schema migrations. Each step only CREATEs or ALTERs (adds);
/// nothing is ever dropped, so updating the app never destroys existing data.
///
/// To change the schema: append a new step and bump [schemaVersion]. Never edit a
/// step that has already shipped.
const int schemaVersion = 3;

typedef Migration = Future<void> Function(DatabaseExecutor db);

final Map<int, Migration> migrations = {1: _v1Network, 2: _v2WebTester, 3: _v3CollectionsFindings};

/// Applies every step in (from, to]. Used by onCreate (from = 0) and onUpgrade.
Future<void> migrate(DatabaseExecutor db, int from, int to) async {
  for (var v = from + 1; v <= to; v++) {
    final step = migrations[v];
    if (step == null) throw StateError('Missing migration step $v');
    await step(db);
  }
}

Future<void> _v1Network(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE scans (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      started_at INTEGER NOT NULL,
      finished_at INTEGER,
      scan_type TEXT NOT NULL,
      subnet TEXT NOT NULL,
      local_ip TEXT,
      gateway TEXT,
      ssid TEXT,
      ports_probed TEXT,
      hosts_probed INTEGER NOT NULL DEFAULT 0,
      hosts_alive INTEGER NOT NULL DEFAULT 0,
      new_devices INTEGER NOT NULL DEFAULT 0,
      status TEXT NOT NULL DEFAULT 'running',
      mac_source TEXT
    )''');
  await db.execute('CREATE INDEX idx_scans_started ON scans(started_at)');

  await db.execute('''
    CREATE TABLE devices (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      network_key TEXT NOT NULL,
      ip TEXT NOT NULL,
      mac TEXT,
      hostname TEXT,
      vendor TEXT,
      category TEXT NOT NULL DEFAULT 'unknown',
      category_manual INTEGER NOT NULL DEFAULT 0,
      custom_name TEXT,
      is_gateway INTEGER NOT NULL DEFAULT 0,
      is_self INTEGER NOT NULL DEFAULT 0,
      first_seen INTEGER NOT NULL,
      last_seen INTEGER NOT NULL,
      is_online INTEGER NOT NULL DEFAULT 1,
      last_response_ms INTEGER,
      detection_method TEXT,
      notes TEXT,
      favorite INTEGER NOT NULL DEFAULT 0
    )''');
  await db.execute('CREATE UNIQUE INDEX idx_devices_net_ip ON devices(network_key, ip)');
  await db.execute('CREATE INDEX idx_devices_mac ON devices(mac)');

  await db.execute('''
    CREATE TABLE scan_devices (
      scan_id INTEGER NOT NULL REFERENCES scans(id) ON DELETE CASCADE,
      device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
      ip TEXT NOT NULL,
      hostname TEXT,
      response_ms INTEGER,
      detection_method TEXT,
      is_new INTEGER NOT NULL DEFAULT 0,
      PRIMARY KEY (scan_id, device_id)
    )''');
  await db.execute('CREATE INDEX idx_scan_devices_device ON scan_devices(device_id)');

  await db.execute('''
    CREATE TABLE port_results (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
      run_at INTEGER NOT NULL,
      port INTEGER NOT NULL,
      protocol TEXT NOT NULL DEFAULT 'tcp',
      state TEXT NOT NULL,
      response_ms INTEGER,
      service TEXT
    )''');
  await db.execute('CREATE INDEX idx_port_results_device ON port_results(device_id, run_at)');

  await db.execute('''
    CREATE TABLE monitoring_sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      device_id INTEGER NOT NULL UNIQUE REFERENCES devices(id) ON DELETE CASCADE,
      interval_sec INTEGER NOT NULL DEFAULT 60,
      active INTEGER NOT NULL DEFAULT 1,
      notify INTEGER NOT NULL DEFAULT 1,
      created_at INTEGER NOT NULL,
      last_state TEXT,
      last_change_at INTEGER,
      last_success_at INTEGER,
      last_checked_at INTEGER
    )''');

  await db.execute('''
    CREATE TABLE monitoring_events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER NOT NULL REFERENCES monitoring_sessions(id) ON DELETE CASCADE,
      device_id INTEGER NOT NULL REFERENCES devices(id) ON DELETE CASCADE,
      ts INTEGER NOT NULL,
      kind TEXT NOT NULL,
      state TEXT NOT NULL,
      response_ms INTEGER,
      outage_ms INTEGER
    )''');
  await db.execute('CREATE INDEX idx_monitoring_events_session ON monitoring_events(session_id, ts)');
  await db.execute('CREATE INDEX idx_monitoring_events_kind ON monitoring_events(kind, ts)');
}

Future<void> _v2WebTester(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE web_testing_sessions (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      authorized_domains TEXT NOT NULL,
      status TEXT NOT NULL DEFAULT 'active',
      started_at INTEGER NOT NULL,
      ended_at INTEGER,
      notes TEXT
    )''');

  await db.execute('''
    CREATE TABLE web_requests (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      session_id INTEGER REFERENCES web_testing_sessions(id) ON DELETE CASCADE,
      parent_request_id INTEGER REFERENCES web_requests(id) ON DELETE SET NULL,
      source_type TEXT NOT NULL,
      method TEXT NOT NULL,
      url TEXT NOT NULL,
      host TEXT NOT NULL,
      path TEXT,
      query TEXT,
      request_headers TEXT,
      content_type TEXT,
      body TEXT,
      resource_type TEXT,
      timestamp INTEGER NOT NULL,
      scope_result TEXT NOT NULL,
      intercept_action TEXT,
      was_modified INTEGER NOT NULL DEFAULT 0,
      redacted INTEGER NOT NULL DEFAULT 0,
      http_version TEXT
    )''');
  await db.execute('CREATE INDEX idx_web_requests_session ON web_requests(session_id, timestamp)');
  await db.execute('CREATE INDEX idx_web_requests_host ON web_requests(host)');
  await db.execute('CREATE INDEX idx_web_requests_method ON web_requests(method)');

  await db.execute('''
    CREATE TABLE web_responses (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      request_id INTEGER NOT NULL UNIQUE REFERENCES web_requests(id) ON DELETE CASCADE,
      status_code INTEGER,
      status_message TEXT,
      headers TEXT,
      content_type TEXT,
      body TEXT,
      body_truncated INTEGER NOT NULL DEFAULT 0,
      size INTEGER,
      duration_ms INTEGER,
      error TEXT,
      received_at INTEGER NOT NULL
    )''');
  await db.execute('CREATE INDEX idx_web_responses_status ON web_responses(status_code)');
}

Future<void> _v3CollectionsFindings(DatabaseExecutor db) async {
  await db.execute('''
    CREATE TABLE request_collections (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      name TEXT NOT NULL,
      notes TEXT,
      created_at INTEGER NOT NULL
    )''');

  await db.execute('''
    CREATE TABLE saved_requests (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      collection_id INTEGER REFERENCES request_collections(id) ON DELETE CASCADE,
      source_request_id INTEGER REFERENCES web_requests(id) ON DELETE SET NULL,
      name TEXT NOT NULL,
      method TEXT NOT NULL,
      url TEXT NOT NULL,
      headers TEXT,
      body TEXT,
      notes TEXT,
      created_at INTEGER NOT NULL,
      updated_at INTEGER NOT NULL
    )''');
  await db.execute('CREATE INDEX idx_saved_requests_collection ON saved_requests(collection_id)');

  await db.execute('''
    CREATE TABLE security_findings (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      request_id INTEGER REFERENCES web_requests(id) ON DELETE CASCADE,
      session_id INTEGER REFERENCES web_testing_sessions(id) ON DELETE CASCADE,
      rule_id TEXT NOT NULL,
      severity TEXT NOT NULL,
      title TEXT NOT NULL,
      description TEXT NOT NULL,
      verification TEXT NOT NULL,
      evidence TEXT,
      created_at INTEGER NOT NULL
    )''');
  await db.execute('CREATE INDEX idx_findings_session ON security_findings(session_id)');
  await db.execute('CREATE UNIQUE INDEX idx_findings_unique ON security_findings(request_id, rule_id, evidence)');
}
