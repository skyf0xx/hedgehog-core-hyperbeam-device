%%% @doc The `{{device}}' device: a step in a process's execution stack.
%%%
%%% Replace this text with the public device specification. The Forge
%%% publishes this top-level doc block as the Device-Specification body,
%%% and a node renders it as the device's documentation.
%%%
%%% A process names its stack in `execution-device' (usually `stack@1.0',
%%% with the steps under `device-stack') and calls `compute' on each step for
%%% every message it evaluates. `init', `normalize' and `snapshot' pass the
%%% state through; `compute' counts the messages the step has seen.
-module(dev_{{module}}).
-export([device_info/1, init/3, normalize/3, snapshot/3, compute/3]).

%% @doc The public API: the four keys a process stack calls.
-spec device_info(term()) -> #{ exports := [binary()] }.
device_info(_Opts) ->
    #{ exports => [<<"init">>, <<"normalize">>, <<"snapshot">>, <<"compute">>] }.

%% @doc Prepare the state when the process starts.
-spec init(#{ _ => _ }, #{ _ => _ }, #{ _ => _ }) -> {ok, #{ _ => _ }}.
init(Base, _Req, _Opts) ->
    {ok, Base}.

%% @doc Bring a state restored from a snapshot into running form.
-spec normalize(#{ _ => _ }, #{ _ => _ }, #{ _ => _ }) -> {ok, #{ _ => _ }}.
normalize(Base, _Req, _Opts) ->
    {ok, Base}.

%% @doc Prepare the state to be stored as a snapshot.
-spec snapshot(#{ _ => _ }, #{ _ => _ }, #{ _ => _ }) -> {ok, #{ _ => _ }}.
snapshot(Base, _Req, _Opts) ->
    {ok, Base}.

%% @doc Handle one message: count it in the state's `count' key.
-spec compute(
    #{ count => integer(), _ => _ },
    #{ _ => _ },
    #{ _ => _ }
) -> {ok, #{ count := integer(), _ => _ }}.
compute(Base, _Req, Opts) ->
    Count = hb_maps:get(<<"count">>, Base, 0, Opts),
    {ok, Base#{ <<"count">> => Count + 1 }}.

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

compute_test() ->
    {ok, State} = compute(#{ <<"count">> => 1 }, #{}, #{}),
    ?assertEqual(2, maps:get(<<"count">>, State)).

init_test() ->
    ?assertEqual({ok, #{ <<"a">> => 1 }}, init(#{ <<"a">> => 1 }, #{}, #{})).

resolve_compute_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"{{device}}">>, <<"count">> => 4 },
    Req = #{ <<"path">> => <<"compute">> },
    {ok, State} = hb_ao:resolve(Base, Req, #{}),
    ?assertEqual(5, hb_ao:get(<<"count">>, State, #{})).

-endif.
