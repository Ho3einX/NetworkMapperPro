// Behavioural test of the injected fetch/XHR instrumentation script in a simulated
// browser environment (Node). Run: node tool/instrumentation_test.js
// It extracts the script from lib/features/web_tester/data/instrumentation_script.dart so
// the test always exercises the exact code shipped in the app.
'use strict';
const fs = require('fs');
const path = require('path');
const assert = require('assert');
const vm = require('vm');

const dart = fs.readFileSync(path.join(__dirname, '../lib/features/web_tester/data/instrumentation_script.dart'), 'utf8');
const script = dart.slice(dart.indexOf("r'''") + 4, dart.lastIndexOf("'''"));

function makeEnv() {
  const posted = [];
  const sent = [];
  class FakeResponse {
    constructor(status, body, headers) { this.status = status; this.statusText = 'OK'; this._body = body; this.headers = new Map(Object.entries(headers)); this.type = 'basic'; this.headers.forEach = Map.prototype.forEach.bind(this.headers); }
    clone() { return this; }
    text() { return Promise.resolve(this._body); }
  }
  const fetchImpl = (url, opts) => {
    sent.push({ kind: 'fetch', url: String(url), opts: opts || {} });
    return Promise.resolve(new FakeResponse(200, '{"ok":true}', { 'content-type': 'application/json' }));
  };
  class FakeXHR {
    constructor() { this.listeners = {}; this.status = 0; this.responseType = ''; }
    open(m, u, a) { this.m = m; this.u = u; this.h = []; }
    setRequestHeader(k, v) { this.h.push([k, v]); }
    send(b) { sent.push({ kind: 'xhr', method: this.m, url: this.u, headers: this.h, body: b }); this.status = 201; this.statusText = 'Created'; this.responseText = 'done'; setTimeout(() => (this.listeners.loadend || []).forEach((f) => f()), 0); }
    abort() { this.aborted = true; }
    addEventListener(e, f) { (this.listeners[e] = this.listeners[e] || []).push(f); }
    getAllResponseHeaders() { return 'content-type: text/plain\r\n'; }
  }
  const window = {
    location: { href: 'https://app.example.com/page' },
    NMPBridge: { postMessage: (s) => posted.push(JSON.parse(s)) },
    fetch: fetchImpl,
  };
  const ctx = { window, location: window.location, XMLHttpRequest: FakeXHR, URL, URLSearchParams, setTimeout, clearTimeout, Promise, JSON, Object, Date, TypeError, Array, String, parseInt };
  window.XMLHttpRequest = FakeXHR;
  vm.createContext(ctx);
  return { ctx, window, posted, sent, FakeXHR };
}

const tick = (ms = 5) => new Promise((r) => setTimeout(r, ms));

