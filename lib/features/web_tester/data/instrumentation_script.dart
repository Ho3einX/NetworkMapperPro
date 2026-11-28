/// JavaScript injected (via WebViewController.runJavaScript) into IN-SCOPE pages of the
/// embedded browser only. It wraps `fetch` and `XMLHttpRequest` to report request and
/// response metadata through the `NMPBridge` JavaScript channel and, when the interceptor
/// is enabled, waits for a decision from Dart (forward / drop / edit).
///
/// Safety properties:
/// * Every paused request has a timeout (default 30 s) after which it is FORWARDED
///   unchanged, so a page can never hang forever.
/// * Synchronous XHR is never paused (it would freeze the page).
/// * Non-text bodies (FormData, Blob, streams) are reported as a note, never altered.
/// * It only observes the page's own JS-initiated requests. Images, CSS, scripts,
///   iframes, service-worker traffic, WebSockets, beacons and the browser's own
///   requests are NOT visible here (see docs/LIMITATIONS.md).
/// * Injection happens after the page starts loading, so requests made by inline
///   scripts before injection can be missed.
const instrumentationScript = r'''
(function () {
  if (window.__nmp && window.__nmp.v === 1) { return 'already'; }
  var B = window.NMPBridge;
  if (!B || !B.postMessage) { return 'nobridge'; }
  var cfg = { intercept: false, timeout: 30000, maxBody: 262144 };
  var pending = {};
  var seq = 0;
  function nid() { seq++; return 'r' + Date.now().toString(36) + '_' + seq; }
  function post(o) {
    try { o.pageUrl = String(location.href); o.ts = Date.now(); B.postMessage(JSON.stringify(o)); } catch (e) {}
  }
  function abs(u) { try { return new URL(String(u), location.href).href; } catch (e) { return String(u); } }
  function trunc(s) { return (typeof s === 'string' && s.length > cfg.maxBody) ? s.slice(0, cfg.maxBody) : s; }
  function bodyInfo(b) {
    if (b === undefined || b === null) { return { body: null, text: true }; }
    if (typeof b === 'string') { return { body: trunc(b), text: true }; }
    if (typeof URLSearchParams !== 'undefined' && b instanceof URLSearchParams) { return { body: trunc(b.toString()), text: true }; }
    var kind = (b && b.constructor && b.constructor.name) || typeof b;
    return { body: null, text: false, note: 'non-text body: ' + kind };
  }
  function hlist(h) {
    var out = [];
    if (!h) { return out; }
    try {
      if (typeof Headers !== 'undefined' && h instanceof Headers) { h.forEach(function (v, k) { out.push([String(k), String(v)]); }); }
      else if (Array.isArray(h)) { h.forEach(function (p) { out.push([String(p[0]), String(p[1])]); }); }
      else { Object.keys(h).forEach(function (k) { out.push([String(k), String(h[k])]); }); }
    } catch (e) {}
    return out;
  }
  function decide(msg) {
    return new Promise(function (resolve) {
      var done = false;
      var t = setTimeout(function () {
        if (!done) { done = true; delete pending[msg.id]; resolve({ action: 'forward', reason: 'timeout' }); }
      }, cfg.timeout);
      pending[msg.id] = function (d) {
        if (done) { return; }
        done = true; clearTimeout(t); delete pending[msg.id];
        resolve(d || { action: 'forward' });
      };
      post(msg);
    });
  }
  window.__nmp = {
    v: 1,
    configure: function (c) { for (var k in c) { if (Object.prototype.hasOwnProperty.call(c, k)) { cfg[k] = c[k]; } } },
    resolve: function (id, d) { var f = pending[id]; if (f) { f(d); } },
    releaseAll: function () { Object.keys(pending).forEach(function (id) { pending[id]({ action: 'forward', reason: 'interceptor-off' }); }); }
  };

  var textual = /json|text|xml|javascript|html|x-www-form-urlencoded/i;

  var origFetch = window.fetch;
  if (typeof origFetch === 'function') {
    window.fetch = function (input, init) {
      var req = (typeof Request !== 'undefined' && input instanceof Request) ? input : null;
      var url = abs(req ? req.url : (input && input.href) ? input.href : input);
      init = init || {};
      var method = String(init.method || (req && req.method) || 'GET').toUpperCase();
      var headers = hlist(init.headers || (req && req.headers));
      var bi = bodyInfo(init.body);
      if (req && init.body == null && method !== 'GET' && method !== 'HEAD') {
        bi = { body: null, text: false, note: 'Request object body (not readable without consuming it)' };
      }
      var id = nid();
      var base = { id: id, kind: 'fetch', method: method, url: url, headers: headers, body: bi.body, bodyNote: bi.note || null, bodyText: !!bi.text };
      var go = function (d) {
        if (d && d.action === 'drop') {
          post({ type: 'dropped', id: id });
          return Promise.reject(new TypeError('Request dropped by Network Mapper Pro interceptor'));
        }
        var target = input, opts = init, edited = !!(d && d.action === 'edit');
        if (edited) {
          opts = Object.assign({}, init, { method: d.method, headers: d.headers });
          if (bi.text && typeof d.body === 'string') { opts.body = d.body; }
          if (d.method === 'GET' || d.method === 'HEAD') { delete opts.body; }
          if (req) { opts = Object.assign({ credentials: req.credentials, mode: req.mode, redirect: req.redirect }, opts); }
          target = d.url;
        }
        var sent = edited ? { method: d.method, url: abs(d.url), headers: d.headers, body: bi.text ? (opts.body == null ? null : String(opts.body)) : null } : {};
        post(Object.assign({ type: 'request', edited: edited, interceptReason: (d && d.reason) || null }, base, sent));
        var t0 = Date.now();
        return origFetch.call(window, target, opts).then(function (res) {
          var info = { type: 'response', id: id, status: res.status, statusText: res.statusText, headers: hlist(res.headers), duration: Date.now() - t0 };
          var ct = (res.headers && res.headers.get('content-type')) || '';
          if (res.type !== 'opaque' && textual.test(ct)) {
            res.clone().text().then(function (txt) {
              info.size = txt.length; info.body = trunc(txt); info.truncated = txt.length > cfg.maxBody; post(info);
            }, function () { post(info); });
          } else {
            var cl = res.headers && res.headers.get('content-length');
            if (cl) { info.size = parseInt(cl, 10); }
            if (res.type === 'opaque') { info.statusText = 'opaque (no-cors): status and body hidden by the browser'; }
            post(info);
          }
          return res;
        }, function (err) {
          post({ type: 'error', id: id, error: String((err && err.message) || err), duration: Date.now() - t0 });
          throw err;
        });
      };
      if (cfg.intercept) { return decide(Object.assign({ type: 'intercept' }, base)).then(go); }
      return go(null);
    };
  }

  var XP = XMLHttpRequest.prototype;
  var oOpen = XP.open, oSend = XP.send, oSet = XP.setRequestHeader;
  XP.open = function (m, u, async) {
    this.__nmp = { method: String(m).toUpperCase(), url: abs(u), headers: [], async: async !== false };
    return oOpen.apply(this, arguments);
  };
  XP.setRequestHeader = function (k, v) {
    if (this.__nmp) { this.__nmp.headers.push([String(k), String(v)]); }
    return oSet.apply(this, arguments);
  };
  XP.send = function (body) {
    var x = this, m = x.__nmp;
    if (!m) { return oSend.apply(x, arguments); }
    var id = nid(), bi = bodyInfo(body), t0 = Date.now(), dropped = false;
    var base = { id: id, kind: 'xhr', method: m.method, url: m.url, headers: m.headers, body: bi.body, bodyNote: bi.note || null, bodyText: !!bi.text };
    x.addEventListener('loadend', function () {
      if (dropped) { return; }
      if (x.status === 0) { post({ type: 'error', id: id, error: 'network error, CORS block or aborted', duration: Date.now() - t0 }); return; }
      var info = { type: 'response', id: id, status: x.status, statusText: x.statusText, rawHeaders: x.getAllResponseHeaders(), duration: Date.now() - t0 };
      try {
        if (x.responseType === '' || x.responseType === 'text') {
          var t = x.responseText || ''; info.size = t.length; info.body = trunc(t); info.truncated = t.length > cfg.maxBody;
        } else if (x.responseType === 'json') {
          var j = JSON.stringify(x.response); info.size = j ? j.length : 0; info.body = trunc(j);
        }
      } catch (e) {}
      post(info);
    });
    var go = function (d) {
      if (d && d.action === 'drop') { dropped = true; post({ type: 'dropped', id: id }); try { x.abort(); } catch (e) {} return; }
      var b = body;
      if (d && d.action === 'edit') {
        oOpen.call(x, d.method, d.url, true);
        (d.headers || []).forEach(function (p) { try { oSet.call(x, p[0], p[1]); } catch (e) {} });
        if (bi.text && typeof d.body === 'string') { b = d.body; }
        if (d.method === 'GET' || d.method === 'HEAD') { b = null; }
        post(Object.assign({ type: 'request', edited: true }, base, { method: d.method, url: abs(d.url), headers: d.headers, body: bi.text ? b : null }));
      } else {
        post(Object.assign({ type: 'request', edited: false, interceptReason: (d && d.reason) || null }, base));
      }
      t0 = Date.now();
      return oSend.call(x, b);
    };
    if (cfg.intercept && m.async) { decide(Object.assign({ type: 'intercept' }, base)).then(go); return; }
    return go(null);
  };
  post({ type: 'ready' });
  return 'installed';
})();
''';
