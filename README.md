# hedgehog-core-hyperbeam-device

A [Hedgehog](https://github.com/skyf0xx/hedgehog) core for building
[HyperBEAM](https://github.com/permaweb/HyperBEAM) devices: Erlang
`dev_*.erl` modules that a HyperBEAM node serves at
`/~<name>@1.0/<key>`.

```bash
npx @skyf0xx/hedgehog init --hyperbeam-device
```

## What it does

- Runs every Erlang command in a dev container: Docker is the only host
  requirement beyond Node.
- Generates devices in four patterns (`direct`, `default`, `router`,
  `execution`) and decides at planning whether a request needs one
  device or several.
- Builds each device through fixed, verified layers: scaffold, logic
  (unit and resolver tests, package), recipes (`-spec` schema and
  runnable recipes, which are the device's documentation and its smoke
  tests), and rehearse (a stock kernel at the PermawebOS HyperBEAM
  commit loads the device by pin).
- Ships a minimal node release with every device built in, and pin
  configs for PermawebOS images (LapEE, AndEE, SNP).
- Signs releases with the Gleam wallet from a local page. No keyfile
  signs a release.

## Limits

Live loading on LapEE, AndEE and SNP images is unproven: their configs
are validated, the load is not. The `hyperbeam-update` skill re-checks
these as images are released.

## Layout

| Path | Contents |
|---|---|
| `hedgehog-core.yaml` | The package manifest |
| `CLAUDE.core.md` | This core's section of a project's `CLAUDE.md` |
| `agents/` | `device-eng` |
| `skills/` | Loop, bootstrap, device shapes, deploy targets, update |
| `workspace/` | The workspace a project starts from, with `core.yaml` |

## License

MIT
