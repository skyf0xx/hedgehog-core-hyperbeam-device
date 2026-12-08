#!/usr/bin/env escript
%%! -noshell
%% sign-local.escript: package and sign a device exactly as `rebar3 device
%% publish' does (hb_forge_publish:publish/1), but write the signed messages
%% to a local fs store instead of uploading. Rehearsal only: a throwaway key
%% signs, so the IDs mean nothing outside the rehearsal.
%%
%%   ERL_LIBS=_build/default/lib escript tools/sign-local.escript <key.json> <out-dir>
%%
%% Run in the device project root. out-dir receives fs/ (an hb_store_fs
%% tree a node mounts at /app/cache-mainnet/fs), ids.json and <id>.ans104.
main([KeyPath, OutDir]) ->
    DeviceSrc = <<"src">>,
    [code:add_pathz(P) ||
        P <- filelib:wildcard("_build/default/plugins/plugin/src/forge/plugin/ebin")],
    [application:ensure_all_started(A) || A <- [crypto, public_key, ssl, inets]],
    Args = #{
        <<"device-src">> => [DeviceSrc], <<"device-roots">> => all,
        <<"requires-system-architecture">> => false
    },
    Wallet = hb:wallet(KeyPath),
    Signer = hb:address(Wallet),
    Codec = <<"ans104@1.0">>,
    Opts = (hb_forge_args:package_opts(Args))#{
        <<"priv-wallet">> => Wallet, <<"prometheus">> => false,
        <<"commitment-device">> => Codec
    },
    FsDir = filename:join(OutDir, "fs"),
    ok = filelib:ensure_dir(filename:join(FsDir, "x")),
    Store = #{ <<"store-module">> => hb_store_fs, <<"name">> => list_to_binary(FsDir) },
    NodeOpts = hb_forge_seed:with_forge_bootstrap(Opts, fun(Seed) -> Seed end),
    Pkgs = hb_packager:require_spec_bodies(
        hb_packager:package_all(
            hb_packager:scan([DeviceSrc], #{ <<"device-roots">> => all }), NodeOpts)),
    Out = lists:map(fun(Pkg) ->
        Spec = hb_message:commit(hb_packager:spec_message(Pkg, NodeOpts), NodeOpts, Codec),
        SpecID = hb_message:id(Spec, all, NodeOpts),
        Impl = hb_message:commit(hb_packager:impl_message(Pkg, SpecID, NodeOpts), NodeOpts, Codec),
        ImplID = hb_message:id(Impl, all, NodeOpts),
        %% The cache write needs `on => #{}': the default cache-write hook
        %% wants match@1.0, which the forge bootstrap does not seed.
        WOpts = NodeOpts#{ <<"store">> => [Store], <<"on">> => #{} },
        lists:foreach(fun({ID, M}) ->
            {ok, _} = hb_cache:write(M, WOpts),
            %% the bytes `publish' would POST to a bundler
            {ok, Committed} = hb_message:with_only_committed(hb_private:reset(M), NodeOpts),
            Bin = ar_bundles:serialize(hb_message:convert(Committed,
                    #{ <<"device">> => <<"ans104@1.0">>, <<"bundle">> => true }, NodeOpts)),
            ok = file:write_file(filename:join(OutDir, binary_to_list(ID) ++ ".ans104"), Bin)
        end, [{SpecID, Spec}, {ImplID, Impl}]),
        #{ <<"device">> => hb_util:bin(maps:get(device_name, Pkg)),
           <<"spec-id">> => SpecID, <<"impl-id">> => ImplID, <<"signer">> => Signer }
    end, Pkgs),
    ok = file:write_file(filename:join(OutDir, "ids.json"), json:encode(Out)),
    io:format("~s~n", [json:encode(Out)]),
    %% Loading the HyperBEAM NIFs makes the VM segfault on halt; the results
    %% are already on disk.
    erlang:halt(0).
