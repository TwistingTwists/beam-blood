%% Programs of many processes, for comparing VMs: starting processes, and messages between them. Each uses only this
%% module and built-in functions and does a fixed amount of work.
%%
%% `start/0` prints `{Name, Microseconds, Answer}` for each. The answers must be the same everywhere. `none/0` and
%% `idle/0` only start 0 and 100,000 processes that wait: the difference in memory is what they need.
-module(concurrent).
-export([start/0, none/0, idle/0]).

start() ->
    run(spawn_one, 3, fun() -> ends(50000, 0) end),
    run(spawn_alive, 1, fun() -> alive(100000) end),
    run(spawn_linked, 3, fun() -> process_flag(trap_exit, true), linked(30000, 0) end),
    run(ping, 3, fun() -> volley(150000, ball) end),
    run(pairs, 3, fun() -> pairs(100, 1500) end),
    run(ping_100_words, 3, fun() -> volley(60000, count(1, 50)) end),
    run(ping_100_kb, 3, fun() -> volley(100, count(1, 6400)) end),
    run(ping_binary, 3, fun() -> volley(20000, binary:copy(<<"0123456789">>, 10000)) end),
    run(ring, 3, fun() -> ring(1000, 200000) end),
    run(crowd, 3, fun() -> crowd(100, 2000) end),
    run(call, 3, fun() -> calls(60000) end),
    run(call_behind, 3, fun() -> behind(1000, fun() -> calls(20000) end) end),
    run(search_behind, 3, fun() -> behind(1000, fun() -> searches(2000) end) end),
    run(patient, 3, fun() -> patient(150000) end),
    run(timers, 3, fun() -> timers(100000, 0) end),
    0.

%% Each in a process of its own, so that no heap is one that an earlier program has made large.
run(Name, Times, F) ->
    Self = self(),
    {P, R} = spawn_opt(fun() ->
        F(),
        T0 = erlang:monotonic_time(nanosecond),
        Answer = again(Times, F),
        T1 = erlang:monotonic_time(nanosecond),
        Self ! {self(), (T1 - T0) div 1000, Answer} end, [monitor]),
    receive
        {P, Time, Answer} -> erlang:display({Name, Time, Answer});
        {'DOWN', R, process, P, Why} -> erlang:display({Name, failed, Why})
    end,
    receive {'DOWN', R, process, P, _} -> ok after 0 -> ok end.

again(1, F) -> F();
again(N, F) -> F(), again(N - 1, F).

count(I, N) when I > N -> [];
count(I, N) -> [I | count(I + 1, N)].

%% ---- processes

%% One after the other: start it and see it end.
ends(0, S) -> S;
ends(N, S) ->
    {P, R} = spawn_opt(fun() -> ok end, [monitor]),
    receive {'DOWN', R, process, P, normal} -> ends(N - 1, S + 1) end.

%% All alive at once. Then each is told to answer and end.
alive(N) ->
    Self = self(),
    All = waiting(N, Self, []),
    tell(All),
    gather(N, 0).
waiting(0, _, All) -> All;
waiting(N, To, All) -> waiting(N - 1, To, [spawn(fun() -> receive go -> To ! 1 end end) | All]).
tell([]) -> ok;
tell([P | T]) -> P ! go, tell(T).
gather(0, S) -> S;
gather(N, S) -> receive X when is_integer(X) -> gather(N - 1, S + X) end.

linked(0, S) -> S;
linked(N, S) ->
    P = spawn_link(fun() -> exit(done) end),
    receive {'EXIT', P, done} -> linked(N - 1, S + 1) end.

none() -> waits(0).
idle() -> waits(100000).
waits(N) -> All = waiting(N, self(), []), tell(All), gather(N, 0).

%% ---- messages

%% There and back.
volley(N, Ball) ->
    P = spawn(fun() -> back() end),
    X = volley(N, P, Ball, 0),
    P ! stop,
    X.
volley(0, _, _, S) -> S;
volley(N, P, Ball, S) ->
    P ! {self(), Ball},
    receive {P, _} -> volley(N - 1, P, Ball, S + 1) end.
back() -> receive {From, Ball} -> From ! {self(), Ball}, back(); stop -> ok end.

%% Many pairs at once, so that there is always somebody who can run. In `ping` there often is nobody, and a scheduler may go to
%% sleep.
pairs(N, Each) ->
    Self = self(),
    pairs(N, Each, Self),
    gather(N, 0).
pairs(0, _, _) -> ok;
pairs(N, Each, To) -> spawn(fun() -> To ! volley(Each, ball) end), pairs(N - 1, Each, To).

ring(Size, Hops) ->
    Self = self(),
    First = spawn(fun() -> receive {next, P} -> node(P, Self) end end),
    Last = nodes(Size - 1, First, Self),
    First ! {next, Last},
    First ! {token, Hops, 0},
    receive {done, S} -> First ! stop, S end.
nodes(0, Next, _) -> Next;
nodes(N, Next, Self) -> nodes(N - 1, spawn(fun() -> node(Next, Self) end), Self).
node(Next, Self) ->
    receive
        {token, 0, S} -> Self ! {done, S}, node(Next, Self);
        {token, N, S} -> Next ! {token, N - 1, S + 1}, node(Next, Self);
        stop -> Next ! stop
    end.

%% Many senders, one receiver.
crowd(Senders, Each) ->
    Self = self(),
    senders(Senders, Each, Self),
    gather(Senders * Each, 0).
senders(0, _, _) -> ok;
senders(N, Each, To) -> spawn(fun() -> sends(Each, To) end), senders(N - 1, Each, To).
sends(0, _) -> ok;
sends(N, To) -> To ! 1, sends(N - 1, To).

%% What gen_server:call does.
calls(N) ->
    P = spawn(fun() -> server(0) end),
    X = calls(N, P, 0),
    P ! stop,
    X.
calls(0, _, S) -> S;
calls(N, P, S) ->
    R = erlang:monitor(process, P),
    P ! {call, {self(), R}, 1},
    receive
        {R, X} -> erlang:demonitor(R, [flush]), calls(N - 1, P, S + X);
        {'DOWN', R, _, _, Why} -> exit(Why)
    end.
server(N) -> receive {call, {From, R}, X} -> From ! {R, X}, server(N + X); stop -> N end.

%% The same with other messages in the mailbox, which nobody takes.
behind(N, F) -> litter(N), X = F(), cleaned(N), X.
litter(0) -> ok;
litter(N) -> self() ! {litter, N}, litter(N - 1).
cleaned(0) -> ok;
cleaned(N) -> receive {litter, _} -> cleaned(N - 1) end.

%% Here nothing tells the VM where in the mailbox the answer can be.
searches(N) ->
    P = spawn(fun() -> back() end),
    X = searches(N, P, 0),
    P ! stop,
    X.
searches(0, _, S) -> S;
searches(N, P, S) -> P ! {self(), 1}, receive {From, X} when From =:= P -> searches(N - 1, P, S + X) end.

%% ---- time

%% A timeout that never comes.
patient(N) ->
    P = spawn(fun() -> back() end),
    X = patient(N, P, 0),
    P ! stop,
    X.
patient(0, _, S) -> S;
patient(N, P, S) ->
    P ! {self(), ball},
    receive {P, _} -> patient(N - 1, P, S + 1) after 60000 -> S end.

timers(0, S) -> S;
timers(N, S) ->
    R = erlang:send_after(60000, self(), late),
    case erlang:cancel_timer(R) of false -> timers(N - 1, S); _ -> timers(N - 1, S + 1) end.
