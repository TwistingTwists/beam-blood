%% `erl ... -run bench main WORKLOAD key=value ...`: the BEAM's side of the benchmarks.
%%
%% Speaks the line protocol of ../README.md. Each workload has the shape of the function of the same
%% name in ../host.blood, and the actors are in bench_actors.erl. Lines are collected in the process
%% dictionary and written at a mark or at the end, so printing never falls inside a timed region.
-module(bench).
-export([main/1, now_ns/0]).

now_ns() -> erlang:monotonic_time(nanosecond).

main([Workload | Words]) ->
    Args = maps:from_list([key_value(W) || W <- Words]),
    %% The host process keeps lists of addresses. Its heap is made large enough to hold them, because
    %% collecting the harness's own bookkeeping is not what is measured. For `memory` it keeps none.
    Heap = case Workload of
               "memory" -> 233;
               _ -> 100000 + 10 * max(num(n, Args, 0), num(live, Args, 0))
           end,
    {_, Ref} = spawn_opt(fun() -> run(Workload, Args) end, [monitor, {min_heap_size, Heap}]),
    receive
        {'DOWN', Ref, process, _, normal} -> halt(0);
        {'DOWN', Ref, process, _, Reason} ->
            io:format(standard_error, "bench: ~p~n", [Reason]),
            halt(1)
    end.

run(Workload, Args) ->
    clock(),
    case Workload of
        "lifecycle" -> lifecycle(Args);
        "memory" -> memory(Args);
        "ping" -> volley(Args, ping);
        "ring" -> ring(Args);
        "large" -> volley(Args, large);
        "crowd" -> crowd(Args);
        "recovery" -> recovery(Args);
        "churn" -> churn(Args)
    end,
    mark("end"),
    say("done~n", []),
    flush().

%% ---- protocol

key_value(W) ->
    [K, V] = string:split(W, "="),
    {list_to_atom(K), V}.

num(K, Args) -> list_to_integer(maps:get(K, Args)).
num(K, Args, Default) -> case Args of #{K := V} -> list_to_integer(V); _ -> Default end.

say(Format, Values) ->
    put(out, [io_lib:format(Format, Values) | case get(out) of undefined -> []; L -> L end]).

flush() ->
    case erase(out) of
        undefined -> ok;
        Lines -> io:put_chars(lists:reverse(Lines))
    end.

info(Name, V) -> say("info ~s ~b~n", [Name, V]).
check(Name, V) -> say("check ~s ~b~n", [Name, V]).
lcg(Seed, Count, X) -> say("lcg ~b ~b ~b~n", [Seed, Count, X]).
value(Name, Unit, Total, Per) -> say("value ~s ~s ~b ~b~n", [Name, Unit, Per, Total]).
dist(Name, Unit, Per, Samples) ->
    say("dist ~s ~s ~b~s~n", [Name, Unit, Per, [[$\s, integer_to_list(S)] || S <- Samples]]).

%% Stops until the driver has read this process's memory footprint from outside.
mark(Label) ->
    say("mark ~s~n", [Label]),
    flush(),
    io:get_line(""),
    ok.

clock() ->
    First = now_ns(),
    {Last, Step} = clock(100000, First, 1 bsl 50),
    info("clock_step_ns", Step),
    info("clock_read_ps", (Last - First) * 1000 div 100000).

clock(0, Last, Step) -> {Last, Step};
clock(N, Last, Step) ->
    case now_ns() of
        Now when Now > Last -> clock(N - 1, Now, min(Step, Now - Last));
        Now -> clock(N - 1, Now, Step)
    end.

%% ---- 1 and 3: creation and termination

lifecycle(Args) ->
    N = num(n, Args),
    Before = erlang:system_info(process_count),
    [begin
         Pids = spawn_idle(200, plain),
         sync(lists:last(Pids)),
         [P ! stop || P <- Pids],
         gone(Before)
     end || _ <- [1, 2, 3]],
    [begin
         %% At high priority the spawner is not interleaved with the processes it starts, so the first
         %% number is spawning alone. The second includes their first run, as it does for Blood.
         process_flag(priority, high),
         T0 = now_ns(),
         Pids = spawn_idle(N, plain),
         T1 = now_ns(),
         process_flag(priority, normal),
         Last = lists:last(Pids),
         sync(Last),
         T2 = now_ns(),
         value("spawn_" ++ How, "ns", T1 - T0, N),
         value("spawn_and_start_" ++ How, "ns", T2 - T0, N),
         check("live_" ++ How, erlang:system_info(process_count) - Before),
         T3 = now_ns(),
         case How of
             "cold" -> [P ! stop || P <- Pids];
             "warm" -> [exit(P, kill) || P <- Pids]
         end,
         gone(Before),
         T4 = now_ns(),
         value(case How of "cold" -> "stop_by_message"; "warm" -> "kill" end, "ns", T4 - T3, N)
     end || How <- ["cold", "warm"]],
    check("live_after", erlang:system_info(process_count) - Before).

