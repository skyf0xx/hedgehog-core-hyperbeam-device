// `node`: the minimal-release files under node/ — Dockerfile, config.json,
// start.sh. Every device under devices/ is copied into the kernel's preloaded
// devices and kept by the Dockerfile's keep-list.
import { chmod, mkdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import { WORKSPACE, listDevices, readPins, template } from './lib.mjs';

// The core devices a minimal node needs. Verified on a release build: the
// Forge build seeds message, structured, httpsig, hmac, did and did-ar (the
// build fails without them); cookie answers every reply (a node without it
// logs device_not_loadable per request); rate-limit is the one request hook
// config.json keeps.
export const CORE_KEEP = [
  'dev_message',
  'dev_hmac',
  'dev_did',
  'dev_did_ar',
  'dev_httpsig',
  'dev_structured',
  'dev_flat',
  'dev_json',
  'dev_ans104',
  'dev_tx',
  'dev_meta',
  'dev_name',
  'dev_cookie',
  'dev_rate_limit',
];

export async function generateNode(args) {
  if (args.length) throw new Error('node takes no arguments');
  const devices = await listDevices();
  if (!devices.length) throw new Error('no device under devices/: run new-device first');
  const pins = await readPins();

  const vars = {
    hb_ref: pins.HB_REF,
    keep: [...CORE_KEEP, ...devices.map((d) => `dev_${d}`)].join(' '),
    copies: devices
      .map((d) => `COPY devices/${d}/src/ /hb/src/preloaded/${d}/`)
      .join('\n'),
  };
  const dir = join(WORKSPACE, 'node');
  await mkdir(dir, { recursive: true });
  await writeFile(join(dir, 'Dockerfile'), await template('node/Dockerfile', vars));
  await writeFile(join(dir, 'config.json'), await template('node/config.json', {}));
  await writeFile(join(dir, 'start.sh'), await template('node/start.sh', {}));
  await chmod(join(dir, 'start.sh'), 0o755);
  await writeFile(join(dir, 'Dockerfile.dockerignore'), await template('node/dockerignore', {}));
  console.log(`node/: minimal release with ${devices.length} device(s): ${devices.join(', ')}`);
}
