// `new-device <name> --pattern <pattern>`: a rebar3 device project under
// devices/<name>/ — the Forge template, rebar.config pinned from hb.pins, a
// handler stub for the pattern (a -spec per handler, direct tests and an
// hb_ao:resolve test) and one recipe stub per key.
import { spawnSync } from 'node:child_process';
import { mkdir, readFile, readdir, writeFile } from 'node:fs/promises';
import { join } from 'node:path';
import {
  PATTERNS,
  WORKSPACE,
  deviceRef,
  exists,
  parseFlags,
  readPins,
  render,
  template,
} from './lib.mjs';

const NAME = /^[a-z][a-z0-9]*(_[a-z0-9]+)*$/;

// What each pattern's stub exposes, for the device README.
const KEYS = {
  direct: 'exported keys `echo` and `reverse`',
  default: 'exported key `status` and a catch-all `default` handler',
  router: 'a `handler` that routes every key (`status`, `echo`)',
  execution: 'the four stack keys `init`, `normalize`, `snapshot`, `compute`',
};

export async function newDevice(args) {
  const { flags, positional } = parseFlags(args, { pattern: 'string' });
  const [name] = positional;
  const pattern = flags.pattern ?? 'direct';
  if (!name) throw new Error('missing device name');
  if (!NAME.test(name)) {
    throw new Error(`"${name}" is not a snake_case Erlang name (a-z, 0-9, single underscores)`);
  }
  if (!PATTERNS.includes(pattern)) {
    throw new Error(`unknown pattern "${pattern}" (one of ${PATTERNS.join(', ')})`);
  }
  const pins = await readPins();
  const dir = join(WORKSPACE, 'devices', name);
  if (await exists(dir)) throw new Error(`devices/${name} already exists`);
  await mkdir(join(WORKSPACE, 'devices'), { recursive: true });

  const hbx = process.env.HBX ?? join(WORKSPACE, 'bin', 'hbx');
  const run = spawnSync(hbx, ['-C', 'devices', 'rebar3', 'new', 'device', `name=${name}`], {
    cwd: WORKSPACE,
    stdio: ['ignore', 'pipe', 'inherit'],
  });
  if (run.status !== 0) throw new Error('`rebar3 new device` failed');
  if (!(await exists(join(dir, 'rebar.config')))) {
    throw new Error(`rebar3 new device did not create devices/${name}`);
  }

  await pinRebarConfig(join(dir, 'rebar.config'), pins.HB_REF);

  const vars = { module: name, device: deviceRef(name), pattern };
  await writeFile(join(dir, 'src', `dev_${name}.erl`), await template(`${pattern}/dev.erl`, vars));

  const recipesDir = join(dir, 'recipes');
  await mkdir(recipesDir, { recursive: true });
  const stubs = (await readdir(join(WORKSPACE, 'tools/generators/templates', pattern, 'recipes'))).sort();
  for (const file of stubs) {
    await writeFile(join(recipesDir, file), await template(`${pattern}/recipes/${file}`, vars));
  }

  await writeFile(join(dir, 'README.md'), deviceReadme(name, pattern, vars.device));
  console.log(`devices/${name}: ${pattern} device ${vars.device}, ${stubs.length} recipe stubs`);
}

// Every HyperBEAM git reference in rebar.config (the hb dependency and the
// Forge plugin) points at HB_REF.
export async function pinRebarConfig(path, ref) {
  const text = await readFile(path, 'utf8');
  const pinned = text.replace(
    /(permaweb\/hyperbeam\.git",\s*)\{(?:branch|ref|tag), "[^"]*"\}/g,
    `$1{ref, "${ref}"}`,
  );
  const count = (pinned.match(new RegExp(`\\{ref, "${ref}"\\}`, 'g')) ?? []).length;
  if (count < 2) throw new Error('rebar.config: expected the hb dependency and the Forge plugin');
  await writeFile(path, pinned);
}

function deviceReadme(name, pattern, device) {
  return render(
    `# {{name}}

HyperBEAM device \`{{device}}\` ({{pattern}} pattern: {{keys}}).

Run every command from the workspace root; \`bin/hbx\` runs it in the dev
container.

\`\`\`sh
bin/hbx -C devices/{{name}} rebar3 compile
bin/hbx -C devices/{{name}} sh -c 'HB_PORT=0 rebar3 device test'
bin/hbx -C devices/{{name}} sh -c 'rebar3 device package && rebar3 device verify'
tools/recipes.sh {{name}}
tools/rehearse.sh {{name}}
\`\`\`

\`recipes/*.md\` document the device and double as smoke tests: the \`http\`
blocks run against a local node, and a \`text\` block after one is the
expected body.
`,
    { name, device, pattern, keys: KEYS[pattern] },
  );
}
