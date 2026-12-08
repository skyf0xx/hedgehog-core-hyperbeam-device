# HyperBEAM Device Workspace

A HyperBEAM device workspace built with Hedgehog. One device is one rebar3
project under `devices/<name>/`: `my_device` is the module `dev_my_device`,
served by a node at `~my-device@1.0`.

## Prerequisites

Docker. Nothing else runs on the host except Node (the generators) and
POSIX shell: every Erlang command runs in a dev container through
`bin/hbx`, which builds its image on first use.

## Commands

Run from the workspace root. `<name>` is the device's snake_case name.

| Command | Does |
|---|---|
| `node tools/generators/cli.mjs new-device <name> --pattern direct\|default\|router\|execution` | Scaffold `devices/<name>/`, pinned from `hb.pins`. |
| `bin/hbx -C devices/<name> rebar3 compile` | Run any command in the dev container (`-C` sets the directory, `-p <port>` publishes a port). |
| `bin/hbx -C devices/<name> sh -c 'HB_PORT=0 rebar3 device test && rebar3 device package && rebar3 device verify'` | Unit and resolver tests, package, verify. |
| `bin/hbx escript tools/check-spec.escript <name>` | Every key has a `-spec`; the module has a `@doc`. |
| `tools/recipes.sh <name>` | Run the device locally and its recipes against it. |
| `tools/rehearse.sh <name>` | A stock kernel at `HB_IMAGE_REF` loads the device by pin only. |
| `node tools/generators/cli.mjs node` | Write `node/`: a minimal release with every device. |
| `tools/node-check.sh` | Build the node image and check it. |
| `node tools/generators/cli.mjs target <docker-node\|lapee\|andee\|snp>` | Write `targets/<target>.json` and its notes. |
| `tools/targets-check.sh` | Check each target config against its kernel's rules. |
| `tools/sign/run.sh up <name>` | Sign a release with the Gleam wallet; writes `targets/pins.json`. |

`hb.pins` holds the two HyperBEAM commits: `HB_REF`, which devices build
against, and `HB_IMAGE_REF`, which PermawebOS images run and `rehearse.sh`
uses. The `hyperbeam-update` skill moves them.

## Recipes

`devices/<name>/recipes/<key>.md` documents a key and doubles as its smoke
test: each fenced `http` block (`GET /~<name>@1.0/<key>?...`, node-relative,
no placeholders) runs against a local node and must answer 2xx; a `text`
block right after it is the expected body.

## Signing

`tools/sign/run.sh up <name>` starts a local server and prints a URL. Open it
in the browser that has the Gleam wallet and approve two batches (the
specification, then the implementation and recipes). No key file signs a
release. The bundler defaults to a local container that never reaches
Arweave; a public bundler needs `--bundler <url> --allow-public-bundler`.
A finished session merges the implementation IDs into `targets/pins.json`;
regenerate the target configs afterwards.

Live loading on LapEE, AndEE and SNP images is unproven: the config is
validated, the load is not.
