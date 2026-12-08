// Shared helpers for the generators: workspace paths, hb.pins, templates.
import { readFile, readdir, stat } from 'node:fs/promises';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const HERE = dirname(fileURLToPath(import.meta.url));
export const WORKSPACE = join(HERE, '..', '..');
export const TEMPLATES = join(HERE, 'templates');

export const PATTERNS = ['direct', 'default', 'router', 'execution'];
export const TARGETS = ['docker-node', 'lapee', 'andee', 'snp'];

// hb.pins is KEY=value lines; `#` starts a comment.
export async function readPins() {
  const text = await readFile(join(WORKSPACE, 'hb.pins'), 'utf8');
  const pins = {};
  for (const line of text.split('\n')) {
    const m = line.match(/^([A-Z_]+)=(\S+)\s*$/);
    if (m) pins[m[1]] = m[2];
  }
  for (const key of ['HB_REF', 'HB_IMAGE_REF']) {
    if (!/^[0-9a-f]{40}$/.test(pins[key] ?? '')) {
      throw new Error(`hb.pins: ${key} must be a 40-character commit SHA`);
    }
  }
  return pins;
}

// Replaces every {{key}} in text; an unknown key is an error.
export function render(text, vars) {
  return text.replace(/\{\{(\w+)\}\}/g, (_, key) => {
    if (!(key in vars)) throw new Error(`template variable {{${key}}} has no value`);
    return vars[key];
  });
}

export async function template(path, vars) {
  return render(await readFile(join(TEMPLATES, path), 'utf8'), vars);
}

// snake_case device name -> ref used in URLs: my_device -> my-device@1.0
export const deviceRef = (name) => `${name.replaceAll('_', '-')}@1.0`;

export async function exists(path) {
  try {
    await stat(path);
    return true;
  } catch {
    return false;
  }
}

// Device projects under devices/: a directory with rebar.config and
// src/dev_<name>.erl. Sorted for stable output.
export async function listDevices() {
  const root = join(WORKSPACE, 'devices');
  if (!(await exists(root))) return [];
  const names = [];
  for (const entry of await readdir(root, { withFileTypes: true })) {
    if (!entry.isDirectory()) continue;
    if (await exists(join(root, entry.name, 'rebar.config'))) names.push(entry.name);
  }
  return names.sort();
}

export function parseFlags(args, spec) {
  const flags = {};
  const positional = [];
  for (let i = 0; i < args.length; i++) {
    const arg = args[i];
    if (!arg.startsWith('--')) {
      positional.push(arg);
      continue;
    }
    const key = arg.slice(2);
    if (!(key in spec)) throw new Error(`unknown option --${key}`);
    if (spec[key] === 'boolean') flags[key] = true;
    else {
      const value = args[++i];
      if (value === undefined) throw new Error(`--${key} needs a value`);
      flags[key] = value;
    }
  }
  return { flags, positional };
}
