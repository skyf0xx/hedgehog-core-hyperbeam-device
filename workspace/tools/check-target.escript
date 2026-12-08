#!/usr/bin/env escript
%%! -noshell
%% check-target.escript: check a target's node config the way that target's
%% kernel reads it (the part that needs no running kernel).
%%
%%   bin/hbx escript tools/check-target.escript <docker-node|lapee|andee|snp> <config.json> <device-ref>...
%%
%% - every target: a JSON object; `trusted-devices` maps device refs given on
%%   the command line to 43-character IDs.
%% - lapee, snp: the init's operator-config validator (rootfs-overlay/init in
%%   permaweb/os): size 2..65536 bytes, no NUL, an object, none of the
%%   reserved top-level keys, no `measurement-body-source` anywhere. The
%%   kernel inside the released images reads a store entry's `ao-types` as
%%   `store-module="atom"`; any other form drops the whole config silently.
%% - andee: the overlay merge strips the keys in RESERVED_TOP_LEVEL_BOOT_KEYS;
%%   a config that carries one would lose it silently, so it is an error.
%% - docker-node: a store entry's `ao-types` is `atom=("store-module")`, which
%%   the kernel at the head of the HyperBEAM repo reads. tools/targets-check.sh
%%   also boots a stock node with the file.
main([Target, File | Refs]) ->
    {ok, Bin} = file:read_file(File),
    Errors = case catch json:decode(Bin) of
        Obj when is_map(Obj) -> common(Obj, Refs) ++ specific(Target, Obj, byte_size(Bin));
        _ -> ["not a JSON object"]
    end,
    case Errors of
        [] -> io:format("check-target: ~s ok~n", [File]), halt(0);
        _ ->
            [io:format(standard_error, "check-target: ~s: ~s~n", [File, E]) || E <- Errors],
            halt(1)
    end;
main(_) ->
    io:format(standard_error, "usage: check-target.escript <target> <config.json> <device-ref>...~n", []),
    halt(2).

common(Obj, Refs) ->
    case maps:get(<<"trusted-devices">>, Obj, undefined) of
        Pins when is_map(Pins) ->
            lists:flatmap(fun({Ref, Id}) ->
                [io_lib:format("pin `~s' is not a device of this workspace", [Ref])
                 || not lists:member(binary_to_list(Ref), Refs)] ++
                [io_lib:format("pin `~s' is not a 43-character ID", [Ref])
                 || not valid_id(Id)]
            end, maps:to_list(Pins));
        _ -> ["`trusted-devices' is missing or not an object"]
    end.

valid_id(Id) when is_binary(Id), byte_size(Id) =:= 43 ->
    re:run(Id, "^[A-Za-z0-9_-]{43}$") =/= nomatch;
valid_id(_) -> false.

specific(Target, Obj, Size) when Target =:= "lapee"; Target =:= "snp" ->
    Reserved = [<<"load-remote-devices">>, <<"preloaded-store">>,
                <<"forge-bootstrap">>, <<"loaded-device-store">>],
    Keys = [canonical(K) || K <- maps:keys(Obj)],
    [io_lib:format("size ~p is outside 2..65536", [Size]) || Size < 2 orelse Size > 65536] ++
    [io_lib:format("reserved top-level key `~s'", [K]) || K <- Keys, lists:member(K, Reserved)] ++
    ["`measurement-body-source' appears in the config" || has_key(<<"measurement-body-source">>, Obj)] ++
    store_types(Obj, <<"store-module=\"atom\"">>);
specific("andee", Obj, _Size) ->
    Reserved = [<<"store">>, <<"store-defaults">>, <<"priv-store">>, <<"match-index">>,
                <<"arweave-index-store">>, <<"access-remote-cache-for-client">>,
                <<"cache-control">>, <<"forge-bootstrap">>, <<"http-extra-opts">>,
                <<"load-remote-devices">>, <<"loaded-device-store">>,
                <<"measurement-body-source">>, <<"preloaded-devices-index">>,
                <<"preloaded-store">>],
    [io_lib:format("top-level key `~s' is stripped by the AndEE overlay merge", [K])
     || K <- [canonical(K0) || K0 <- maps:keys(Obj)], lists:member(K, Reserved)];
specific("docker-node", Obj, _Size) ->
    store_types(Obj, <<"atom=(\"store-module\")">>);
specific(Other, _, _) ->
    [io_lib:format("unknown target ~s", [Other])].

store_types(Obj, Want) ->
    case maps:get(<<"store">>, Obj, []) of
        Entries when is_list(Entries) ->
            [io_lib:format("store entry `~s': ao-types must be ~s", [maps:get(<<"name">>, E, <<"?">>), Want])
             || E <- Entries, is_map(E), maps:get(<<"ao-types">>, E, undefined) =/= Want];
        _ -> ["`store' is not a list"]
    end.

canonical(Key) ->
    list_to_binary([case C of $_ -> $-; _ -> C end
                    || C <- string:lowercase(binary_to_list(Key))]).

has_key(Key, V) when is_map(V) ->
    lists:member(Key, [canonical(K) || K <- maps:keys(V)]) orelse
        lists:any(fun(I) -> has_key(Key, I) end, maps:values(V));
has_key(Key, V) when is_list(V) -> lists:any(fun(I) -> has_key(Key, I) end, V);
has_key(_, _) -> false.
