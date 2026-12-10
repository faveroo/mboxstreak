-module(fixture).
-export([worker/0, enqueue/2, drain/1, stop/1, remote_pid/0]).

worker() -> spawn(fun loop/0).

%% The worker selectively accepts controls so queued work stays resident until drain/1.
loop() ->
    receive {drain, From, Ref} -> drain_items(), From ! Ref, loop() end.

drain_items() ->
    receive sample_item -> drain_items() after 0 -> ok end.

enqueue(Pid, Count) ->
    lists:foreach(fun(_) -> Pid ! sample_item end, lists:seq(1, Count)),
    nil.

drain(Pid) ->
    Ref = make_ref(), Pid ! {drain, self(), Ref},
    receive Ref -> nil after 2000 -> error(drain_timeout) end.

stop(Pid) ->
    Ref = monitor(process, Pid), exit(Pid, kill),
    receive {'DOWN', Ref, process, Pid, _} -> nil after 2000 -> error(stop_timeout) end.

%% Fixed test-only external PID. Constructing the term establishes no distributed connection.
remote_pid() ->
    Name = <<"fixture@invalid">>,
    binary_to_term(<<131, 88, 119, (byte_size(Name)), Name/binary, 1:32, 0:32, 0:32>>).
