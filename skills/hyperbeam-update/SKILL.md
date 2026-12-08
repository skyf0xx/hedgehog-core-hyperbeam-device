---
name: hyperbeam-update
description: Use on the hyperbeam-device core when the user asks to update HyperBEAM, check for new PermawebOS images, move the pins, or re-check what this core marks unproven. Triggers on "update hyperbeam", "check pins", "new HyperBEAM release", "new PermawebOS image", "is LapEE/AndEE/SNP working yet". Run only with nothing in flight (`hedgehog quiesce` exits 0).
---

# HyperBEAM update

Two jobs: move the pins when upstream moves, and re-probe each step this
core ships as unproven. Run with nothing in flight; a pin move touches
every device.

## 1. Check the pins

`hb.pins` holds two commits:

| Pin | Meaning | Upstream to compare |
|---|---|---|
| `HB_REF` | What devices build and test against | `git ls-remote https://github.com/permaweb/HyperBEAM.git refs/heads/edge` |
| `HB_IMAGE_REF` | What PermawebOS images run; `rehearse` uses it | `HYPERBEAM_VERSION` in `arch/common/linux/buildroot-external/package/hyperbeam/hyperbeam.mk` at the head of `https://github.com/permaweb/os` |

Also list PermawebOS's released images (LapEE, AndEE APK, SNP) and the
HyperBEAM commit each runs, from that repo's releases and
`https://permawebos.arweave.net/llm.txt`.

Report what moved, with the upstream commit dates, then ask the user
before changing anything.

## 2. Move the pins

On the user's go-ahead:

1. Edit `hb.pins`. Move `HB_IMAGE_REF` only to a commit a released image
   runs; `HB_REF` may lead it.
2. Regenerate each device's `rebar.config` from `hb.pins` with the
   generator (see the workspace `README.md`), never by hand.
3. Rebuild the dev image (`bin/hbx` rebuilds when `hb.pins` changes).
4. For every device, run every layer's verify from `core.yaml` in order,
   then the once-layers. `hedgehog core show` prints them.
5. On a failure, log it with `hedgehog friction add` and fix it through
   change-work (`hedgehog intent add`, per `hedgehog-daily`), one device
   at a time. Never weaken a verify to absorb an upstream change.
6. Commit the pin move on its own: `chore: move HyperBEAM pins`.

## 3. Re-probe what is unproven

Each item below is unproven in this core. Probe the ones whose upstream
moved; skip the rest and say so.

| Unproven | Probe | Proven when |
|---|---|---|
| Live load on LapEE | Boot the newest official LapEE image in qemu + swtpm with a pin config pointing at a published device; call it | 200 with the expected body, pin visible in `~measurement@1.0/boot` |
| Live load on AndEE | Newest official APK in an arm64 emulator, config imported; call a published device | 200 with the expected body |
| Live load on SNP | Needs SNP hardware; check the release notes and the config validator only | A release states pinned remote devices load |
| Fetch from real Arweave | A node pinning a device published to Arweave, no local store | 200 |
| Signer trust (`trusted-device-signers`) | A node trusting the signer, no pin, with a GraphQL gateway | The device loads |
| Gleam item size | Sign an implementation over 750 KiB | It signs and verifies |

A probe that needs a real publish, a funded wallet or hardware is the
user's call: describe it and ask. Never upload without explicit consent.

When a probe passes, tell the user, and offer to file an issue on the
Hedgehog repo (`hedgehog-contributing`, `filing-issues`) to update this
core's `hyperbeam-deploy-targets` "v0.1 limit" and this table. The issue
body names `hedgehog-core-hyperbeam-device` as the repo the fix lands
in.
