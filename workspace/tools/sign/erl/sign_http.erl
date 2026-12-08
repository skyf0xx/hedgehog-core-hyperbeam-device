%%% @doc Local HTTP server for the signing page. Static files from web/, and a
%%% small JSON API over `hb_sign_flow'. Bound inside the dev container; the
%%% container publishes the port on the host's loopback only.
-module(sign_http).
-export([start/3, init/2]).

-define(MAX_BODY, 64 * 1024 * 1024).

start(Root, Out, Port) ->
    {ok, _} = application:ensure_all_started(cowboy),
    Ctx = hb_sign_flow:init(Root, Out),
    persistent_term:put(sign_ctx, Ctx),
    Dispatch = cowboy_router:compile([{'_', [{'_', ?MODULE, #{ web => "/work/tools/sign/web" }}]}]),
    {ok, _} = cowboy:start_clear(sign_http, [{port, Port}],
        #{ env => #{ dispatch => Dispatch },
           request_timeout => 600000, idle_timeout => 600000 }),
    ok = log("listening on ~p, project ~s, session ~s", [Port, Root, Out]).

init(Req0, State) ->
    Method = cowboy_req:method(Req0),
    Path = cowboy_req:path(Req0),
    Req = try route(Method, Path, Req0, State)
          catch Class:Reason:St ->
              log("~s ~s crashed: ~p:~p ~p", [Method, Path, Class, Reason, hd(St)]),
              reply(500, #{ <<"error">> => iolist_to_binary(io_lib:format("~p", [{Class, Reason}])) }, Req0)
          end,
    {ok, Req, State}.

ctx() -> persistent_term:get(sign_ctx).

route(<<"GET">>, <<"/">>, Req, #{ web := Web }) -> file(Web ++ "/sign.html", Req);
route(<<"GET">>, <<"/sign.js">>, Req, #{ web := Web }) -> file(Web ++ "/sign.js", Req);
route(<<"GET">>, <<"/test-signer.js">>, Req, #{ web := Web }) -> file(Web ++ "/test-signer.js", Req);
route(<<"GET">>, <<"/api/state">>, Req, _) ->
    Bundler = os:getenv("HB_BUNDLER", "http://hbx-bundler:8734"),
    reply(200, (hb_sign_flow:state(ctx()))#{
        bundler => list_to_binary(Bundler),
        public => not hb_sign_flow:is_local_bundler(Bundler) }, Req);
route(<<"GET">>, <<"/api/wave/", N/binary>>, Req, _) ->
    wave(binary_to_integer(N), Req);
route(<<"POST">>, <<"/api/wave/", Rest/binary>>, Req, _) ->
    [W, <<"batch">>, B] = binary:split(Rest, <<"/">>, [global]),
    submit(binary_to_integer(W), binary_to_integer(B), Req);
route(<<"POST">>, <<"/api/log">>, Req, _) ->
    case same_origin(Req) of
        false -> reply(403, #{ <<"error">> => <<"origin">> }, Req);
        true ->
            {ok, Body, Req1} = cowboy_req:read_body(Req, #{ length => 1048576 }),
            log("page: ~s", [Body]),
            reply(200, #{ <<"ok">> => true }, Req1)
    end;
route(_, _, Req, _) ->
    reply(404, #{ <<"error">> => <<"not found">> }, Req).

wave(1, Req) ->
    Ctx = ctx(),
    global:trans({sign_flow, self()}, fun() ->
        case filelib:is_file(filename:join(maps:get(out, Ctx), "wave1.json")) of
            true -> ok;
            false -> {ok, _} = hb_sign_flow:wave(Ctx, 1)
        end
    end),
    wave_file(1, Req);
wave(2, Req) ->
    Ctx = ctx(),
    #{ wave1_batches := N1, wave1_done := D1 } = hb_sign_flow:state(Ctx),
    case N1 =/= null andalso D1 =:= N1 of
        false -> reply(409, #{ <<"error">> => <<"wave 1 is not signed yet">> }, Req);
        true ->
            global:trans({sign_flow, self()}, fun() ->
                case filelib:is_file(filename:join(maps:get(out, Ctx), "wave2.json")) of
                    true -> ok;
                    false -> {ok, _} = hb_sign_flow:wave(Ctx, 2, hb_sign_flow:spec_ids(Ctx))
                end
            end),
            wave_file(2, Req)
    end;
wave(_, Req) -> reply(404, #{ <<"error">> => <<"no such wave">> }, Req).

wave_file(N, Req) ->
    {ok, Bin} = file:read_file(filename:join(maps:get(out, ctx()),
                                             "wave" ++ integer_to_list(N) ++ ".json")),
    raw(200, <<"application/json">>, Bin, Req).

submit(W, B, Req) ->
    case same_origin(Req) of
        false -> reply(403, #{ <<"error">> => <<"origin">> }, Req);
        true ->
            {ok, Body, Req1} = read_all(Req, <<>>),
            #{ <<"items">> := Items } = json:decode(Body),
            Raws = [ base64:decode(I) || I <- Items ],
            Ctx = ctx(),
            case global:trans({sign_flow, self()}, fun() -> hb_sign_flow:submit(Ctx, W, B, Raws) end) of
                {ok, Rec} ->
                    log("wave ~p batch ~p verified: ~p", [W, B, [maps:get(id, I) || I <- maps:get(items, Rec)]]),
                    after_submit(Ctx, W, Rec, Req1);
                {error, Why} ->
                    log("wave ~p batch ~p REJECTED: ~p", [W, B, Why]),
                    reply(422, #{ <<"ok">> => false,
                                  <<"reasons">> => iolist_to_binary(io_lib:format("~p", [Why])) }, Req1)
            end
    end.

after_submit(Ctx, W, Rec, Req) ->
    S = hb_sign_flow:state(Ctx),
    Ids = [ #{ <<"label">> => maps:get(label, I), <<"id">> => maps:get(id, I) }
            || I <- maps:get(items, Rec) ],
    Base = #{ <<"ok">> => true, <<"ids">> => Ids, <<"signer">> => maps:get(signer, Rec) },
    case W of
        1 ->
            Done = maps:get(wave1_done, S) =:= maps:get(wave1_batches, S),
            reply(200, Base#{ <<"wave_done">> => Done,
                              <<"next_wave">> => case Done of true -> 2; false -> null end }, Req);
        2 ->
            Done = maps:get(wave2_done, S) =:= maps:get(wave2_batches, S),
            case Done of
                false -> reply(200, Base#{ <<"wave_done">> => false }, Req);
                true ->
                    case hb_sign_flow:finish(Ctx) of
                        {ok, Result} ->
                            log("uploaded: ~s", [json:encode(Result)]),
                            reply(200, Base#{ <<"wave_done">> => true, <<"result">> => Result }, Req);
                        {error, Why} ->
                            log("upload failed: ~p", [Why]),
                            reply(502, #{ <<"ok">> => false,
                                          <<"reasons">> => iolist_to_binary(io_lib:format("~p", [Why])) }, Req)
                    end
            end
    end.

%% POSTs must come from this server's own pages (the origin is localhost or
%% 127.0.0.1 on this port), which also forces other sites through a CORS
%% preflight they cannot pass.
same_origin(Req) ->
    case cowboy_req:header(<<"origin">>, Req) of
        undefined -> false;
        O -> lists:member(O, [<<"http://localhost:8780">>, <<"http://127.0.0.1:8780">>])
    end.

read_all(Req, Acc) ->
    case cowboy_req:read_body(Req, #{ length => 8 * 1024 * 1024, period => 60000 }) of
        {ok, Data, Req1} -> {ok, <<Acc/binary, Data/binary>>, Req1};
        {more, Data, Req1} ->
            case byte_size(Acc) + byte_size(Data) > ?MAX_BODY of
                true -> erlang:error(body_too_large);
                false -> read_all(Req1, <<Acc/binary, Data/binary>>)
            end
    end.

file(Path, Req) ->
    {ok, Bin} = file:read_file(Path),
    Type = case filename:extension(Path) of
        ".html" -> <<"text/html; charset=utf-8">>;
        ".js" -> <<"text/javascript; charset=utf-8">>
    end,
    raw(200, Type, Bin, Req).

reply(Code, Map, Req) -> raw(Code, <<"application/json">>, json:encode(Map), Req).

raw(Code, Type, Body, Req) ->
    cowboy_req:reply(Code, #{ <<"content-type">> => Type, <<"cache-control">> => <<"no-store">> },
                     Body, Req).

log(Fmt, Args) ->
    Line = io_lib:format("~s " ++ Fmt ++ "~n", [stamp() | Args]),
    io:put_chars(Line),
    case filelib:is_dir(out_dir()) of
        true -> file:write_file(filename:join(out_dir(), "server.log"), Line, [append]);
        false -> ok
    end.

out_dir() -> try maps:get(out, persistent_term:get(sign_ctx)) catch _:_ -> "/work/out/sign" end.

stamp() -> calendar:system_time_to_rfc3339(erlang:system_time(second)).
