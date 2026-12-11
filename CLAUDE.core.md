## This project's core: hyperbeam-device

Builds HyperBEAM devices: Erlang `dev_*.erl` modules that a HyperBEAM
node serves at `/~<name>@1.0/<key>`. One device is one intent with its
own layer chain, and a request may need several devices. Each device
documents itself through its `-spec`s and runnable recipes. The project
ships a minimal node release with every device built in, and pin configs
that let PermawebOS images (LapEE, AndEE, SNP) load the devices
remotely. Docker is the only host requirement beyond Node.

### The skills: invoke these, don't improvise

- **`hedgehog-hyperbeam-loop`**: every unit of work once bootstrapped,
  including planning intake (which devices, which pattern), the
  generator step, the review checklist, the Correction Protocol and the
  Stop Condition.
<!-- hedgehog:bootstrap-only start -->
- **`hedgehog-bootstrap-hyperbeam-device-core`**: run **once**, at
  project start, to land the workspace and prove the toolchain. Skip if
  `core.yaml` already exists at the repo root.
<!-- hedgehog:bootstrap-only end -->
- **`hyperbeam-device-shapes`**: how devices work and are built, tested
  and documented, and the rule for one device or several.
- **`hyperbeam-deploy-targets`**: the node release, trust and pins, Gleam
  signing, per-target configs, and what each target proves.
- **`hyperbeam-update`**: moving the HyperBEAM pins and re-probing what
  this core marks unproven.
- **`conventional-commits`**: splitting a multi-layer working-tree pass
  back into per-layer commits.

### The agents

- **`device-eng`**: builds every layer for every device, plus the
  once-per-project `node` and `targets` layers. See
  `hedgehog-hyperbeam-loop` for what each layer is.

## The constants (do not deviate)

- **Stack:** Erlang/OTP 27, rebar3 and the HyperBEAM Forge, all inside
  the dev container (`bin/hbx`). Two pinned HyperBEAM commits in
  `hb.pins`: one devices build against, one the PermawebOS images run.
  Only `hyperbeam-update` moves them.
- **Release signing is the user's, through the Gleam wallet.** No keyfile
  signs a release, and no key, wallet or secret is ever committed or put
  in a `config.json`.
- **Pin by implementation ID.** Signer-only trust is not used.
- **Gaps in this core become Hedgehog issues during the build.** See
  `hedgehog-hyperbeam-loop`, "Filing issues as you build".

### v0.1 limit

This core goes as far as: building, testing and documenting devices;
running them on a local and a minimal node; and proving a stock kernel at
the PermawebOS HyperBEAM commit loads them by pin. Live loading on LapEE,
AndEE and SNP images is unproven. Take those steps with your own
judgment; `hyperbeam-update` re-checks them, and this note changes as
new images are released.
