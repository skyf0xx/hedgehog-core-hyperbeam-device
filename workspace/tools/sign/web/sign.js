'use strict';
// Signing page. Plain JS, no build step. Talks to the local server (same
// origin) and to the wallet through window.gleam, or, with ?test-signer=1, to
// a throwaway-key stand-in that returns the same shapes (test-signer.js).
const $ = (id) => document.getElementById(id);
const TEST = new URLSearchParams(location.search).get('test-signer') === '1';
let PUBLIC_BUNDLER = false;
const APP_INFO = { name: 'HyperBEAM device release' };
// Minimum grant for signing data items (method-permissions.ts: signDataItem
// and batchSignDataItem need SIGN_TRANSACTION only). The signer address is
// read from the signed items, so ACCESS_ADDRESS is not requested.
const PERMISSIONS = ['SIGN_TRANSACTION'];

const diag = {
  startedAt: new Date().toISOString(),
  origin: location.origin,
  userAgent: navigator.userAgent,
  testSigner: TEST,
  wallet: null,
  steps: [],
  errors: [],
};

function log(msg, cls) {
  const line = `${new Date().toISOString().slice(11, 23)} ${msg}`;
  diag.steps.push(line);
  const d = document.createElement('div');
  if (cls) d.className = cls;
  d.textContent = line;
  $('log').appendChild(d);
  // Best effort: the server keeps the page's log next to its own.
  fetch('/api/log', { method: 'POST', headers: { 'content-type': 'application/json' },
    body: JSON.stringify({ msg }) }).catch(() => {});
}
function fail(where, err) {
  const rec = { where, name: err && err.name, message: String(err && err.message || err),
                code: err && err.code, stack: err && err.stack };
  diag.errors.push(rec);
  log(`FAILED at ${where}: ${rec.message}`, 'err');
  banner('bad', `Failed at: ${where}. ${rec.message} Use "Copy diagnostics" and report it.`);
}
function banner(kind, text) {
  const el = $('walletStatus');
  el.className = `banner ${kind}`;
  el.textContent = text;
}

// ---- base64 -------------------------------------------------------------
function b64ToBytes(s) {
  const bin = atob(s);
  const out = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) out[i] = bin.charCodeAt(i);
  return out;
}
function bytesToB64(bytes) {
  let bin = '';
  for (let i = 0; i < bytes.length; i += 0x8000) {
    bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
  }
  return btoa(bin);
}
// The wallet returns an ArrayBuffer per item (provider.ts:221); accept the
// other binary shapes too and report what arrived if it is none of them.
function toBytes(x, where) {
  if (x instanceof ArrayBuffer) return new Uint8Array(x);
  if (ArrayBuffer.isView(x)) return new Uint8Array(x.buffer, x.byteOffset, x.byteLength);
  if (Array.isArray(x) && x.every((n) => typeof n === 'number')) return Uint8Array.from(x);
  throw new Error(`${where}: the wallet returned ${Object.prototype.toString.call(x)}, expected ArrayBuffer`);
}

// ---- wallet -------------------------------------------------------------
async function findWallet() {
  if (TEST) {
    await new Promise((resolve, reject) => {
      const s = document.createElement('script');
      s.src = '/test-signer.js';
      s.onload = resolve;
      s.onerror = () => reject(new Error('could not load test-signer.js'));
      document.head.appendChild(s);
    });
    $('testBanner').hidden = false;
    return await window.makeTestWallet();
  }
  if (window.gleam) return window.gleam;
  // The provider is injected at document_start; give a slow page a moment.
  const got = await new Promise((resolve) => {
    const t = setTimeout(() => resolve(window.gleam || null), 2500);
    window.addEventListener('gleamWalletLoaded', () => { clearTimeout(t); resolve(window.gleam || null); }, { once: true });
  });
  return got;
}

function walletMissingMessage() {
  return 'window.gleam was not found on ' + location.origin + '. Check: (1) the Gleam extension is installed ' +
    'and enabled in THIS browser profile; (2) the extension is allowed to run on this site ' +
    '(chrome://extensions > Gleam > Site access: on all sites, or add http://localhost); (3) reload this page ' +
    'after changing either; (4) open the page at http://localhost:8780 (not another host name). ' +
    'To rehearse without the wallet, open ' + location.origin + '/?test-signer=1.';
}

// ---- server -------------------------------------------------------------
async function api(path, body) {
  const res = await fetch(path, body === undefined ? {} : {
    method: 'POST', headers: { 'content-type': 'application/json' }, body: JSON.stringify(body) });
  let json = null;
  try { json = await res.json(); } catch (e) { /* not JSON */ }
  return { status: res.status, ok: res.ok, json };
}

function toWalletItem(item) {
  const out = { data: b64ToBytes(item.data), tags: item.tags };
  if (item.target) out.target = item.target;
  if (item.anchor) out.anchor = item.anchor;
  return out;
}

