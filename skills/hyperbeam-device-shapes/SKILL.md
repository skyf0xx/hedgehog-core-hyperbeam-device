---
name: hyperbeam-device-shapes
description: Use when designing, writing, testing or documenting a HyperBEAM device (an AO-Core `dev_*.erl` module) on the hyperbeam-device core, and at planning intake to decide whether a request needs one device or several. Covers the AO model, how a request reaches a handler, the four device patterns, return values, what persists to Arweave, the -spec schema and runnable recipes, and the decomposition rule. `device-eng` consults it at the `logic` and `recipes` layers; `planner` and `hedgehog-hyperbeam-loop` consult its decomposition rule at intake.
---

# HyperBEAM device shapes

Ground truth for this core: the HyperBEAM commit in `hb.pins`. When this
skill and that source disagree, the source wins: log the difference with
`hedgehog friction add` and follow the source. Search `hb_ao`, `hb_util`,
`hb_maps` and `hb_test_utils` before writing a helper.

## The model

- AO is one decentralized computer, run by many independent HyperBEAM
  nodes and stored on Arweave.
- A **message** is the unit of everything: a request, an event, a
  result. It is a map under the hood, but may be lazy-loaded (linkified).
- A **device** is a module that does one job, named like `~name@1.0`. A
  message flows through a chain of devices in order. The node's request
  hooks (`on` in its config) are part of that chain, and they differ per
  node: read them from `~meta@1.0/info`.
- A **process** is an app's replayable memory. The scheduler numbers
  every message sent to it and stores it.
- Anyone calls a node over HTTP: `https://<node>/~<device>@<v>/<key>`,
  with fields as query parameters or message keys.

## What persists to Arweave

| Path | Persists |
|---|---|
| A direct call: `GET`/`POST /~my-device@1.0/<key>` | Not uploaded. The node may cache it in its own local store. |
| Through `~scheduler@1.0` (and `~process@1.0`, `~push@1.0`, which schedule through it) | Process creation, every scheduled message and its assignment are uploaded (`dev_scheduler.erl`, `dev_scheduler_server.erl`). |
| Through `~bundler@1.0` | Uploaded: that is its job. |

Decide per call whether its data belongs on Arweave permanently. Private
or throwaway data goes through a direct call. Replayable, auditable state
goes through a process.

## Anatomy

A device is an Erlang module `dev_<name>.erl`. The Forge names it from
the module: drop `dev_`, `_` becomes `-`, add `@1.0`. `dev_my_device`
serves at `/~my-device@1.0/<key>`. Choose another name or version with
`-implements("my-device@2.0").`

```erlang
%%% @doc What this device does, written for the people who call it. The
%%% Forge publishes this block as the device's specification.
-module(dev_my_device).
-export([device_info/1, echo/3]).
-include_lib("hb/include/hb.hrl").

device_info(_Msg) -> #{ exports => [<<"echo">>] }.

-spec echo(Base :: map(), Req :: map(), Opts :: map()) -> {ok, binary()}.
echo(_Base, Req, Opts) ->
    {ok, hb_maps:get(<<"input">>, Req, <<>>, Opts)}.
```

- Read message fields with `hb_maps:get(Key, Msg, Default, Opts)`, never
  `maps:get`: a linkified message fails with `badmap` or a missing key.
- Every handler is in both `-export` and `device_info`'s `exports`.
- Helpers go in `src/dev_<name>_*.erl`; the Forge packages them with the
  root and only the root's exports are public. Shared helper modules go
  in `-device_libraries([lib_x])`. Shared code is never a reason to make
  a second device.
- A long specification lives in its own file:
  `-specification("path/to/spec.md").`

## How a key reaches a handler

The key is the path segment after `~my-device@1.0/`. The node lowercases
it and turns `-` into `_`: `My-Key` calls `my_key/3`. The module name in
a URL (`~my_device@1.0`) is a 404.

`device_info/0`, `/1` or `/2` is optional; the node calls the highest
arity exported. Its map decides resolution, in this order:

1. `handler => fun H/4` takes every key: `H(Key, Base, Req, Opts)`.
2. An exported function named after the key: `Key(Base, Req, Opts)`.
3. `default => fun D/4` takes keys with no exported function (same
   arguments as `handler`), or names another device that resolves them.
