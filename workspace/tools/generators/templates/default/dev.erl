%%% @doc The `{{device}}' device: some fixed keys and a catch-all.
%%%
%%% Replace this text with the public device specification. The Forge
%%% publishes this top-level doc block as the Device-Specification body,
%%% and a node renders it as the device's documentation.
%%%
%%% Keys:
%%% <ul>
%%%   <li>`status': return `ok'.</li>
%%%   <li>any other key: return `fallback: ' and the key.</li>
%%% </ul>
-module(dev_{{module}}).
-export([device_info/1, status/3]).

%% @doc The public API. `default' takes every key the module does not
%% export; `excludes' keeps the core message keys with `message@1.0'.
-spec device_info(term()) -> #{ default := fun(), excludes := [binary()] }.
device_info(_Opts) ->
    #{
        default => fun handle/4,
        excludes => [<<"keys">>, <<"set">>, <<"id">>, <<"commit">>]
    }.

%% @doc Report that the device is up.
-spec status(
    #{ _ => _ },
    #{ _ => _ },
    #{ _ => _ }
) -> {ok, binary()}.
status(_Base, _Req, _Opts) ->
    {ok, <<"ok">>}.

%% @doc Answer a key the device has no function for.
-spec handle(
    binary(),
    #{ _ => _ },
    #{ _ => _ },
    #{ _ => _ }
) -> {ok, binary()}.
handle(Key, _Base, _Req, _Opts) ->
    {ok, <<"fallback: ", Key/binary>>}.

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

status_test() ->
    ?assertEqual({ok, <<"ok">>}, status(#{}, #{}, #{})).

handle_test() ->
    ?assertEqual({ok, <<"fallback: anything">>}, handle(<<"anything">>, #{}, #{}, #{})).

resolve_status_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"{{device}}">> },
    Req = #{ <<"path">> => <<"status">> },
    ?assertEqual({ok, <<"ok">>}, hb_ao:resolve(Base, Req, #{})).

resolve_fallback_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"{{device}}">> },
    Req = #{ <<"path">> => <<"anything">> },
    ?assertEqual({ok, <<"fallback: anything">>}, hb_ao:resolve(Base, Req, #{})).

-endif.
