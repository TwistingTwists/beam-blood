%% I13. Plain Erlang compiled once. No host calls or test-only guest BIFs.
-module(virtual_time).
-export([portable/0, clocks/0, timers/0, day/0, manual/0, stale/0, race/0, busy/0]).

ms() -> erlang:monotonic_time(millisecond).

%% Compare these observations with OTP under both clocks.
portable() ->
    self() ! first,
    self() ! second,
    receive second -> ok after 0 -> error(second_lost) end,
    receive first -> ok after 0 -> error(first_lost) end,
    T = erlang:send_after(60000, self(), cancelled),
    true = is_integer(erlang:cancel_timer(T)),
    false = erlang:read_timer(T),
    Ref = erlang:start_timer(1, self(), fired),
    receive {timeout, Ref, fired} -> ok end,
    false = erlang:cancel_timer(Ref),
    receive cancelled -> error(still_active) after 0 -> ok end,
    erlang:display(portable_ok),
    0.

%% One millisecond also tests offsets below the real clock's drift threshold.
clocks() ->
    0 = erlang:system_info(start_time),
    0 = erlang:monotonic_time(nanosecond),
    1000000 = erlang:time_offset(nanosecond),
    1 = erlang:system_time(millisecond),
    1 = os:system_time(millisecond),
    {0,0} = erlang:statistics(wall_clock),
    receive after 0 -> ok end,
    0 = ms(),
    receive after 25 -> ok end,
    25000000 = erlang:monotonic_time(nanosecond),
    26000 = erlang:system_time(microsecond),
    26 = os:system_time(millisecond),
    {25,25} = erlang:statistics(wall_clock),
    0.

timers() ->
    A = erlang:start_timer(25, self(), a),
    B = erlang:send_after(25, self(), b),
    C = erlang:send_after(25, self(), c),
    25 = erlang:read_timer(A),
    25 = erlang:read_timer(B),
    receive after 24 -> ok end,
    24 = ms(),
    1 = erlang:read_timer(A),
    1 = erlang:cancel_timer(B),
    1 = erlang:cancel_timer(C),
    false = erlang:cancel_timer(B),
    receive {timeout, A, a} -> ok end,
    25 = ms(),
    false = erlang:read_timer(A),
    D = erlang:send_after(32, self(), absolute, [{abs,true}]),
    7 = erlang:read_timer(D),
    receive absolute -> ok end,
    32 = ms(),
    receive Unexpected -> error({unexpected,Unexpected}) after 0 -> ok end,
    0.

day() ->
    Parent = self(),
    spawn_link(fun() -> Parent ! ready end),
    receive ready -> ok after 1 -> error(sender_lost) end,
    0 = ms(),
    erlang:send_after(86400000, self(), retry),
    receive retry -> ok after infinity -> error(impossible) end,
    86400000 = ms(),
    0.

%% The last manual jump skips over a deadline. The guest sees the target time.
manual() ->
    T = erlang:send_after(25, self(), done),
    receive after 24 -> ok end,
    24 = ms(),
    1 = erlang:read_timer(T),
    receive done -> ok end,
    25 = ms(),
    receive after 5 -> ok end,
    100 = ms(),
    0.

%% Dead PID timers should cause no jumps. A name is resolved at delivery.
stale() ->
    {Pid, M} = spawn_monitor(fun() -> receive stop -> ok end end),
    true = register(sim_target, Pid),
    A = erlang:send_after(5, Pid, obsolete),
    B = erlang:send_after(7, Pid, obsolete),
    erlang:send_after(10, sim_target, rebound),
    Pid ! stop,
    receive {'DOWN', M, process, Pid, normal} -> ok end,
    false = erlang:read_timer(A),
    false = erlang:read_timer(B),
    true = register(sim_target, self()),
    receive rebound -> ok end,
    10 = ms(),
    0.

race() ->
    Parent = self(),
    spawn_link(fun() -> Parent ! left end),
    spawn_link(fun() -> Parent ! right end),
    receive
        left -> receive right -> erlang:display({left,right}) end;
        right -> receive left -> erlang:display({right,left}) end
    end,
    0.

busy() ->
    0 = ms(),
    busy().
