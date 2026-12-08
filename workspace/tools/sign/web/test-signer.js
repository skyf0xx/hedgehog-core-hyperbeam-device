'use strict';
// A stand-in for window.gleam, loaded only with ?test-signer=1. A throwaway
// RSA-4096 key made in this page signs ANS-104 items the way the Gleam
// wallet does: same input rules, same bytes out, an ArrayBuffer per item.
// It is a port of the wallet's packages/core/src/arweave/data-item.ts
// (buildUnsignedDataItem, dataItemSignatureData, applyDataItemSignature),
// packages/core/src/arweave/rsa-pss.ts (RSA-PSS, SHA-256, 32-byte salt) and
// the input checks in packages/runtime/src/handlers/provider-params.ts.
(function () {
  const SIG_TYPE = 1, SIG_LEN = 512, OWNER_LEN = 512, TARGET_LEN = 32, ANCHOR_LEN = 32;
  const MAX_TAG_BYTES = 4096;
  const REQUEST_BYTES_LIMIT = 2 * 1024 * 1024;   // provider-params.ts:135
  const PENDING_BYTES_PER_ORIGIN = 2 * 1024 * 1024; // pending-codec.ts:84
  const enc = new TextEncoder();

  const concat = (...parts) => {
    const out = new Uint8Array(parts.reduce((n, p) => n + p.byteLength, 0));
    let o = 0;
    for (const p of parts) { out.set(p, o); o += p.byteLength; }
    return out;
  };
  const le = (value, width) => {
    const out = new Uint8Array(width);
    let r = value;
    for (let i = 0; i < width; i++) { out[i] = r % 256; r = Math.floor(r / 256); }
    return out;
  };
  const avroLong = (value) => {
    let z = value * 2; const out = [];
    do { let b = z % 128; z = Math.floor(z / 128); if (z > 0) b |= 128; out.push(b); } while (z > 0);
    return out;
  };
  const b64urlToBytes = (s) => {
    const std = s.replace(/-/g, '+').replace(/_/g, '/');
    const bin = atob(std + '='.repeat((4 - (std.length % 4)) % 4));
    return Uint8Array.from(bin, (c) => c.charCodeAt(0));
  };
  const bytesToB64url = (b) => {
    let bin = ''; for (const x of b) bin += String.fromCharCode(x);
    return btoa(bin).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  };
  const isArweaveId = (s) => /^[A-Za-z0-9_-]{43}$/.test(s);
  const sha = async (algo, data) => new Uint8Array(await crypto.subtle.digest(algo, data));

  function encodeTags(tags) {
    if (tags.length === 0) return new Uint8Array();
    const parts = [Uint8Array.from(avroLong(tags.length))];
    let size = parts[0].byteLength + 1;
    for (const { name, value } of tags) {
      for (const f of [enc.encode(name), enc.encode(value)]) {
        const prefix = Uint8Array.from(avroLong(f.byteLength));
        size += prefix.byteLength + f.byteLength;
        if (size > MAX_TAG_BYTES) throw new Error(`Data item tags encode to over ANS-104's ${MAX_TAG_BYTES}-byte limit.`);
        parts.push(prefix, f);
      }
    }
    parts.push(Uint8Array.from(avroLong(0)));
    return concat(...parts);
  }

  function buildUnsigned(ownerBytes, { data, tags, target, anchor }) {
    const t = target ? b64urlToBytes(target) : null;
    if (t && t.byteLength !== TARGET_LEN) throw new Error('Data item target must be a 32-byte Arweave id');
    const a = anchor ? enc.encode(anchor) : null;
    if (a && a.byteLength !== ANCHOR_LEN) throw new Error(`Data item anchor must be ${ANCHOR_LEN} bytes, got ${a.byteLength}.`);
    const tagBytes = encodeTags(tags);
    return concat(
      le(SIG_TYPE, 2), new Uint8Array(SIG_LEN), ownerBytes,
      t ? concat(Uint8Array.of(1), t) : Uint8Array.of(0),
      a ? concat(Uint8Array.of(1), a) : Uint8Array.of(0),
      le(tags.length, 8), le(tagBytes.byteLength, 8), tagBytes, data);
  }

  async function deepHash(chunks) {
    let acc = await sha('SHA-384', enc.encode(`list${chunks.length}`));
    for (const c of chunks) {
      const h = await sha('SHA-384', concat(await sha('SHA-384', enc.encode(`blob${c.byteLength}`)), await sha('SHA-384', c)));
      acc = await sha('SHA-384', concat(acc, h));
    }
    return acc;
  }

  // The deep hash of an unsigned item, recomputed from its own bytes.
  async function signatureData(raw) {
    const ownerOff = 2 + SIG_LEN;
    const owner = raw.slice(ownerOff, ownerOff + OWNER_LEN);
    let p = ownerOff + OWNER_LEN;
    const take = (len) => { const f = raw[p]; p += 1; if (f === 0) return new Uint8Array(); const v = raw.slice(p, p + len); p += len; return v; };
    const target = take(TARGET_LEN);
    const anchor = take(ANCHOR_LEN);
    let tagLen = 0; for (let i = 7; i >= 0; i--) tagLen = tagLen * 256 + raw[p + 8 + i];
    const tags = raw.slice(p + 16, p + 16 + tagLen);
    const data = raw.slice(p + 16 + tagLen);
    return deepHash([enc.encode('dataitem'), enc.encode('1'), enc.encode(String(SIG_TYPE)), owner, target, anchor, tags, data]);
  }

  // provider-params.ts readDataItem: what the wallet accepts from the page.
  function readItem(value, spend) {
    if (value === null || typeof value !== 'object' || Array.isArray(value)) throw new Error('batchSignDataItem requires a data item object.');
    if (value.data === undefined || value.data === null) throw new Error('batchSignDataItem: the data item needs data.');
    let data;
    if (typeof value.data === 'string') { spend(value.data.length); data = enc.encode(value.data); }
    else if (ArrayBuffer.isView(value.data)) { data = new Uint8Array(value.data.buffer, value.data.byteOffset, value.data.byteLength).slice(); spend(data.byteLength); }
    else if (value.data instanceof ArrayBuffer) { data = new Uint8Array(value.data).slice(); spend(data.byteLength); }
    else throw new Error('"data" must be an ArrayBuffer or Uint8Array.');
    const rawTags = value.tags == null ? [] : value.tags;
    if (!Array.isArray(rawTags)) throw new Error('data item tags must be an array.');
    spend(rawTags.length);
    const tags = rawTags.map((t) => {
      const { name, value: v } = t || {};
      if (typeof name !== 'string' || typeof v !== 'string') throw new Error('every tag needs a string name and value.');
      spend(name.length + v.length);
      return { name, value: v };
    });
    if (value.target !== undefined && value.target !== '' && !isArweaveId(value.target)) throw new Error('data item target must be an Arweave address.');
    if (value.anchor !== undefined && value.anchor !== '' && enc.encode(value.anchor).byteLength !== ANCHOR_LEN) throw new Error(`data item anchor must be ${ANCHOR_LEN} bytes.`);
    return { data, tags, target: value.target || undefined, anchor: value.anchor || undefined };
  }

  const b64len = (n) => Math.ceil(n / 3) * 4;
  // approval.ts:289: the stored request (first item's data twice: payload and items).
  function storedEstimate(items) {
    const first = items[0];
    let n = b64len(first.data.byteLength);
    for (const it of items) {
      n += b64len(it.data.byteLength) + 64;
      for (const t of it.tags) n += t.name.length + t.value.length + 96;
    }
    return n;
  }

  window.makeTestWallet = async function () {
    const t0 = performance.now();
    const keys = await crypto.subtle.generateKey(
      { name: 'RSA-PSS', modulusLength: 4096, publicExponent: Uint8Array.of(1, 0, 1), hash: 'SHA-256' }, true, ['sign', 'verify']);
    const jwk = await crypto.subtle.exportKey('jwk', keys.publicKey);
    const owner = b64urlToBytes(jwk.n);
    if (owner.byteLength !== OWNER_LEN) throw new Error('test key is not 4096 bits');
    console.log('test signer key generated in', Math.round(performance.now() - t0), 'ms');
    let connected = false;

    async function signOne(item) {
      const unsigned = buildUnsigned(owner, item);
      const msg = await signatureData(unsigned);
      const sig = new Uint8Array(await crypto.subtle.sign({ name: 'RSA-PSS', saltLength: 32 }, keys.privateKey, msg));
      const raw = new Uint8Array(unsigned); raw.set(sig, 2);
      return raw.buffer; // ArrayBuffer, as the wallet resolves (provider.ts:221)
    }
    function budget() {
      let used = 0;
      return (n) => { used += n; if (used > REQUEST_BYTES_LIMIT) throw new Error('Gleam refused this request because it is too large to hold for approval.'); };
    }
    function need() { if (!connected) throw new Error('not connected: call connect() first'); }

    return {
      walletName: 'TestSigner (throwaway key, not Gleam)',
      walletVersion: '0',
      async connect(permissions) { connected = true; return undefined; },
      async batchSignDataItem(dataItems) {
        need();
        if (!Array.isArray(dataItems) || dataItems.length === 0) throw new Error('batchSignDataItem requires a non-empty array of data items.');
        const spend = budget(); spend(dataItems.length);
        const items = dataItems.map((d) => readItem(d, spend));
        if (storedEstimate(items) > PENDING_BYTES_PER_ORIGIN) throw new Error('Gleam refused this request because it is too large to hold for approval.');
        const out = [];
        for (const it of items) out.push(await signOne(it));
        return out;
      },
      async signDataItem(dataItem) {
        need();
        const it = readItem(dataItem, budget());
        return signOne(it);
      },
    };
  };
})();