function showPlan(wave, batchNo, batches, items) {
  const rows = items.map((it) =>
    `<tr><td>${esc(it.kind)}</td><td>${esc(it.device)}</td><td>${it.size} B</td>` +
    `<td>${it.tags.map((t) => esc(t.name) + '=' + esc(t.value)).join('<br>')}</td></tr>`).join('');
  $('plan').innerHTML = `<h2>Wave ${wave}, batch ${batchNo + 1} of ${batches}</h2>` +
    `<p>The wallet should list ${items.length} item(s). Compare sizes and tags.</p>` +
    `<table><tr><th>kind</th><th>device</th><th>data</th><th>tags</th></tr>${rows}</table>`;
}
function esc(s) { return String(s).replace(/[&<>"]/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' }[c])); }

async function signBatch(wallet, items) {
  const input = items.map(toWalletItem);
  if (typeof wallet.batchSignDataItem === 'function') {
    log(`batchSignDataItem(${input.length} items)`);
    const res = await wallet.batchSignDataItem(input);
    if (!Array.isArray(res)) throw new Error('batchSignDataItem returned ' + Object.prototype.toString.call(res) + ', expected an array');
    if (res.length !== input.length) throw new Error(`batchSignDataItem returned ${res.length} items for ${input.length}`);
    return res.map((r, i) => toBytes(r, `item ${i}`));
  }
  log('batchSignDataItem missing; signing one item at a time (one approval each)');
  const out = [];
  for (const it of input) out.push(toBytes(await wallet.signDataItem(it), 'signDataItem'));
  return out;
}

async function run() {
  $('go').disabled = true;
  let wallet;
  try {
    wallet = await findWallet();
    if (!wallet) { banner('bad', walletMissingMessage()); log('window.gleam missing', 'err'); return; }
    diag.wallet = { walletName: wallet.walletName, walletVersion: wallet.walletVersion };
    log(`wallet: ${wallet.walletName} ${wallet.walletVersion || ''}`);
    log(`connect(${JSON.stringify(PERMISSIONS)})`);
    await wallet.connect(PERMISSIONS, APP_INFO);
    log('connected');
  } catch (e) { fail('connect', e); $('go').disabled = false; return; }

  const signer = new Set();
  for (const wave of [1, 2]) {
    let w;
    try {
      w = await api(`/api/wave/${wave}`);
      if (!w.ok) throw new Error(`GET /api/wave/${wave}: ${w.status} ${JSON.stringify(w.json)}`);
    } catch (e) { fail(`fetch wave ${wave}`, e); $('go').disabled = false; return; }
    const batches = w.json.batches;
    log(`wave ${wave}: ${batches.length} batch(es), ${batches.reduce((n, b) => n + b.items.length, 0)} item(s)`);
    for (let b = 0; b < batches.length; b++) {
      const items = batches[b].items;
      showPlan(wave, b, batches.length, items);
      let signed;
      try {
        signed = await signBatch(wallet, items);
        log(`signed ${signed.length} item(s), ${signed.reduce((n, s) => n + s.length, 0)} bytes`);
      } catch (e) { fail(`sign wave ${wave} batch ${b}`, e); $('go').disabled = false; return; }
      let r;
      try {
        r = await api(`/api/wave/${wave}/batch/${b}`, { items: signed.map(bytesToB64) });
      } catch (e) { fail(`post wave ${wave} batch ${b}`, e); $('go').disabled = false; return; }
      if (!r.ok) {
        const why = r.json && r.json.reasons ? r.json.reasons : JSON.stringify(r.json);
        fail(`server check wave ${wave} batch ${b}`, new Error(`${r.status}: ${why}`));
        $('go').disabled = false;
        return;
      }
      signer.add(r.json.signer);
      for (const i of r.json.ids) log(`verified ${i.label} -> ${i.id}`);
      if (wave === 2 && r.json.wave_done && r.json.result) { finish(r.json.result, [...signer][0]); return; }
    }
  }
  banner('bad', 'Finished both waves without a result. Copy diagnostics.');
}

function finish(result, signer) {
  banner('ok', `Release signed and uploaded. Signer ${signer}.`);
  $('plan').innerHTML = '';
  const rows = [];
  for (const [d, id] of Object.entries(result.specs)) rows.push(['specification', d, id]);
  for (const [d, id] of Object.entries(result.impls)) rows.push(['implementation (pin this)', d, id]);
  for (const r of result.recipes) rows.push(['recipe', r.label, r.id]);
  $('result').innerHTML = '<h2>Result</h2><table>' +
    rows.map((r) => `<tr><td>${esc(r[0])}</td><td>${esc(r[1])}</td><td><code>${esc(r[2])}</code></td></tr>`).join('') +
    '</table><p>Next, on the host: <code>tools/sign/run.sh pin &lt;device&gt;</code></p>';
  log('done');
}

$('copyDiag').onclick = async () => {
  let state = null;
  try { state = (await api('/api/state')).json; } catch (e) { /* ignore */ }
  const text = JSON.stringify({ diag, serverState: state }, null, 2);
  try { await navigator.clipboard.writeText(text); log('diagnostics copied'); }
  catch (e) { $('result').innerHTML = '<h2>Diagnostics</h2><pre>' + esc(text) + '</pre>'; }
};

(async () => {
  let state = {};
  try { state = (await api('/api/state')).json || {}; } catch (e) { /* shown by the checks below */ }
  PUBLIC_BUNDLER = state.public === true;
  $('bundler').textContent = state.bundler
    ? state.bundler + (PUBLIC_BUNDLER ? ' (PUBLIC BUNDLER)' : ' (local container)') : 'unknown';
  if (TEST && PUBLIC_BUNDLER) {
    banner('bad', 'The test signer never uploads to a public bundler. Open this page without ?test-signer=1 and sign with the wallet.');
    return;
  }
  if (TEST) { banner('info', 'Test signer mode: the page makes a throwaway RSA-4096 key when you click.'); $('go').disabled = false; return; }
  const w = await findWallet();
  if (w) {
    banner('ok', `Found ${w.walletName} ${w.walletVersion || ''} at ${location.origin}.`);
    $('go').disabled = false;
  } else {
    banner('bad', walletMissingMessage());
    $('go').disabled = false; // the click re-checks, in case the wallet appears late
  }
})();
$('go').onclick = run;
if (TEST) window.__run = run;
