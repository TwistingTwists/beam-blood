%% The processes of the benchmarks, written the plainest way: a receive loop and `!`. No gen_server,
%% whose calls would add a monitor, a reference and a reply to every exchange.
%%
%% All are started with default options unless a comment says otherwise.
-module(bench_actors).
-export([spawn_idle/2, idle/1, spawn_player/2, spawn_node/2, spawn_small/1, spawn_greedy/2,
         spawn_prober/6, spawn_breaker/3, spawn_child/2, spawn_link_of_chain/1]).

%% ---- idle (1, 2, 3)

spawn_idle(I, plain) -> spawn(fun() -> idle(I) end);
%% Hibernation shrinks the heap to what the state needs: the smallest an idle process can be.
spawn_idle(I, hibernate) -> spawn(fun() -> erlang:hibernate(?MODULE, idle, [I]) end).

idle(Sum) ->
    receive
        {up, From} -> From ! up, idle(Sum);
        stop -> Sum + 1
    end.

%% ---- players (4, 6)

spawn_player(ping, Host) -> spawn(fun() -> player(0, Host) end);
spawn_player(large, Host) -> spawn(fun() -> carrier(0, Host) end).

player(Seen, Host) ->
    receive
        {ball, 0, _} -> Host ! landed, player(Seen + 1, Host);
        {ball, Left, From} -> From ! {ball, Left - 1, self()}, player(Seen + 1, Host);
        {seen, From} -> From ! {seen, Seen}, player(Seen, Host)
    end.

carrier(Sum, Host) ->
    receive
        {crate, Left, From, Rows} ->
            %% One read proves the content arrived, as in Blood.
            Id = case Rows of
                     [{First, _, _} | _] -> First;
                     <<First:64, _/binary>> -> First
                 end,
            case Left of
                0 -> Host ! landed;
                _ -> From ! {crate, Left - 1, self(), Rows}
            end,
            carrier(Sum + Id, Host);
        {seen, From} -> From ! {seen, Sum}, carrier(Sum, Host)
    end.

%% ---- ring (5)

spawn_node(Id, Host) -> spawn(fun() -> node(Id, none, Host) end).

node(Id, Next, Host) ->
    receive
        {token, 0, Sum} -> Host ! {token, 0, Sum + Id}, node(Id, Next, Host);
        {token, Hops, Sum} -> Next ! {token, Hops - 1, Sum + Id}, node(Id, Next, Host);
        {next, Pid} -> node(Id, Pid, Host);
        {up, From} -> From ! up, node(Id, Next, Host)
    end.

%% ---- crowd (7, 8)

spawn_small(Priority) -> spawn_opt(fun small/0, [{priority, Priority}]).

small() ->
    receive {request, Sent, From} -> From ! {reply, Sent, bench:now_ns()}, small() end.

spawn_greedy(Seed, Work) -> spawn(fun() -> greedy(Seed, 0, Work) end).

%% `Work` steps of arithmetic, then a look at the mailbox: the place where a Blood actor's step ends.
%% The scheduler may preempt it anywhere inside, after 4000 function calls.
greedy(X, Count, Work) ->
    X1 = spin(X, Work),
    receive
        {work, From} -> From ! {work, self(), Count + Work, X1}, greedy(X1, Count + Work, Work);
        {finish, From} -> From ! {work, self(), Count + Work, X1}
    after 0 -> greedy(X1, Count + Work, Work)
    end.

spin(X, 0) -> X;
spin(X, N) -> spin(X * 48271 rem 2147483647, N - 1).

%% The heap is large enough to keep the samples without a collection, whose pauses would otherwise be
%% measured as delays although only the harness causes them.
spawn_prober(Priority, Host, Targets, Burst, Want, Measure) ->
    spawn_opt(fun() ->
                      receive start -> ok end,
                      fire(Targets, Targets, Burst, Burst, {Host, Burst, Want, Measure}, [], 0)
              end, [{priority, Priority}, {min_heap_size, 200000 + 40 * Want}]).

fire(Rest, All, 0, Burst, S, Samples, N) -> answers(Rest, All, Burst, S, Samples, N);
fire([], All, Left, Burst, S, Samples, N) -> fire(All, All, Left, Burst, S, Samples, N);
fire([To | Rest], All, Left, Burst, S, Samples, N) ->
    To ! {request, bench:now_ns(), self()},
    fire(Rest, All, Left - 1, Burst, S, Samples, N).

answers(_, _, 0, {Host, _, Want, _}, Samples, N) when N >= Want -> Host ! {samples, Samples};
answers(Rest, All, 0, {_, Burst, _, _} = S, Samples, N) -> fire(Rest, All, Burst, Burst, S, Samples, N);
answers(Rest, All, Open, {_, _, _, Measure} = S, Samples, N) ->
    receive
        {reply, Sent, Got} ->
            Took = case Measure of
                       "round_trip" -> bench:now_ns() - Sent;
                       "delay" -> Got - Sent
                   end,
            answers(Rest, All, Open - 1, S, [Took | Samples], N + 1)
    end.

%% ---- supervised children (9)

spawn_child(Index, Prober) ->
    spawn_link(fun() -> Prober ! {up, Index, self()}, child(Prober) end).

child(Prober) ->
    receive
        crash ->
            Prober ! {fell, bench:now_ns()},
            exit(crashed);
        {probe, Fell} ->
            Prober ! {handled, bench:now_ns() - Fell},
            child(Prober)
    end.

%% Large heap for the same reason as the prober's.
spawn_breaker(Host, Children, Want) ->
    spawn_opt(fun() -> breaker_ups(Children, Children, #{}, Host, Want) end, [{min_heap_size, 200000 + 40 * Want}]).

breaker_ups(0, All, Pids, Host, Want) ->
    map_get(0, Pids) ! crash,
    breaker(0, All, Pids, 0, Host, Want, [], 0);
breaker_ups(N, All, Pids, Host, Want) ->
    receive {up, I, Pid} -> breaker_ups(N - 1, All, Pids#{I => Pid}, Host, Want) end.

breaker(At, All, Pids, Fell, Host, Want, Samples, N) ->
    receive
        {fell, Time} -> breaker(At, All, Pids, Time, Host, Want, Samples, N);
        {up, I, Pid} ->
            %% Asked before the bookkeeping, so that updating the map is not part of the recovery.
            Pid ! {probe, Fell},
            breaker(At, All, Pids#{I => Pid}, Fell, Host, Want, Samples, N);
        {handled, Delay} when N + 1 =:= Want -> Host ! {samples, lists:reverse([Delay | Samples])};
        {handled, Delay} ->
            Next = (At + 1) rem All,
            map_get(Next, Pids) ! crash,
            breaker(Next, All, Pids, Fell, Host, Want, [Delay | Samples], N + 1)
    end.

%% ---- chains (10)

spawn_link_of_chain(Host) -> spawn(fun() -> chain(0, 0, Host) end).

chain(0, Count, Host) ->
    Host ! {held, self(), Count},
    receive {go, N} -> chain(N, 0, Host) end;
chain(Left, Count, Host) -> spawn(fun() -> chain(Left - 1, Count + 1, Host) end).
