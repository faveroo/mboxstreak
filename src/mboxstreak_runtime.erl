-module(mboxstreak_runtime).
-export([is_local/1, depth/1, now_ms/0]).

is_local(Pid) -> node(Pid) =:= node().

depth(Pid) when node(Pid) =:= node() ->
    case erlang:process_info(Pid, message_queue_len) of
        {message_queue_len, Length} -> {some, Length};
        undefined -> none
    end.

now_ms() -> erlang:monotonic_time(millisecond).