(async () => {
  // 1. Installation is idempotent.
  {
    const env = makeEnv();
    assert.strictEqual(vm.runInContext(script, env.ctx), 'installed');
    assert.strictEqual(vm.runInContext(script, env.ctx), 'already');
    assert.strictEqual(env.posted[0].type, 'ready');
  }

  // 2. fetch: request + response metadata are reported, relative URLs resolved.
  {
    const env = makeEnv();
    vm.runInContext(script, env.ctx);
    const res = await env.window.fetch('/api/items', { method: 'post', headers: { 'Content-Type': 'application/json' }, body: '{"a":1}' });
    assert.strictEqual(res.status, 200);
    await tick();
    const req = env.posted.find((m) => m.type === 'request');
    assert.strictEqual(req.url, 'https://app.example.com/api/items');
    assert.strictEqual(req.method, 'POST');
    assert.deepStrictEqual(req.headers, [['Content-Type', 'application/json']]);
    assert.strictEqual(req.body, '{"a":1}');
    const resp = env.posted.find((m) => m.type === 'response');
    assert.strictEqual(resp.id, req.id);
    assert.strictEqual(resp.status, 200);
    assert.strictEqual(resp.body, '{"ok":true}');
  }

  // 3. Interceptor: request waits for a decision; edit changes what is sent.
  {
    const env = makeEnv();
    vm.runInContext(script, env.ctx);
    env.window.__nmp.configure({ intercept: true, timeout: 5000 });
    const p = env.window.fetch('/api/a', { method: 'POST', body: 'x=1' });
    await tick();
    assert.strictEqual(env.sent.length, 0, 'paused request must not be sent yet');
    const ic = env.posted.find((m) => m.type === 'intercept');
    env.window.__nmp.resolve(ic.id, { action: 'edit', method: 'PUT', url: 'https://app.example.com/api/b', headers: [['X-T', '1']], body: 'x=2' });
    await p;
    assert.strictEqual(env.sent[0].url, 'https://app.example.com/api/b');
    assert.strictEqual(env.sent[0].opts.method, 'PUT');
    assert.strictEqual(env.sent[0].opts.body, 'x=2');
    assert.ok(env.posted.find((m) => m.type === 'request' && m.edited === true));
  }

  // 4. Drop rejects the page's promise and sends nothing.
  {
    const env = makeEnv();
    vm.runInContext(script, env.ctx);
    env.window.__nmp.configure({ intercept: true, timeout: 5000 });
    const p = env.window.fetch('/api/x');
    await tick();
    env.window.__nmp.resolve(env.posted.find((m) => m.type === 'intercept').id, { action: 'drop' });
    await assert.rejects(p, /dropped/);
    assert.strictEqual(env.sent.length, 0);
  }

  // 5. Safety timeout forwards the original request.
  {
    const env = makeEnv();
    vm.runInContext(script, env.ctx);
    env.window.__nmp.configure({ intercept: true, timeout: 30 });
    await env.window.fetch('/api/slow');
    assert.strictEqual(env.sent.length, 1);
    assert.strictEqual(env.posted.find((m) => m.type === 'request').interceptReason, 'timeout');
  }

  // 6. releaseAll (interceptor turned off) forwards everything pending.
  {
    const env = makeEnv();
    vm.runInContext(script, env.ctx);
    env.window.__nmp.configure({ intercept: true, timeout: 5000 });
    const ps = [env.window.fetch('/1'), env.window.fetch('/2')];
    await tick();
    env.window.__nmp.releaseAll();
    await Promise.all(ps);
    assert.strictEqual(env.sent.length, 2);
  }

  // 7. XHR: headers and body reported; async XHR is paused, sync XHR is not.
  {
    const env = makeEnv();
    vm.runInContext(script, env.ctx);
    const x = new env.window.XMLHttpRequest();
    x.open('POST', '/xhr', true);
    x.setRequestHeader('X-A', '1');
    x.send('body');
    await tick(10);
    const req = env.posted.find((m) => m.type === 'request' && m.kind === 'xhr');
    assert.strictEqual(req.url, 'https://app.example.com/xhr');
    assert.deepStrictEqual(req.headers, [['X-A', '1']]);
    const resp = env.posted.find((m) => m.type === 'response' && m.id === req.id);
    assert.strictEqual(resp.status, 201);
    assert.ok(resp.rawHeaders.includes('content-type'));

    env.window.__nmp.configure({ intercept: true, timeout: 5000 });
    const s = new env.window.XMLHttpRequest();
    s.open('GET', '/sync', false);
    s.send();
    assert.strictEqual(env.sent.filter((r) => r.url === '/sync').length, 1, 'sync XHR is never paused');
    const a = new env.window.XMLHttpRequest();
    a.open('GET', '/async', true);
    a.send();
    assert.strictEqual(env.sent.filter((r) => r.url === '/async').length, 0, 'async XHR is paused');
    env.window.__nmp.resolve(env.posted.filter((m) => m.type === 'intercept').pop().id, { action: 'forward' });
    await tick();
    assert.strictEqual(env.sent.filter((r) => r.url === '/async').length, 1);
  }

  // 8. Non-text bodies are reported as a note and cannot be edited.
  {
    const env = makeEnv();
    vm.runInContext(script, env.ctx);
    class FormData {}
    await env.window.fetch('/upload', { method: 'POST', body: new FormData() });
    const req = env.posted.find((m) => m.type === 'request');
    assert.strictEqual(req.body, null);
    assert.ok(req.bodyNote.includes('FormData'));
    assert.strictEqual(req.bodyText, false);
  }

  console.log('instrumentation script: all behavioural checks passed');
})().catch((e) => {
  console.error(e);
  process.exit(1);
});