%% In order of creation.
spawn_idle(N, Mode) -> spawn_idle(1, N, Mode).
spawn_idle(I, N, _) when I > N -> [];
spawn_idle(I, N, Mode) -> [bench_actors:spawn_idle(I, Mode) | spawn_idle(I + 1, N, Mode)].

%% With one scheduler the run queue is first in, first out, so when the last process created has
%% answered, all the others have run. With several schedulers this is only nearly so.
sync(Last) ->
    Last ! {up, self()},
    receive up -> ok end.

gone(Before) ->
    case erlang:system_info(process_count) of
        N when N =< Before -> ok;
        _ -> erlang:yield(), gone(Before)
    end.

%% ---- 2: footprint of idle processes

memory(Args) ->
    N = num(n, Args),
    Mode = list_to_atom(maps:get(mode, Args)),
    Before = erlang:system_info(process_count),
    First = bench_actors:spawn_idle(0, Mode),
    sync(First),
    First ! stop,
    gone(Before),
    erlang:garbage_collect(),
    Own = erlang:memory(processes),
    mark("base"),
    Last = spawn_only(N, Mode, none),
    sync(Last),
    erlang:garbage_collect(),
    mark("full"),
    value("own_accounting", "B", erlang:memory(processes) - Own, N),
    {memory, One} = process_info(Last, memory),
    info("process_bytes", One),
    check("live", erlang:system_info(process_count) - Before).

%% Keeps no address but the last, so the difference between the marks is the processes alone.
spawn_only(0, _, Last) -> Last;
spawn_only(I, Mode, _) -> spawn_only(I - 1, Mode, bench_actors:spawn_idle(I, Mode)).

%% ---- 4 and 6: two processes and one message

volley(Args, What) ->
    Sends = num(sends, Args),
    Batches = num(batches, Args),
    Host = self(),
    Rows = case What of ping -> none; large -> rows(maps:get(kind, Args), num(rows, Args)) end,
    One = bench_actors:spawn_player(What, Host),
    Two = bench_actors:spawn_player(What, Host),
    case num(idle, Args) of
        0 -> ok;
        Idle -> sync(spawn_only(Idle, plain, none))
    end,
    Message = case What of
                  ping -> {ball, Sends - 1, Two};
                  large -> {crate, Sends - 1, Two, Rows}
              end,
    %% The first tenth warms the caches and the heaps and is not reported.
    Warm = Batches div 10 + 1,
    [batch(One, Message) || _ <- lists:seq(1, Warm)],
    Samples = [batch(One, Message) || _ <- lists:seq(1, Batches)],
    dist("one_way_batch_mean", "ns", Sends, Samples),
    case maps:get(kind, Args, "ping") of
        %% The term stays where it is: a literal is sent as a pointer. The message around it is copied.
        "literal" -> value("message_copied", "B", 8 * erts_debug:flat_size({crate, 1, Two, []}), 1);
        _ -> value("message_copied", "B", 8 * erts_debug:flat_size(Message), 1)
    end,
    case Rows of
        none -> ok;
        <<_/binary>> -> info("payload_bytes", byte_size(Rows));
        [_ | _] -> info("payload_bytes", 8 * erts_debug:flat_size(Rows))
    end,
    {total_heap_size, Words} = process_info(One, total_heap_size),
    info("receiver_heap_bytes", 8 * Words),
    One ! {seen, Host},
    Two ! {seen, Host},
    Total = receive {seen, A} -> receive {seen, B} -> A + B end end,
    check("seen", Total).

batch(One, Message) ->
    T0 = now_ns(),
    One ! Message,
    receive landed -> now_ns() - T0 end.

rows("binary", N) -> << <<(I + 1):64, (I * 7):64, (1 - I rem 2):64>> || I <- lists:seq(0, N - 1) >>;
rows("literal", N) ->
    persistent_term:put(rows, rows("list", N)),
    persistent_term:get(rows);
rows("list", N) -> [{I + 1, I * 7, I rem 2 =:= 0} || I <- lists:seq(0, N - 1)].

%% ---- 5: ring

minstd(X) -> X * 48271 rem 2147483647.

ring_order(N, Shuffled) ->
    {Keyed, _} = lists:mapfoldl(
                   fun(I, X) ->
                           X1 = minstd(X),
                           {{case Shuffled of 1 -> X1; 0 -> I end, I}, X1}
                   end, 1, lists:seq(0, N - 1)),
    [I || {_, I} <- lists:sort(Keyed)].