4. Otherwise `message@1.0` answers, reading the key off the message.

`excludes => [<<"keys">>, <<"set">>]` keeps core message operations away
from a `handler` or `default`.

## The four patterns

The `new-device` generator takes one as `--pattern`.

| Pattern | Use it when | `device_info` | Upstream example (`src/preloaded/`) |
|---|---|---|---|
| `direct` | A fixed set of keys, one function each | `exports` | the generated stub |
| `default` | Fixed keys plus a catch-all | `default => fun handle/4`, `excludes` | `util/dev_dedup.erl` |
| `router` | Every key through one function | `handler => fun route/4`, `excludes` | `util/dev_stack.erl` |
| `execution` | A step in a process's stack | none needed; exports `init/3`, `normalize/3`, `snapshot/3`, `compute/3` | `util/dev_patch.erl` |

An execution device runs for every message a process evaluates: the
process names its stack in `execution-device` (usually `stack@1.0`, steps
under `device-stack`). `init`, `normalize` and `snapshot` may pass `Base`
through unchanged.

## Return values

A handler returns `{Status, Result}`:

| Status | Meaning |
|---|---|
| `ok` | Success |
| `error` | Failure; inside a stack, its `error-strategy` decides what follows |
| `skip` | Inside `stack@1.0`: skip the rest of the stack this pass |
| `pass` | Inside `stack@1.0`, fold mode: rerun the stack from the first device, keeping state |

## Signed calls

A wallet-signed call is an ANS-104 data item POSTed with
`content-type: application/ans104`. The node takes the path from the
URL; a `path` tag, if present, overrides it. The item's `data` arrives as
the key `data`, not `body`. Only signed keys survive; URL query values
are not covered by the signature, so a handler that relies on a signature
reads its inputs from the item's tags or data.

## Tests

Test each handler directly, and also through the resolver, which runs
the same key lookup a node does and so catches a missing export or a
wrong `device_info`:

```erlang
resolve_echo_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"my-device@1.0">> },
    Req = #{ <<"path">> => <<"echo">>, <<"input">> => <<"hello">> },
    ?assertEqual({ok, <<"hello">>}, hb_ao:resolve(Base, Req, #{})).
```

`rebar3 device test` builds a store holding the packaged device, which
the resolver test needs. `--with-core` in a device project reruns only
the device's own tests.

## The device documents itself

A node renders a page per device (`docs@1.0`, `specs/docs@1.0.md`):

- **Schema:** the module's `-spec`s, via `hb_types:extract/1`. Every
  exported key gets a `-spec`.
- **Specification:** `-specification`, or the module's `%%% @doc`.
- **Recipes:** Markdown items tagged `type: Device-Recipe` and
  `recipe-for-device: <spec ID>`. A recipe signed by the spec's signer is
  listed as official; any other as a community recipe.

A recipe code block is runnable when it is `http` (method and path
lines) or `bash` containing `curl`, and has no placeholder: no `<…>`,
`$(`, backtick, `PROCESS_ID` or `/path/to/`. Write recipes as `http`
blocks with node-relative paths, one recipe per key under
`devices/<name>/recipes/<key>.md`. The same file runs on the node's docs
page and in the `recipes` layer's verify. A ```text block right after a
request is its expected body.

````markdown
# Echo a value

```http
GET /~my-device@1.0/echo?input=hello
```

```text
hello
```
````

## One device or several

One device does one job. Default to **one device**, with helpers and
device libraries for shared code. Split into separate devices when any
of these holds:

1. **Persistence boundary.** Some calls must stay off Arweave (direct
   calls) and others are replayable process state.
2. **Execution step vs API.** One part runs as a step in a process stack;
   another answers direct queries.
3. **Reuse.** A part is useful to other processes or projects on its own.
4. **Trust or target.** Parts need different trust levels or deploy
   targets.
5. **Release cadence.** Parts would be versioned and released apart.

Each device is its own intent and runs its own layer chain. State which
rule drove a split when proposing it at intake; with none of them, it is
one device.
