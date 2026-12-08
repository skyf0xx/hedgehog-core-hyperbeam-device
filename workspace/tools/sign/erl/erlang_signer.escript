#!/usr/bin/env escript
%%! -noshell
%% erlang_signer.escript: signs a prepared wave with a throwaway key through
%% HyperBEAM's own ar_bundles (a second stand-in for the wallet, used to
%% debug the checks without a browser), then submits it to the flow.
%%   escript erlang_signer.escript <project-root> <session-dir> <wave>
-include_lib("hb/include/hb.hrl").
main([Root, Out, WaveS]) ->
    W = list_to_integer(WaveS),
    Ctx = hb_sign_flow:init(list_to_binary(Root), Out),
    {ok, Batches} = file:read_file(filename:join(Out, "wave" ++ WaveS ++ ".bin")),
    Wallet = persistent_wallet(Out),
    lists:foreach(fun({I, B}) ->
        Raws = [ ar_bundles:serialize(ar_bundles:sign_item(
                     (maps:get(tx, E))#tx{ format = ans104 }, Wallet)) || E <- B ],
        io:format("batch ~p: ~p~n", [I, hb_sign_flow:submit(Ctx, W, I, Raws)])
    end, lists:zip(lists:seq(0, length(binary_to_term(Batches)) - 1), binary_to_term(Batches))),
    case W of
        2 -> io:format("finish: ~p~n", [hb_sign_flow:finish(Ctx)]);
        _ -> ok
    end,
    halt(0).

persistent_wallet(Out) ->
    P = filename:join(Out, "erlang-test-wallet.bin"),
    case file:read_file(P) of
        {ok, B} -> binary_to_term(B);
        _ -> W = ar_wallet:new(), ok = file:write_file(P, term_to_binary(W)), W
    end.
