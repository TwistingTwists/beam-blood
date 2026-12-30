%% Time only the replies. Check that skipped messages are still in FIFO order.
-module(mailbox_depth).
-export([start/0]).

start() ->
    P = spawn(fun echo/0),
    2000 = replies(P, 2000, 0),
    lists:foreach(fun(D) -> measure(P, D) end, [0, 10, 1000, 10000, 10000, 1000, 10, 0]),
    P ! stop,
    0.

measure(P, D) ->
    fill(D),
    T = erlang:monotonic_time(nanosecond),
    2000 = replies(P, 2000, 0),
    Elapsed = erlang:monotonic_time(nanosecond) - T,
    drain(D),
    erlang:display({depth, D, Elapsed div 1000}).

echo() ->
    receive
        {From, X} -> From ! {self(), X}, echo();
        stop -> ok
    end.

replies(_, 0, Total) -> Total;
replies(P, N, Total) ->
    P ! {self(), 1},
    receive {From, X} when From =:= P -> replies(P, N - 1, Total + X) end.

fill(0) -> ok;
fill(N) -> self() ! {litter, N}, fill(N - 1).

drain(0) -> ok;
drain(N) ->
    receive
        {litter, N} -> drain(N - 1);
        Unexpected -> erlang:error({unexpected, Unexpected})
    end.
