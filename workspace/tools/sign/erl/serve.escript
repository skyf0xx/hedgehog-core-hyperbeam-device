#!/usr/bin/env escript
%%! -noshell
%% serve.escript: start the signing page server.
%%   escript serve.escript <project-root> <session-dir> [port]
main([Root, Out | Rest]) ->
    Port = case Rest of [P] -> list_to_integer(P); _ -> 8780 end,
    ok = sign_http:start(list_to_binary(Root), Out, Port),
    receive never -> ok end;
main(_) ->
    io:format(standard_error, "usage: serve.escript <project-root> <session-dir> [port]~n", []),
    halt(2).
