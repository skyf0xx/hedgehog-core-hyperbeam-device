%%% @doc The `{{device}}' device: a fixed set of keys, one function each.
%%%
%%% Replace this text with the public device specification. The Forge
%%% publishes this top-level doc block as the Device-Specification body,
%%% and a node renders it as the device's documentation.
%%%
%%% Keys:
%%% <ul>
%%%   <li>`echo': return the request's `input' (or its `body').</li>
%%%   <li>`reverse': return the request's `input' reversed.</li>
%%% </ul>
-module(dev_{{module}}).
-export([device_info/1, echo/3, reverse/3]).

%% @doc The public API: the keys a caller may use.
-spec device_info(term()) -> #{ exports := [binary()] }.
device_info(_Opts) ->
    #{ exports => [<<"echo">>, <<"reverse">>] }.

%% @doc Return the request's `input', or its `body' if no input is set.
-spec echo(
    #{ _ => _ },
    #{ input => binary(), body => binary(), _ => _ },
    #{ _ => _ }
) -> {ok, binary()}.
echo(_Base, Req, Opts) ->
    Default = hb_maps:get(<<"body">>, Req, <<>>, Opts),
    {ok, hb_maps:get(<<"input">>, Req, Default, Opts)}.

%% @doc Return the request's `input' reversed.
-spec reverse(
    #{ _ => _ },
    #{ input => binary(), _ => _ },
    #{ _ => _ }
) -> {ok, binary()}.
reverse(_Base, Req, Opts) ->
    Input = hb_maps:get(<<"input">>, Req, <<>>, Opts),
    {ok, list_to_binary(lists:reverse(binary_to_list(Input)))}.

-ifdef(TEST).
-include_lib("eunit/include/eunit.hrl").

echo_test() ->
    Req = #{ <<"input">> => <<"hello">> },
    ?assertEqual({ok, <<"hello">>}, echo(#{}, Req, #{})).

reverse_test() ->
    Req = #{ <<"input">> => <<"abc">> },
    ?assertEqual({ok, <<"cba">>}, reverse(#{}, Req, #{})).

resolve_echo_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"{{device}}">> },
    Req = #{ <<"path">> => <<"echo">>, <<"input">> => <<"hello">> },
    ?assertEqual({ok, <<"hello">>}, hb_ao:resolve(Base, Req, #{})).

resolve_reverse_test() ->
    hb:init(),
    Base = #{ <<"device">> => <<"{{device}}">> },
    Req = #{ <<"path">> => <<"reverse">>, <<"input">> => <<"abc">> },
    ?assertEqual({ok, <<"cba">>}, hb_ao:resolve(Base, Req, #{})).

-endif.
