---
name: hedgehog-hyperbeam-loop
description: Use for every unit of work on the hyperbeam-device core, from planning intake (deciding the devices) through each device's scaffold → logic → recipes → rehearse layers and the once-per-project node and targets layers, gated by `hedgehog verify` and committed one layer at a time. Triggers on "next step", "what's next", or the start of any work session on a bootstrapped hyperbeam-device project. Also covers raising this core's gaps as Hedgehog issues during the build, the Correction Protocol, and the Stop Condition.
---

# Hedgehog HyperBEAM loop

The core-specific half of the build loop. The core-neutral half (claim →
dispatch → verify, debt and decisions, the test-depth and review rule,
the Friction log, the Correction Protocol, the Stop Condition) is
`hedgehog-orchestrating`; this skill names those sections rather than
restating them.

`core.yaml` declares `pattern: vertical-slice`: `{module}` is a device
name, and each device is one intent with its own layer chain. One
`hedgehog claim --count <n>` can return layers of several devices at
once. `node` and `targets` are `once: true`: they unlock only when every
device has finished `rehearse`. `node` is `exclusive: true`, the
integration point where the real test bar and the `reviewer` pass land.

## Planning intake

Run once per request, before any `scaffold` is claimed.

1. **Ask how to take intake**, as its own question, and end the turn on
   it: mechanical (name, goal, outcome per device) or the full BMAD shelf
   (`hedgehog-planning-intake`). Recommend one; the choice is the user's.
2. **Decide the devices.** Apply `hyperbeam-device-shapes`'s "One device
   or several" to the request. Propose the device list, each with its
   pattern (`direct`, `default`, `router`, `execution`) and, for a split,
   the rule that drove it. Get explicit go-ahead.
3. **Name each device** in snake_case (`my_device`): it becomes `{module}`,
   the folder under `devices/`, the module `dev_my_device` and the device
   `~my-device@1.0`.
4. **Add one intent per device**: `hedgehog intent add --id <name> --goal
   "<what it does>" --outcome "<the keys it serves and what they
   return>"`, then `hedgehog plan` and `hedgehog status`.
5. **Commit** `chore(planning): intake`, then hand off to `bootstrap`
   (first intake) or The Loop.

## The generator step

Before claiming a device's `scaffold`, run the `new-device` generator
with the name and pattern from intake (`core.yaml`'s `scaffold` field
names the command). `device-eng` confirms and adjusts its output; it
never hand-writes what the generator makes.

## The Loop

The cycle is `hedgehog-orchestrating`'s. For this core:

- **Dispatch every packet to `device-eng`.** If a dispatch by name
  reports the agent as not found, as expected right after `init`/`update`
  installed it this same session, see root CLAUDE.md's "Delegating on
  this host" note rather than treating it as fatal.
- **Before `recipes`:** the module's `%%% @doc` and every `-spec` exist
  (`logic` wrote them); recipes describe the device as built.
- **Before `rehearse`:** nothing to prepare. It signs with a throwaway
  key into a local store and never uploads.
- **Before `targets`:** offer the Gleam signing run
  (`hyperbeam-deploy-targets`, "Signing and publishing"), which writes the
  impl IDs to `targets/pins.json`; the user does that step. Without it,
  the configs carry no pins and verify passes with a warning: say so
  plainly at the Stop Condition. IDs signed against the local bundler are
  marked as rehearsal and never go to a real node.
- **After `recipes` passes, offer the visibility step:** start the device
  locally (`bin/hbx -p 8734 -C devices/<name> rebar3 device local`) and
  open
  `http://localhost:8734/~message@1.0/info?for=my-device@1.0` in a
  browser, where the node renders the device's schema, specification and
  recipes. Advisory; it never blocks a layer.
- **Friction:** log any HyperBEAM behavior that contradicts this core's
  skills the moment it is hit (`hedgehog-orchestrating`'s "Friction
  log"), then raise it as an issue under "Filing issues as you build".

## Filing issues as you build

This core is experimental, so its gaps are raised as Hedgehog issues
while the build runs, not batched for `tweaker`. A candidate is any of:

- a friction row: HyperBEAM behavior that contradicts this core's
  skills, an unclear instruction, or a verify that passed on broken work
  or failed on correct work;
- an improvement you can see that would make the next build faster or
  safer: a generator that would replace hand-written code, a missing
  recipe or verify check, a skill step that should be its own command.

`device-eng` reports candidates under an `ISSUES:` line in its report;
the orchestrating session drafts them. Product bugs in the user's own
devices are not candidates.

1. **Draft at once**, when the candidate appears. `filing-issues` owns
   the mechanics and `pr-writing` the wording. Open the body with a line
   naming `skyf0xx/hedgehog-core-hyperbeam-device` as the repo the fix
   lands in, then the file it targets, the defect or gap, a proposed fix,
   and acceptance criteria. Labels: `bug` and `help wanted` for a defect,
   `suggestion` for an improvement.
2. **Check for a duplicate**: `gh issue list --repo skyf0xx/hedgehog
   --state all --search "<key terms>"`. On a match, offer a comment on
   that issue in place of a new one.
3. **Raise it at the next report to the user**, after the current layer's
   verify, never mid-dispatch. Show the repo, labels, title and body
   verbatim, and create it on an explicit go-ahead on that exact content
   with `gh issue create --repo skyf0xx/hedgehog`. Report the URL. A
   decline drops that draft; the build never waits on an answer.
4. **Close the row.** For a draft that came from a friction row: `hedgehog
   friction resolve <id> --reason "filed <url>"`, or `--reason
   "declined"`. `tweaker` then has nothing left to re-file.

`tweaker`'s rules for issue creation still apply: never on the project's
own repo, and approval of one issue is never approval of another.

## Review checklist (the `node` layer's `reviewer` pass)

- Every exported key: a `-spec`, a resolver test, a runnable recipe.
- `hb_maps:get(…, Opts)` for message fields; no `maps:get` on messages.
- Signature-dependent handlers read inputs from tags or data, never the
  URL query.
- Each split between devices traces to a rule in "One device or
  several".
- The keep-list adds a core device only where a device calls it.
- No key, wallet or secret in any file; `config.json` is public.
- Every pin's name matches the device its impl ID implements.

## Correction Protocol

`hedgehog-orchestrating`'s "Correction Protocol". For this core:

- A correction to one device reruns that device's chain from the
  corrected layer (`hedgehog reopen <task-id> --confirm` reopens the
  downstream layers).
- It does not touch other devices, unless it changes the keep-list,
  `hb.pins` or a shared library: then `node` and `targets` rerun once
  every affected device has finished `rehearse` again.
- A `rehearse` failure after a green `logic` usually means the device
  uses something newer than `HB_IMAGE_REF`. Fix it in `logic`, or raise a
  pin move with `hyperbeam-update`.

## Stop Condition

`hedgehog-orchestrating`'s "Stop Condition". Before naming the ways
forward, offer to run the node locally (`node/` image) so the user can
call every device and read its docs page. New scope is a new device: run
Planning intake again for it.
