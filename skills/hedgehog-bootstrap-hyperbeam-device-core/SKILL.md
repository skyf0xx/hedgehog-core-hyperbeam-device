---
name: hedgehog-bootstrap-hyperbeam-device-core
description: Use once, at the start of a new Hedgehog project on the hyperbeam-device core, to land the pre-verified HyperBEAM device workspace and prove its toolchain runs. The `bootstrap` agent's only move on this core; invoked by `planner` after Confirm & Lock.
---

# Hedgehog bootstrap: hyperbeam-device core

Lands this package's `workspace/` (the dev container, `bin/hbx`, the pins,
the generators and check tools, `core.yaml`) and proves the toolchain
runs. `devices/` starts empty: devices come from the `new-device`
generator in The Loop. No per-project decisions; the workspace is the
same on every project.

## Steps

1. **Stop if it already ran.** `core.yaml` at the repo root, or a
   `chore: workspace` commit, means the workspace landed. Something wrong
   with it is a Correction Protocol case (`hedgehog-hyperbeam-loop`), not
   a re-copy.
2. **Land the workspace.** `init --hyperbeam-device` already copied it.
   On a project that reached this core through `planner`, run `hedgehog
   core install hyperbeam-device`: it copies `workspace/` and fills this
   core's section into root `CLAUDE.md`.
3. **Confirm Docker.** `docker info` must succeed. Docker is the only
   host requirement beyond the Node that Hedgehog already needs (the
   generators are plain Node). If Docker is missing or not running, stop
   and tell the user to install or start Docker Desktop (or another
   Docker engine).
4. **Build the dev image**: run `bin/hbx rebar3 --version`. The first run
   builds the image and fills the cache volumes, which takes minutes;
   later runs reuse it.
5. **Prove the toolchain.** `node tools/generators/cli.mjs --help`
   lists the generators, and `bin/hbx sh -c 'ls ~/.config/rebar3/templates'`
   shows the Forge device template inside the container. A failure in a
   clean copy is a defect in this package's `workspace/`: stop and report
   exactly what failed. Never patch the project's copy around it.
6. **Raise the signing prerequisite now.** Publishing a release later
   needs the Gleam wallet browser extension with a funded address. Not
   needed until `targets`.
7. **Commit** `chore: workspace` if `git status` shows the landed files.
   On an `init --hyperbeam-device` project they are already in `chore:
   install Hedgehog`, and this step is a no-op.

## Constraints

- Run once per project, as `bootstrap`'s only move.
- Never generate a device or write under `devices/` here.
- Never install Erlang, rebar3 or Rust on the host.
