#!/usr/bin/env node
// Entrypoint for every workspace generator. Dispatches by subcommand:
//   node tools/generators/cli.mjs new-device <name> --pattern direct|default|router|execution
//   node tools/generators/cli.mjs node
//   node tools/generators/cli.mjs target <docker-node|lapee|andee|snp> [--read-through <url>]
// Plain Node, no dependencies. Run from anywhere; paths resolve against the
// workspace root.

const USAGE = `usage:
  node tools/generators/cli.mjs new-device <name> --pattern direct|default|router|execution
  node tools/generators/cli.mjs node
  node tools/generators/cli.mjs target <docker-node|lapee|andee|snp> [--read-through <url>] [--require-pins]`;

const [, , kind, ...args] = process.argv;

try {
  if (kind === '--help' || kind === 'help') {
    console.log(USAGE);
  } else if (kind === 'new-device') {
    const { newDevice } = await import('./new-device.mjs');
    await newDevice(args);
  } else if (kind === 'node') {
    const { generateNode } = await import('./node.mjs');
    await generateNode(args);
  } else if (kind === 'target') {
    const { generateTarget } = await import('./target.mjs');
    await generateTarget(args);
  } else {
    console.error(`unknown generator kind: "${kind ?? ''}"\n${USAGE}`);
    process.exit(2);
  }
} catch (err) {
  console.error(`${kind}: ${err.message}`);
  process.exit(1);
}
