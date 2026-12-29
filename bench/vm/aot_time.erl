-module(aot_time).
-export([start/0]).

start() ->
    run(sum, fun() -> aot_probe:sum(1000000, 0) end),
    run(tree, fun() -> aot_probe:tree(34) end),
    0.

run(Name, F) ->
    F(),
    Start = erlang:monotonic_time(nanosecond),
    Answer = F(),
    Stop = erlang:monotonic_time(nanosecond),
    erlang:display({Name, (Stop - Start) div 1000, Answer}).
