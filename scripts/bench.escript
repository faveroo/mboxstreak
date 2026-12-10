#!/usr/bin/env escript
%%! -noshell +S 2:2
-mode(compile).
main([]) ->
    code:add_paths(filelib:wildcard("build/dev/erlang/*/ebin")),
    {ok, Policy} = 'mboxstreak@policy':new(5, 25, 3, 2, 10, 100),
    %% Load the module before measuring initialization in a running application.
    _ = mboxstreak:new(Policy),
    {InitUs, Empty} = timer:tc(mboxstreak, new, [Policy]),
    Pids = [spawn(fun() -> receive stop -> ok end end) || _ <- lists:seq(1,128)],
    Watch = lists:foldl(fun({N,P}, W) ->
        {ok, Next} = mboxstreak:add(W, integer_to_binary(N), P), Next
    end, Empty, lists:enumerate(Pids)),
    io:format("OTP ~s, schedulers ~B, warm new ~B us~n",
        [erlang:system_info(otp_release),erlang:system_info(schedulers_online),InitUs]),
    try
        run(idle, Watch),
        [P ! work || P <- Pids, _ <- lists:seq(1,64)],
        run(backlogged, Watch)
    after [P ! stop || P <- Pids] end.

run(Label, Watch) ->
    {Warm,_} = sweeps(20,0,Watch,[]),
    {CpuBefore,_} = erlang:statistics(runtime),
    {Last,Times} = sweeps(500,200,Warm,[]),
    {CpuAfter,_} = erlang:statistics(runtime),
    Sorted = lists:sort(Times),
    Bytes = erts_debug:flat_size(Last) * erlang:system_info(wordsize),
    io:format("~p: 500 x 128; p50 ~B us; p95 ~B us; ~B observations/s; mean VM CPU ~.4f ms/sweep; flat watch ~B bytes~n",
        [Label,lists:nth(250,Sorted),lists:nth(475,Sorted),
         500*128*1000000 div max(1,lists:sum(Times)),(CpuAfter-CpuBefore)/500,Bytes]).

sweeps(0,_,Watch,Times) -> {Watch,Times};
sweeps(Left,Time,Watch,Times) ->
    {Us,{Next,_}} = timer:tc(mboxstreak,sample_at,[Watch,Time]),
    sweeps(Left-1,Time+10,Next,[Us|Times]).
