#!/usr/bin/env escript
%%! -noshell
%% prepare.escript: package a device project with the Forge and write the
%% UNSIGNED ANS-104 items to sign (JSON: {data, tags, target, anchor} per item).
%%
%%   ERL_LIBS=<project>/_build/default/lib:<project>/_build/default/plugins \
%%     escript prepare.escript <project-root> <session-dir> wave1
%%   ... prepare.escript <project-root> <session-dir> wave2     (needs wave 1 signed)
%%
%% wave1 writes <session-dir>/wave1.json (specifications). wave2 reads the
%% spec IDs of the verified wave-1 items and writes wave2.json
%% (implementations and recipes).
main([Root, Out, "wave1"]) ->
    Ctx = hb_sign_flow:init(list_to_binary(Root), Out),
    {ok, Batches} = hb_sign_flow:wave(Ctx, 1),
    report(1, Batches);
main([Root, Out, "wave2"]) ->
    Ctx = hb_sign_flow:init(list_to_binary(Root), Out),
    {ok, Batches} = hb_sign_flow:wave(Ctx, 2, hb_sign_flow:spec_ids(Ctx)),
    report(2, Batches);
main(_) ->
    io:format(standard_error, "usage: prepare.escript <project-root> <session-dir> wave1|wave2~n", []),
    halt(2).

report(W, Batches) ->
    io:format("wave ~p: ~p batch(es)~n~s", [W, length(Batches), hb_sign_flow:describe(Batches)]),
    halt(0).
