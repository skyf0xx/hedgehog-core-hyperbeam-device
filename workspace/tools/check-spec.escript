#!/usr/bin/env escript
%%! -noshell
%% check-spec.escript: a device documents itself through its `-spec's and its
%% module doc. A node renders the schema from `hb_types:extract/1' and the
%% specification from `-specification' or the leading `%%% @doc'.
%%
%%   bin/hbx escript tools/check-spec.escript <device>     (workspace root)
%%
%% Passes when
%%   - the root module has a `%%% @doc' block or a `-specification' attribute;
%%   - every key the device exposes has a `-spec': the keys of `device_info'
%%     `exports', else the module's exported functions; and, when
%%     `device_info' names a `handler' or `default' function, that function
%%     too, because it answers the keys the module has no function for.
%% Run `rebar3 compile' first: it reads the BEAM in _build/default/lib.
main([Name]) ->
    Dir = filename:join("devices", Name),
    Mod = list_to_atom("dev_" ++ Name),
    Src = filename:join([Dir, "src", "dev_" ++ Name ++ ".erl"]),
    Lib = filename:join([Dir, "_build", "default", "lib"]),
    [code:add_pathz(P) || P <- filelib:wildcard(filename:join([Lib, "*", "ebin"]))],
    Errors =
        doc_errors(Src) ++
        case code:ensure_loaded(Mod) of
            {module, Mod} -> spec_errors(Mod);
            _ -> [io_lib:format("no compiled module ~p under ~s (run rebar3 compile)", [Mod, Lib])]
        end,
    case Errors of
        [] ->
            io:format("check-spec: ~s ok~n", [Name]),
            halt(0);
        _ ->
            [io:format(standard_error, "check-spec: ~s: ~s~n", [Name, E]) || E <- Errors],
            halt(1)
    end;
main(_) ->
    io:format(standard_error, "usage: check-spec.escript <device>~n", []),
    halt(2).

doc_errors(Src) ->
    case file:read_file(Src) of
        {ok, Bin} ->
            HasDoc = re:run(Bin, "^%%% @doc\\s+\\S", [multiline]) =/= nomatch,
            HasSpec = re:run(Bin, "^-specification\\(", [multiline]) =/= nomatch,
            case HasDoc orelse HasSpec of
                true -> [];
                false -> [io_lib:format("~s has neither a `%%% @doc' block nor -specification", [Src])]
            end;
        {error, Reason} ->
            [io_lib:format("cannot read ~s: ~p", [Src, Reason])]
    end.

spec_errors(Mod) ->
    case catch hb_types:extract(Mod) of
        {ok, Specs} ->
            Info = device_info(Mod),
            Covers = [{Role, fun_name(F)} || Role <- [handler, default],
                                              F <- [maps:get(Role, Info, undefined)],
                                              is_function(F)],
            CoverErrors = [io_lib:format("~p function `~s' has no -spec", [Role, Fn])
                           || {Role, Fn} <- Covers, not maps:is_key(Fn, Specs)],
            KeyErrors = case Covers of
                [] -> [io_lib:format("key `~s' has no -spec", [K])
                       || K <- keys(Mod, Info), not maps:is_key(norm(K), Specs)];
                _ -> []
            end,
            case {CoverErrors ++ KeyErrors, Covers, keys(Mod, Info)} of
                {[], [], []} -> ["the device exposes no key"];
                {Es, _, _} -> Es
            end;
        Other ->
            [io_lib:format("hb_types:extract(~p) failed: ~p (compile with debug_info)", [Mod, Other])]
    end.

device_info(Mod) ->
    Call = fun(A) -> case erlang:function_exported(Mod, device_info, length(A)) of
                         true -> {ok, apply(Mod, device_info, A)};
                         false -> no
                     end end,
    case [R || A <- [[#{}], [], [#{}, #{}]], {ok, R} <- [Call(A)]] of
        [Info | _] when is_map(Info) -> Info;
        _ -> #{}
    end.

keys(Mod, #{ exports := Exports }) when is_list(Exports) ->
    _ = Mod,
    [to_bin(K) || K <- Exports];
keys(Mod, _Info) ->
    [atom_to_binary(F) || {F, A} <- Mod:module_info(exports),
                          A >= 0, A =< 3,
                          F =/= device_info, F =/= module_info].

fun_name(F) -> {name, N} = erlang:fun_info(F, name), norm(atom_to_binary(N)).

to_bin(K) when is_atom(K) -> atom_to_binary(K);
to_bin(K) when is_binary(K) -> K.

%% The dashed lowercase binary AO-Core keys are matched by.
norm(Key) ->
    binary:replace(string:lowercase(Key), <<"_">>, <<"-">>, [global]).