ring(Args) ->
    N = num(n, Args),
    Hops = num(hops, Args),
    Host = self(),
    Pids = [bench_actors:spawn_node(I, Host) || I <- lists:seq(0, N - 1)],
    Tuple = list_to_tuple(Pids),
    [FirstId | _] = Order = ring_order(N, num(shuffled, Args)),
    ring_link(Order, element(FirstId + 1, Tuple), Tuple),
    %% Against the direction of travel, so that tokens do not bunch up: see `ring` in ../host.blood.
    Starts = lists:reverse([element(I + 1, Tuple) || I <- Order]),
    sync(lists:last(Pids)),
    Total = lists:sum(
              [begin
                   %% Round 0 is the warm-up.
                   H = case Round of 0 -> 2; _ -> Hops end,
                   T0 = now_ns(),
                   [P ! {token, H, 0} || P <- Starts],
                   Sum = ring_end(N, 0),
                   T1 = now_ns(),
                   Round > 0 andalso value("message", "ns", T1 - T0, N * (H + 2)),
                   Sum
               end || Round <- lists:seq(0, num(rounds, Args))]),
    check("token_sum", Total).

ring_link([Id], First, Tuple) -> element(Id + 1, Tuple) ! {next, First};
ring_link([Id | [Next | _] = Rest], First, Tuple) ->
    element(Id + 1, Tuple) ! {next, element(Next + 1, Tuple)},
    ring_link(Rest, First, Tuple).

ring_end(0, Sum) -> Sum;
ring_end(N, Sum) -> receive {token, _, S} -> ring_end(N - 1, Sum + S) end.

%% ---- 7 and 8: small processes among greedy ones

crowd(Args) ->
    Work = num(work, Args),
    Measure = maps:get(measure, Args),
    %% `high` lets the small processes and the prober overtake the greedy ones. Blood's runtime has no
    %% priorities, so this is measured apart.
    Priority = list_to_atom(maps:get(priority, Args)),
    Targets = [bench_actors:spawn_small(Priority) || _ <- lists:seq(1, num(small, Args))],
    Hogs = [bench_actors:spawn_greedy(I, Work) || I <- lists:seq(1, num(greedy, Args))],
    Prober = bench_actors:spawn_prober(Priority, self(), Targets, num(burst, Args), num(samples, Args), Measure),
    timer:sleep(20),
    Units = lists:sum([C || {C, _} <- work(Hogs, work)]),
    T0 = now_ns(),
    Prober ! start,
    Samples = receive {samples, S} -> S end,
    Done = work(Hogs, finish),
    %% After the answers: a greedy process answers only where a step ends.
    T1 = now_ns(),
    dist(Measure, "ns", 1, Samples),
    check("samples", length(Samples)),
    %% Below 20 ms the counts, which move a step at a time, are too coarse to divide by.
    T1 - T0 > 20000000 andalso
        value("greedy_iteration", "ns", T1 - T0, max(1, lists:sum([C || {C, _} <- Done]) - Units)),
    [lcg(I, C, X) || {I, {C, X}} <- lists:enumerate(Done)].

work(Hogs, Ask) ->
    [H ! {Ask, self()} || H <- Hogs],
    [receive {work, H, C, X} -> {C, X} end || H <- Hogs].

%% ---- 9: supervisor

recovery(Args) ->
    %% A crash is reported through `logger`. Printing is not recovery, so the reports are switched off.
    logger:set_primary_config(level, none),
    Restarts = num(restarts, Args),
    Prober = bench_actors:spawn_breaker(self(), num(children, Args), Restarts),
    T0 = now_ns(),
    {ok, _} = supervisor:start_link(bench_sup, {num(children, Args), Restarts, Prober}),
    Samples = receive {samples, S} -> S end,
    T1 = now_ns(),
    dist("recovery", "ns", 1, Samples),
    value("restart_cycle", "ns", T1 - T0, Restarts),
    check("restarts", length(Samples)).

%% ---- 10: churn

churn(Args) ->
    Live = num(live, Args),
    Generations = num(generations, Args),
    Before = erlang:system_info(process_count),
    [bench_actors:spawn_link_of_chain(self()) || _ <- lists:seq(1, Live)],
    Born = churn(0, num(segments, Args), Live, Generations, held(Live, [], 0)),
    check("born", Born),
    check("live", erlang:system_info(process_count) - Before).

churn(Segment, Segments, _, _, {_, Born}) when Segment > Segments -> Born;
churn(Segment, Segments, Live, Generations, {Ends, Born}) ->
    erlang:garbage_collect(),
    mark("segment-" ++ integer_to_list(Segment)),
    T0 = now_ns(),
    [P ! {go, Generations} || P <- Ends],
    {_, Born1} = Next = held(Live, [], Born),
    T1 = now_ns(),
    Segment > 0 andalso value("spawn_and_finish", "ns", T1 - T0, Live * Generations),
    _ = Born1,
    churn(Segment + 1, Segments, Live, Generations, Next).

held(0, Ends, Born) -> {Ends, Born};
held(N, Ends, Born) -> receive {held, P, C} -> held(N - 1, [P | Ends], Born + C) end.
