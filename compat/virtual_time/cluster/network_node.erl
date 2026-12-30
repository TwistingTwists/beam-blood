%% One invocation per simulated node incarnation. The driver compiles a
%% trusted list of {local elapsed milliseconds, write ID} into each script.
-module(network_node).
-export([sender/0, replica/0]).

sender() -> run(send, ?SCRIPT, []).
replica() -> run(apply_write, ?SCRIPT, []).

run(_, [], Seen) ->
    erlang:display({state, lists:reverse(Seen)}),
    0;
run(Kind, [{At, Id} | Rest], Seen) ->
    Delay = At - erlang:monotonic_time(millisecond),
    receive after Delay -> ok end,
    self() ! {Kind, Id},
    receive
        {Kind, Id} ->
            erlang:display({Kind, Id, erlang:monotonic_time(millisecond),
                            erlang:system_time(millisecond)}),
            run(Kind, Rest, [Id | Seen])
    end.
