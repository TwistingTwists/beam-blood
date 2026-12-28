%% I7, I11. Build native.c and set NATIVE as in compare.py. Run with
%% -s down_order start. A single mailbox records the local monitor walk.
-module(down_order).
-export([start/0]).

start() ->
    native:loaded(),
    process_flag(trap_exit, true),
    [check(How) || How <- [normal, signal, kill, exception]],
    ok.

check(How) ->
    Parent = self(),
    P = spawn_link(fun() ->
        register(down_target, self()),
        ets:new(down_table, [named_table]),
        Parent ! ready,
        receive stop -> ok; fail -> error(failed) end
    end),
    receive ready -> ok end,
    A = monitor(process, P),
    {0, Resource} = native:watch(P),
    B = monitor(process, P),
    case How of
        normal -> P ! stop;
        signal -> exit(P, signalled);
        kill -> exit(P, kill);
        exception -> P ! fail
    end,
    {'EXIT', P, Reason} = next(),
    undefined = whereis(down_target),
    undefined = ets:info(down_table),
    false = is_process_alive(P),
    {'DOWN', A, process, P, Reason} = next(),
    {down, 5, P, 0, _} = next(),
    {'DOWN', B, process, P, Reason} = next(),
    1 = native:unwatch(Resource),
    erlang:display({How, ok}).

next() -> receive Message -> Message end.
