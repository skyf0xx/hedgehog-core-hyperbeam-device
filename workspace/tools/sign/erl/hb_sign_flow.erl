%%% @doc Release signing flow for HyperBEAM devices, wallet side excluded.
%%%
%%% The flow builds UNSIGNED ANS-104 items from a device project, hands them
%%% to a signer that is not in this module (the Gleam wallet through
%%% sign.html), then checks what comes back and uploads it to the bundler.
%%%
%%% Waves. An item's ID is the hash of its signature, and the signature is
%%% random (RSA-PSS), so no ID exists before signing. The implementation
%%% message and the recipes name the specification by ID, so:
%%%   wave 1: the specification messages
%%%   wave 2: the implementation messages and the recipes (they need the
%%%           spec IDs from wave 1)
%%% A wave is split into batches that fit the wallet's approval budget.
-module(hb_sign_flow).
-include_lib("hb/include/hb.hrl").

-export([init/2, wave/2, wave/3, submit/4, finish/1, state/1, spec_ids/1, describe/1]).
-export([store_wave/3, check_item/3, item_json/4, bundler_allowed/1, is_local_bundler/1]).

-define(CODEC, <<"ans104@1.0">>).
-define(MAX_TAG_BYTES, 4096).
%% The wallet holds a request up to 2 MiB of storage-session bytes; the first
%% item's data is stored twice (payload and items). 1.8 MiB leaves slack.
-define(BATCH_BUDGET, (1800 * 1024)).
-define(WALLET_RAW_LIMIT, (2 * 1024 * 1024)).
-define(DEFAULT_BUNDLER, "http://hbx-bundler:8734").

%%% ------------------------------------------------------------------
%%% Setup
%%% ------------------------------------------------------------------

