// `target <docker-node|lapee|andee|snp>`: targets/<target>.json, the node
// config that pins this workspace's devices by implementation ID, written in
// the syntax that target's kernel accepts, and targets/<target>.md, how to
// apply it and read the measurement. The IDs come from targets/pins.json,
// which tools/sign writes.
import { mkdir, readFile, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { TARGETS, WORKSPACE, exists, listDevices, parseFlags, template, deviceRef } from './lib.mjs';

// `ao-types` of a store entry: the kernel at the head of the HyperBEAM repo
// reads `atom=("store-module")`; the kernel inside the released LapEE and
// SNP images reads the older `store-module="atom"`. With the wrong one the
// whole config is dropped silently.
const STORE_TYPES = {
  'docker-node': 'atom=("store-module")',
  lapee: 'store-module="atom"',
  snp: 'store-module="atom"',
};

export function storeEntries(target, readThrough) {
  const types = STORE_TYPES[target];
  const entry = (module, name, extra = {}) => ({
    'store-module': module,
    name,
    ...extra,
    'ao-types': types,
  });
  return [
    entry('hb_store_lmdb', 'cache-mainnet/lmdb'),
    entry('hb_store_fs', 'cache-mainnet/fs'),
    entry('hb_store_remote_node', 'read-through', { node: readThrough }),
  ];
}

export async function generateTarget(args) {
  const { flags, positional } = parseFlags(args, {
    'read-through': 'string',
    'require-pins': 'boolean',
  });
  const [target] = positional;
  if (!TARGETS.includes(target ?? '')) {
    throw new Error(`target must be one of ${TARGETS.join(', ')}`);
  }
  const devices = await listDevices();
  const pinsPath = join(WORKSPACE, 'targets', 'pins.json');
  let impls = {};
  let localOnly = [];
  if (await exists(pinsPath)) {
    const file = JSON.parse(await readFile(pinsPath, 'utf8'));
    impls = file['trusted-devices'] ?? {};
    localOnly = Object.entries(file.release ?? {})
      .filter(([, r]) => r.local)
      .map(([ref]) => ref);
  } else if (flags['require-pins']) {
    throw new Error('targets/pins.json is missing: sign a release with tools/sign first');
  }

  const pins = {};
  for (const name of devices) {
    const ref = deviceRef(name);
    if (impls[ref]) pins[ref] = impls[ref];
  }
  for (const ref of Object.keys(impls)) {
    if (!devices.some((d) => deviceRef(d) === ref)) {
      throw new Error(`targets/pins.json pins ${ref}, which is not a device under devices/`);
    }
  }
  if (flags['require-pins'] && Object.keys(pins).length !== devices.length) {
    throw new Error('targets/pins.json does not pin every device');
  }

  const config = { 'trusted-devices': pins };
  if (flags['read-through']) {
    if (target === 'andee') {
      throw new Error('AndEE strips `store` from an operator overlay: use the pin alone');
    }
    config.store = storeEntries(target, flags['read-through']);
  }

  const dir = join(WORKSPACE, 'targets');
  await mkdir(dir, { recursive: true });
  await writeFile(join(dir, `${target}.json`), `${JSON.stringify(config, null, 2)}\n`);
  await writeFile(join(dir, `${target}.md`), await template(`targets/${target}.md`, {}));
  if (localOnly.length) {
    console.warn(
      `warning: ${localOnly.join(', ')} signed against a local bundler: rehearsal IDs, not on Arweave`,
    );
  }
  const n = Object.keys(pins).length;
  console.log(
    `targets/${target}.json: ${n} pin(s)` +
      (n === 0 ? ' (no targets/pins.json yet: sign a release, then rerun)' : ''),
  );
}
