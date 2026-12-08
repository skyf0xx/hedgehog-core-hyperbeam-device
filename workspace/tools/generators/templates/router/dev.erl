%%% @doc The `{{device}}' device: every key goes through one function.
%%%
%%% Replace this text with the public device specification. The Forge
%%% publishes this top-level doc block as the Device-Specification body,
%%% and a node renders it as the device's documentation.
%%%
%%% Keys:
%%% <ul>
%%%   <li>`status': return `ok'.</li>
%%%   <li>`echo': return the request's `input' (or its `body').</li>
%%% </ul>
-module(dev_{{module}}).
-export([device_info/1]).

%% @doc The public API. `handler' takes every key; `excludes' keeps the core
%% message keys with `message@1.0'.
-spec device_info(term()) -> #{ handler := fun(), excludes := [binary()] }.
device_info(_Opts) ->
    #{
        handler => fun route/4,
        excludes => [<<"keys">>, <<"set">>, <<"id">>, <<"commit">>]
    }.

%% @doc Route a key to its function.
-spec route(
    binary(),
    #{ _ => _ },
    #{ input => binary(), body => binary(), _ => _ },
    #{ _ => _ }
) -> {ok, binary()} | {error, binary()}.
route(<<"status">>, _Base, _Req, _Opts) ->
    {ok, <<"ok">>};
route(<<"echo">>, _Base, Req, Opts) ->
    Default = hb_maps:get(<<"body">>, Req, <<>>, Opts),
    {ok, hb_maps:get(<<"input">>, Req, Default, Opts)};
route(Key, _Base, _Req, _Opts) ->
    {error, <<"unknown key: ", Key/binary>>}.

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

route_status_test() ->
    ?assertEqual({ok, <<"ok">>}, route(<<"status">>, #{}, #{}, #{})).

route_echo_test() ->
    Req = #{ <<"input">> => <<"hello">> },
    ?assertEqual({ok, <<"hello">>}, route(<<"echo">>, #{}, Req, #{})).

route_unknown_test() ->
    ?assertEqual({error, <<"unknown key: nope">>}, route(<<"nope">>, #{}, #{}, #{})).

resolve_status_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"{{device}}">> },
    Req = #{ <<"path">> => <<"status">> },
    ?assertEqual({ok, <<"ok">>}, hb_ao:resolve(Base, Req, #{})).

resolve_echo_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"{{device}}">> },
    Req = #{ <<"path">> => <<"echo">>, <<"input">> => <<"hello">> },
    ?assertEqual({ok, <<"hello">>}, hb_ao:resolve(Base, Req, #{})).

-endif.
