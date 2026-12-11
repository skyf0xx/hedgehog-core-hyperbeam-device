# hedgehog-core-hyperbeam-device

A [Hedgehog](https://github.com/skyf0xx/hedgehog) core for building
[HyperBEAM](https://github.com/permaweb/HyperBEAM) devices

```bash
npx @skyf0xx/hedgehog init --hyperbeam-device
```

## What it does

- Uses Docker to run Erlang commands.
- Generates devices in four patterns (`direct`, `default`, `router`,
  `execution`) and can build one ore multiple of them.
- Ships a minimal node release with built device(s) included, for PermawebOS images (LapEE, AndEE, SNP).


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
