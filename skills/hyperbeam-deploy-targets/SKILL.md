---
name: hyperbeam-deploy-targets
description: Use on the hyperbeam-device core when building the `node` or `targets` layer, publishing a device, signing a release with the Gleam wallet, or advising a user where a device can run (plain node, LapEE laptop, Android/AndEE, SEV-SNP TEE) and what each proves to a caller. Covers the trust ladder, pin vs signer trust, the minimal node release, per-target pin configs, measurement reads, and what is unproven.
---

# HyperBEAM deploy targets

A device has no server of its own: a node serves it. This core ships two
routes.

| Target | How the device gets there | What a caller can verify |
|---|---|---|
| **Plain node** (Docker anywhere: laptop, VPS, Railway) | Built into a minimal release (`node/`) | The node's signature only. Callers trust the operator. |
| **LapEE** (laptop appliance) | Official PermawebOS image; the device loads remotely, pinned by impl ID in the measured config | TPM-measured boot, PCR 15 bound to the config (so to the pin) |
| **AndEE** (Android) | Same, via the app's config import | Android Verified Boot, Keystore/StrongBox attestation |
| **SNP TEE** (AMD SEV-SNP VM) | Same, via the ESP `config.json` | SNP attestation report: encrypted, integrity-protected memory |

Start on the plain node. Move up the ladder when callers need proof that
the node runs the device unmodified, for example when it holds keys or
moves value. PermawebOS is an unaudited alpha.

## v0.1 limit

This core proves, on localhost: the device loop, the minimal node, and a
stock kernel at the PermawebOS HyperBEAM commit loading the device by
pin. Live loading on LapEE, AndEE and SNP images is unproven: no released
image loaded a pinned device when this core was written, and it needs a
real Arweave publish. Take those steps with judgment, log what you learn
with `hedgehog friction add`, and expect `hyperbeam-update` to tighten
this section as images are released.

## The plain node (`node` layer)

`node/` holds a generated minimal release: HyperBEAM's kernel, the core
devices it needs to speak HTTP, and every device in `devices/`. Every
other built-in device is removed, so less code answers requests. A
removed device returns 404, and `node-check` proves it.

- The keep-list is the generator's; add a core device to it only when a
  device of yours calls it, and say which.
- `config.json` sets `on` (the request hooks). It replaces the defaults
  whole, so it restates every hook the node needs.
- `config.json` is public. Never put secrets in it. The node key comes
  from the environment (`HB_KEY_JSON`) at start, never the image.
- `HB_MODE=prod`; start command `bin/hb foreground`.

For a host, tell the user what to look for rather than choosing for them:
a container host with a persistent volume (for `cache-mainnet`), a public
HTTPS domain, at least 1 GB of memory, and a secret store for the node
key.

## Trust: pin, never signer-only

A node loads a device it does not carry when its config says so:

- **`trusted-devices`**: `{ "<name>@<v>": "<impl ID>" }`. Pins one exact
  signed implementation. This core's default.
- **`trusted-device-signers`**: accepts any implementation a listed
  address signs. Weaker, since anything that key signs runs. It also
  needs a GraphQL gateway, so it cannot be rehearsed offline.

A pin's name is a free label: pinning an implementation under another
name loads it under that name. Review every pin's name against the
device it points to. Loading is trusted code execution, not a sandbox.
Read a node's pins with:

```bash
curl -H 'accept: application/json' "$NODE/~meta@1.0/info/trusted-devices"
```

## Signing and publishing

Release signing uses the Gleam wallet (`window.gleam`), never a keyfile.
`tools/sign/` (see the workspace `README.md`) builds the unsigned spec,
implementation and recipe items, opens a local page that asks Gleam to
sign them, checks each signed item with HyperBEAM, uploads, and writes
the impl IDs to `targets/pins.json`. The user approves in Gleam:

1. the connection;
2. the spec;
3. the implementation and recipes, which name the spec's ID.

- The local bundler is the default. Uploading to a real bundler is an
  explicit flag and the user's decision; it costs AR or credit.
- Every signing gives new IDs. Pins come from the IDs the publish wrote,
  never from a rehearsal.
- One item is at most about 750 KiB (the wallet's storage). A larger
  implementation archive is a friction entry, not a workaround.

## Per-target configs (`targets` layer)

`target <name>` writes each target's config from `targets/pins.json`, in
the syntax that target's kernel accepts, and `targets-check` runs each
through that kernel's own validator. Measurement reads:

| Target | Read |
|---|---|
| LapEE | `~measurement@1.0/boot`, `~measurement@1.0/fresh?nonce=<base64url>`, `~tpm@2.0a/info` |
| AndEE | `~measurement@1.0` (`~andee@1.0` engine) |
| SNP | `~measurement@1.0` (`~snp@1.0` engine) |

What the user needs for real, beyond this core:

- **LapEE:** an x86_64 laptop with TPM 2.0 and firmware that supports
  Secure Boot setup mode; a USB drive. The image is written with the
  PermawebOS tools, and the config is applied before writing.
- **AndEE:** an Android phone the PermawebOS app supports. The config is
  imported in the app.
- **SNP:** a host or cloud VM with AMD SEV-SNP.

PermawebOS's operator guides are the reference for those steps:
`https://permawebos.arweave.net/AGENTS.md` and
`https://permawebos.arweave.net/llm.txt`.