%% @doc Load HyperBEAM options for a device project root. `Out' is the
%% session directory.
init(Root, Out) ->
    ok = file:set_cwd(Root),
    [code:add_pathz(P) ||
        P <- filelib:wildcard("_build/default/plugins/plugin/src/forge/plugin/ebin")],
    [application:ensure_all_started(A) || A <- [crypto, public_key, ssl, inets]],
    Args = #{
        <<"device-src">> => [<<"src">>],
        <<"device-roots">> => all,
        <<"requires-system-architecture">> => false
    },
    Opts = (hb_forge_args:package_opts(Args))#{
        <<"prometheus">> => false,
        <<"commitment-device">> => ?CODEC
    },
    NodeOpts = hb_forge_seed:with_forge_bootstrap(Opts, fun(Seed) -> Seed end),
    ok = filelib:ensure_dir(filename:join(Out, "x")),
    #{ root => Root, out => Out, opts => NodeOpts }.

packages(#{ opts := Opts }) ->
    hb_packager:require_spec_bodies(
        hb_packager:package_all(
            hb_packager:scan([<<"src">>], #{ <<"device-roots">> => all }),
            Opts
        )
    ).

%%% ------------------------------------------------------------------
%%% Waves
%%% ------------------------------------------------------------------

%% @doc Build wave 1 (specifications).
wave(Ctx, 1) ->
    Pkgs = packages(Ctx),
    ok = write_term(Ctx, "packages.bin", Pkgs),
    Entries = [
        entry(Ctx, <<"spec">>, device_name(Pkg), <<"spec">>,
              hb_packager:spec_message(Pkg, maps:get(opts, Ctx)))
    || Pkg <- Pkgs ],
    store_wave(Ctx, 1, Entries).

%% @doc Build wave 2 (implementations and recipes) from the spec IDs.
wave(Ctx, 2, SpecIDs) ->
    {ok, Pkgs} = read_term(Ctx, "packages.bin"),
    Opts = maps:get(opts, Ctx),
    Entries = lists:flatmap(fun(Pkg) ->
        Name = device_name(Pkg),
        SpecID = maps:get(Name, SpecIDs),
        Impl = hb_packager:impl_message(Pkg, SpecID, Opts),
        [entry(Ctx, <<"impl">>, Name, <<"impl">>, Impl)
         | [ entry(Ctx, <<"recipe">>, Name, <<"recipe/", Slug/binary>>, Msg)
             || {Slug, Msg} <- recipes(Ctx, Name, SpecID) ]]
    end, Pkgs),
    store_wave(Ctx, 2, Entries).

device_name(Pkg) -> hb_util:bin(maps:get(device_name, Pkg)).

%% Recipes live in `recipes/<slug>.md' in the project (one device per
%% project). The first `# ' heading is the title.
recipes(#{ root := Root }, _Name, SpecID) ->
    Dir = filename:join(hb_util:list(Root), "recipes"),
    lists:map(fun(Path) ->
        {ok, MD} = file:read_file(Path),
        Slug = list_to_binary(filename:basename(Path, ".md")),
        Title = markdown_title(MD, Slug),
        {Slug, #{
            <<"data-protocol">> => <<"ao">>,
            <<"variant">> => <<"ao.N.1">>,
            <<"type">> => <<"Device-Recipe">>,
            <<"recipe-for-device">> => SpecID,
            <<"slug">> => Slug,
            <<"title">> => Title,
            <<"content-type">> => <<"text/markdown">>,
            <<"body">> => MD
        }}
    end, lists:sort(filelib:wildcard(Dir ++ "/*.md"))).

markdown_title(MD, Default) ->
    case re:run(MD, "^# (.+)$", [multiline, {capture, [1], binary}]) of
        {match, [T]} -> string:trim(T);
        nomatch -> Default
    end.

%% One unsigned item: the structured message and its ANS-104 form.
entry(#{ opts := Opts }, Kind, Device, Label, Msg) ->
    TX = wire(hb_message:convert(
        hb_private:reset(Msg),
        #{ <<"device">> => ?CODEC, <<"bundle">> => true },
        Opts
    )),
    #{ label => <<Kind/binary, ":", Device/binary,
                  (case Label of <<"spec">> -> <<>>; <<"impl">> -> <<>>;
                       _ -> <<" ", Label/binary>> end)/binary>>,
       kind => Kind, device => Device, msg => Msg, tx => TX }.

%% The item as the wallet sees it: a message with nested values converts to
%% an item whose data is a map of items; the wallet signs the serialized
%% bundle, so the data is that binary and the tags carry the bundle format.
wire(TX) ->
    ar_bundles:deserialize_item_wrapper(ar_bundles:serialize(TX)).

%% Split a wave into batches within the wallet's approval budget.
store_wave(Ctx, N, Entries) ->
    Sorted = lists:sort(fun(A, B) -> est(A) =< est(B) end, Entries),
    Batches = pack(Sorted, [], 0, []),
    lists:foreach(fun(E) -> assert_wallet_ok(E) end, Entries),
    ok = write_term(Ctx, "wave" ++ integer_to_list(N) ++ ".bin", Batches),
    Json = #{
        <<"wave">> => N,
        <<"batches">> => [
            #{ <<"items">> => [ item_json(E) || E <- B ] } || B <- Batches ]
    },
    ok = file:write_file(
        filename:join(maps:get(out, Ctx), "wave" ++ integer_to_list(N) ++ ".json"),
        json:encode(Json)),
    {ok, Batches}.

item_json(#{ label := L, kind := K, device := D, tx := TX }) ->
    item_json(L, K, D, TX).

item_json(Label, Kind, Device, TX) ->
    Base = #{
        <<"label">> => Label, <<"kind">> => Kind, <<"device">> => Device,
        <<"data">> => base64:encode(TX#tx.data),
        <<"size">> => byte_size(TX#tx.data),
        <<"tags">> => [ #{ <<"name">> => N, <<"value">> => V }
                        || {N, V} <- TX#tx.tags ]
    },
    Base1 = case TX#tx.target of
        <<>> -> Base;
        T -> Base#{ <<"target">> => hb_util:encode(T) }
    end,
    case TX#tx.anchor of
        <<>> -> Base1;
        A -> Base1#{ <<"anchor">> => A }
    end.

%% Stored-size estimate of an entry as the wallet charges it (base64 data
%% plus tags plus a fixed cost).
est(#{ tx := TX }) ->
    ((byte_size(TX#tx.data) + 2) div 3) * 4 + tags_bytes(TX#tx.tags) + 1024.

tags_bytes(Tags) -> lists:sum([byte_size(N) + byte_size(V) + 64 || {N, V} <- Tags]).

pack([], Cur, _Sum, Acc) -> lists:reverse(finish_batch(Cur, Acc));
pack([E | Rest], Cur, Sum, Acc) ->
    %% the first item's data is stored twice by the wallet
    Extra = case Cur of [] -> est(E); _ -> 0 end,
    Need = Sum + est(E) + Extra,
    case Need =< ?BATCH_BUDGET of
        true -> pack(Rest, [E | Cur], Sum + est(E) + Extra, Acc);
        false when Cur =:= [] ->
            erlang:error({item_too_large_for_wallet_approval,
                          maps:get(label, E), est(E), ?BATCH_BUDGET});
        false ->
            pack([E | Rest], [], 0, finish_batch(Cur, Acc))
    end.

finish_batch([], Acc) -> Acc;
finish_batch(Cur, Acc) -> [lists:reverse(Cur) | Acc].

%% Reject what the wallet would reject, before the user sees an approval.
assert_wallet_ok(#{ label := L, tx := TX }) ->
    lists:foreach(fun({N, V}) ->
        utf8_or_error(L, N), utf8_or_error(L, V)
    end, TX#tx.tags),
    case avro_tags_size(TX#tx.tags) > ?MAX_TAG_BYTES of
        true -> erlang:error({tags_over_ans104_limit, L});
        false -> ok
    end,
    case byte_size(TX#tx.target) of
        0 -> ok; 32 -> ok; _ -> erlang:error({target_not_32_bytes, L})
    end,
    case TX#tx.anchor of
        <<>> -> ok;
        A when byte_size(A) =:= 32 -> utf8_or_error(L, A);
        _ -> erlang:error({anchor_not_32_bytes, L})
    end,
    case byte_size(TX#tx.data) > ?WALLET_RAW_LIMIT of
        true -> erlang:error({data_over_wallet_limit, L});
        false -> ok
    end.

utf8_or_error(Label, Bin) ->
    case unicode:characters_to_binary(Bin, utf8, utf8) of
        Bin -> ok;
        _ -> erlang:error({not_utf8_text, Label, Bin})
    end.

%% Size of the Avro tag encoding, as the wallet limits it.
avro_tags_size([]) -> 0;
avro_tags_size(Tags) ->
    vlen(length(Tags)) + 1 +
    lists:sum([vlen(byte_size(N)) + byte_size(N) + vlen(byte_size(V)) + byte_size(V)
               || {N, V} <- Tags]).
vlen(N) -> zz_len(N * 2).
zz_len(Z) when Z < 128 -> 1;
zz_len(Z) -> 1 + zz_len(Z div 128).

%% @doc A printable summary of batches.
describe(Batches) ->
    [ [io_lib:format("  batch ~p~n", [I]),
       [ io_lib:format("    ~s  data ~p B  tags ~p~n",
             [maps:get(label, E), byte_size((maps:get(tx, E))#tx.data),
              length((maps:get(tx, E))#tx.tags)]) || E <- B ]]
      || {I, B} <- lists:zip(lists:seq(0, length(Batches) - 1), Batches) ].

%%% ------------------------------------------------------------------
%%% Checking signed items
%%% ------------------------------------------------------------------

%% @doc Check one signed item against its unsigned entry. Returns
%% `{ok, Info}' or `{error, [Reason]}'.
check_item(#{ opts := Opts }, Raw, #{ msg := Unsigned, tx := UTX, label := Label }) ->
    try
        TX = ar_bundles:deserialize(Raw),
        Wire = ar_bundles:deserialize_item_wrapper(Raw),
        Checks = [
            {signature_valid, ar_bundles:verify_item(TX)},
            {signature_type_rsa_pss, TX#tx.signature_type =:= {rsa, 65537}},
            {wire_roundtrip_identical, ar_bundles:serialize(TX) =:= Raw},
            {tags_unchanged, Wire#tx.tags =:= UTX#tx.tags},
            {data_unchanged, Wire#tx.data =:= UTX#tx.data},
            {target_unchanged, Wire#tx.target =:= UTX#tx.target},
            {anchor_unchanged, Wire#tx.anchor =:= UTX#tx.anchor}
        ],
        Msg = hb_message:convert(TX, <<"structured@1.0">>, ?CODEC, Opts),
        Decoded = hb_message:uncommitted(Msg),
        WalletID = hb_util:encode(crypto:hash(sha256, TX#tx.signature)),
        HbID = hb_message:id(Msg, all, Opts),
        Checks1 = Checks ++ [
            {hb_verify, hb_message:verify(Msg, all, Opts)},
            {same_message_as_unsigned,
                hb_message:match(Unsigned, Decoded, strict, Opts) =:= true},
            {id_is_sha256_of_signature, WalletID =:= HbID}
        ],
        case [K || {K, V} <- Checks1, V =/= true] of
            [] ->
                {ok, #{ label => Label, id => HbID,
                        signer => hb_util:human_id(crypto:hash(sha256, TX#tx.owner)),
                        size => byte_size(Raw) }};
            Failed -> {error, Failed}
        end
    catch
        Class:Reason:St ->
            {error, [{exception, Class, Reason, hd(St)}]}
    end.

%%% ------------------------------------------------------------------
%%% Submitting a batch, finishing
%%% ------------------------------------------------------------------

%% @doc Submit the raw signed items of batch `B' of wave `W'. Verifies all,
%% keeps the bytes only if every item passes.
submit(Ctx, W, B, Raws) ->
    {ok, Batches} = read_term(Ctx, "wave" ++ integer_to_list(W) ++ ".bin"),
    case B >= 0 andalso B < length(Batches) of
        false -> {error, [{no_such_batch, W, B}]};
        true ->
            Entries = lists:nth(B + 1, Batches),
            case length(Raws) =:= length(Entries) of
                false -> {error, [{item_count, length(Raws), length(Entries)}]};
                true -> submit_checked(Ctx, W, B, Raws, Entries)
            end
    end.

submit_checked(Ctx, W, B, Raws, Entries) ->
    Results = [ {maps:get(label, E), check_item(Ctx, R, E)}
                || {R, E} <- lists:zip(Raws, Entries) ],
    Bad = [ {L, Why} || {L, {error, Why}} <- Results ],
    case Bad of
        [] ->
            Infos = [ I || {_, {ok, I}} <- Results ],
            case signer_ok(Ctx, Infos) of
                {ok, Signer} ->
                    lists:foreach(fun({R, #{ id := ID }}) ->
                        File = io_lib:format("signed/~s.ans104", [ID]),
                        write_bin(Ctx, lists:flatten(File), R)
                    end, lists:zip(Raws, Infos)),
                    Rec = #{ wave => W, batch => B, signer => Signer,
                             items => [ I#{ kind => maps:get(kind, E),
                                            device => maps:get(device, E) }
                                        || {I, E} <- lists:zip(Infos, Entries) ] },
                    ok = write_term(Ctx, io_lib:format("done-w~p-b~p.bin", [W, B]), Rec),
                    {ok, Rec};
                {error, _} = Err -> Err
            end;
        _ -> {error, Bad}
    end.

%% Every item in a release has one signer.
signer_ok(Ctx, Infos) ->
    Signers = lists:usort([ S || #{ signer := S } <- Infos ]),
    Known = known_signers(Ctx),
    case lists:usort(Signers ++ Known) of
        [One] -> {ok, One};
        Many -> {error, [{more_than_one_signer, Many}]}
    end.

known_signers(Ctx) ->
    [ S || F <- done_files(Ctx), {ok, #{ signer := S }} <- [read_path(F)] ].

done_files(#{ out := Out }) -> filelib:wildcard(filename:join(Out, "done-w*.bin")).

done_records(Ctx) ->
    [ R || F <- done_files(Ctx), {ok, R} <- [read_path(F)] ].

%% @doc Where the session stands.
state(Ctx) ->
    Done = done_records(Ctx),
    W1 = wave_batches(Ctx, 1),
    W2 = wave_batches(Ctx, 2),
    Count = fun(W) -> length([ r || #{ wave := X } <- Done, X =:= W ]) end,
    #{ wave1_batches => W1, wave1_done => Count(1),
       wave2_batches => W2, wave2_done => Count(2),
       signer => case Done of [] -> null; [#{ signer := S } | _] -> S end,
       finished => filelib:is_file(filename:join(maps:get(out, Ctx), "result.json")) }.

wave_batches(Ctx, N) ->
    case read_term(Ctx, "wave" ++ integer_to_list(N) ++ ".bin") of
        {ok, B} -> length(B);
        _ -> null
    end.

%% @doc Spec IDs by device name from the done wave-1 batches.
spec_ids(Ctx) ->
    maps:from_list([ {D, ID}
        || #{ wave := 1, items := Is } <- done_records(Ctx),
           #{ device := D, id := ID, kind := <<"spec">> } <- Is ]).

%% @doc After the last batch of wave 2: upload everything to the bundler and
%% write result.json and the consumer config. Wave 1 -> 2 is done by the
%% caller with `wave(Ctx, 2, spec_ids(Ctx))'.
finish(Ctx) ->
    Bundler = os:getenv("HB_BUNDLER", ?DEFAULT_BUNDLER),
    case bundler_allowed(Bundler) of
        false -> {error, {bundler_not_local, Bundler}};
        true ->
            Done = lists:sort(done_records(Ctx)),
            Items = lists:flatmap(fun(#{ items := Is }) -> Is end, Done),
            Impls = maps:from_list([ {D, ID} ||
                #{ kind := <<"impl">>, device := D, id := ID } <- Items ]),
            Specs = maps:from_list([ {D, ID} ||
                #{ kind := <<"spec">>, device := D, id := ID } <- Items ]),
            %% Nothing goes to the bundler unless every device is complete.
            Missing = [ D || D <- maps:keys(Specs), not maps:is_key(D, Impls) ],
            finish(Ctx, Bundler, Done, Items, Specs, Impls, Missing)
    end.

finish(_Ctx, _Bundler, _Done, _Items, _Specs, _Impls, [_ | _] = Missing) ->
    {error, {no_signed_implementation, Missing}};
finish(Ctx, Bundler, Done, Items, Specs, Impls, []) ->
            Ups = [ {I, upload(Ctx, Bundler, I)} || I <- Items ],
            Bad = [ {maps:get(label, I), R} || {I, R} <- Ups, element(1, R) =/= ok ],
            Result = #{
                <<"signer">> => case Done of [#{ signer := S } | _] -> S; _ -> null end,
                <<"bundler">> => list_to_binary(Bundler),
                <<"local">> => is_local_bundler(Bundler),
                <<"specs">> => Specs,
                <<"impls">> => Impls,
                <<"recipes">> => [ #{ <<"label">> => maps:get(label, I), <<"id">> => maps:get(id, I) }
                                   || I <- Items, maps:get(kind, I) =:= <<"recipe">> ],
                <<"uploads">> => [ #{ <<"id">> => maps:get(id, I),
                                      <<"label">> => maps:get(label, I),
                                      <<"upload">> => upload_status(R) } || {I, R} <- Ups ]
            },
            case Bad of
                [] ->
                    ok = file:write_file(filename:join(maps:get(out, Ctx), "result.json"),
                                         json:encode(Result)),
                    ok = file:write_file(filename:join(maps:get(out, Ctx), "pins.json"),
                                         json:encode(#{ <<"trusted-devices">> => Impls })),
                    ok = write_target_pins(Result, Specs, Impls),
                    ok = file:write_file(filename:join(maps:get(out, Ctx), "consumer.json"),
                                         json:encode(consumer_config(Impls, Bundler))),
                    {ok, Result};
                _ -> {error, {upload_failed, Bad}}
            end.

%% The production pin plus a read-through store at the local bundler, the
%% stand-in for the Arweave gateway (PHASE3-REMOTE.md, route B).
consumer_config(Impls, Bundler) ->
    Types = <<"atom=(\"store-module\")">>,
    Store = fun(Mod, Name) ->
        #{ <<"store-module">> => Mod, <<"name">> => Name, <<"ao-types">> => Types } end,
    #{ <<"trusted-devices">> => Impls,
       <<"store">> => [
           Store(<<"hb_store_lmdb">>, <<"cache-mainnet/lmdb">>),
           Store(<<"hb_store_fs">>, <<"cache-mainnet/fs">>),
           (Store(<<"hb_store_remote_node">>, <<"local-gateway">>))#{
               <<"node">> => list_to_binary(Bundler) }
       ] }.

upload_status({ok, Code}) -> #{ <<"status">> => Code };
upload_status({error, Why}) -> #{ <<"error">> => iolist_to_binary(io_lib:format("~p", [Why])) };
upload_status(Other) -> #{ <<"error">> => iolist_to_binary(io_lib:format("~p", [Other])) }.

%% The bundler container on the internal network, or loopback, is local. Any
%% other host is a public bundler: only with HB_ALLOW_PUBLIC_BUNDLER=1, which
%% tools/sign/run.sh sets from --allow-public-bundler alone.
bundler_allowed(Url) ->
    is_local_bundler(Url) orelse os:getenv("HB_ALLOW_PUBLIC_BUNDLER") =:= "1".

is_local_bundler(Url) ->
    case uri_string:parse(Url) of
        #{ host := H } -> lists:member(H, ["hbx-bundler", "localhost", "127.0.0.1"]);
        _ -> false
    end.

%% Merge this release's implementation IDs into the workspace's pins file
%% (HB_PINS_FILE, targets/pins.json), which tools/generators/cli.mjs target
%% reads. Each release records its signer and bundler; `local' marks IDs
%% that only a local bundler holds (rehearsal: nothing on Arweave).
write_target_pins(Result, Specs, Impls) ->
    case os:getenv("HB_PINS_FILE") of
        false -> ok;
        Path ->
            Old = case file:read_file(Path) of
                {ok, Bin} -> try json:decode(Bin) catch _:_ -> #{} end;
                _ -> #{}
            end,
            Pins = maps:merge(maps:get(<<"trusted-devices">>, Old, #{}), Impls),
            Release = maps:merge(maps:get(<<"release">>, Old, #{}),
                maps:map(fun(Dev, Impl) ->
                    #{ <<"implementation">> => Impl,
                       <<"specification">> => maps:get(Dev, Specs),
                       <<"signer">> => maps:get(<<"signer">>, Result),
                       <<"bundler">> => maps:get(<<"bundler">>, Result),
                       <<"local">> => maps:get(<<"local">>, Result) }
                end, Impls)),
            ok = filelib:ensure_dir(Path),
            file:write_file(Path, json:encode(#{ <<"trusted-devices">> => Pins,
                                                <<"release">> => Release }))
    end.

upload(Ctx, Bundler, #{ id := ID }) ->
    {ok, Raw} = file:read_file(signed_path(Ctx, ID)),
    Url = Bundler ++ "/~bundler@1.0/tx",
    case httpc:request(post,
            {Url, [{"accept-bundle", "true"}], "application/ans104", Raw},
            [{timeout, 120000}], [{body_format, binary}]) of
        {ok, {{_, Code, _}, _, _}} when Code < 300 ->
            case read_back(Bundler, ID, 20) of
                ok -> {ok, Code};
                Err -> {error, {readback_failed, Err}}
            end;
        {ok, {{_, Code, _}, _, Body}} -> {error, {http, Code, Body}};
        Err -> {error, Err}
    end.

%% Wait for the bundler to serve the item back by its ID.
read_back(_, _, 0) -> not_served;
read_back(Bundler, ID, N) ->
    Url = Bundler ++ "/~cache@1.0/read=" ++ binary_to_list(ID),
    case httpc:request(get, {Url, []}, [{timeout, 20000}], [{body_format, binary}]) of
        {ok, {{_, 200, _}, _, _}} -> ok;
        _ -> timer:sleep(500), read_back(Bundler, ID, N - 1)
    end.

%%% ------------------------------------------------------------------
%%% File helpers (the session directory)
%%% ------------------------------------------------------------------

signed_path(#{ out := Out }, ID) ->
    filename:join(Out, "signed/" ++ binary_to_list(ID) ++ ".ans104").

write_term(#{ out := Out }, Name, Term) ->
    P = filename:join(Out, lists:flatten(Name)),
    ok = filelib:ensure_dir(P),
    file:write_file(P, term_to_binary(Term)).

write_bin(#{ out := Out }, Name, Bin) ->
    P = filename:join(Out, Name),
    ok = filelib:ensure_dir(P),
    file:write_file(P, Bin).

read_term(#{ out := Out }, Name) -> read_path(filename:join(Out, Name)).

read_path(P) ->
    case file:read_file(P) of
        {ok, B} -> {ok, binary_to_term(B)};
        E -> E
    end.
