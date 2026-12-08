#!/usr/bin/env node
// Write a throwaway Arweave-format RSA key (JWK) to the path in argv[2].
// For rehearsals and node checks only; a release is signed with a wallet.
import { generateKeyPairSync } from 'node:crypto';
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname } from 'node:path';

const path = process.argv[2];
if (!path) {
  console.error('usage: node tools/throwaway-key.mjs <path>');
  process.exit(2);
}
const { privateKey } = generateKeyPairSync('rsa', { modulusLength: 4096, publicExponent: 65537 });
mkdirSync(dirname(path), { recursive: true });
writeFileSync(path, JSON.stringify(privateKey.export({ format: 'jwk' })), { mode: 0o600 });
