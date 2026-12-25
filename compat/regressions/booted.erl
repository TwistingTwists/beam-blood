%% What once went differently in a system that has booted. run.py starts one for each of these functions, on OTP and on an installation
%% of OTP made by scripts/otp.sh that runs on this project's VM, and compares what it prints and the status it ends with.
-module(booted).
-export([stopped_with_processes/0, stopped_with_stubborn_ones/0, stopped_with_sockets/0, first_killed/0, supervisor_killed/0, halted_with_words/0, echo/0, datagram/0, unread/0, too_long_for_its_head/0, put_nothing_back/0, memory_for_what/0]).

say(X) -> io:format("~0p~n", [X]).

%% `init` kills whoever is left, and asks about some that have ended already.
stopped_with_processes() -> [spawn(fun() -> receive never -> ok end end) || _ <- lists:seq(1, 50)], say(stops), init:stop().
stopped_with_stubborn_ones() -> [spawn(fun() -> process_flag(trap_exit, true), stubborn() end) || _ <- lists:seq(1, 2000)], say(stops), init:stop(7).
stubborn() -> receive _ -> stubborn() end.
stopped_with_sockets() -> spawn(fun() -> _ = pair([]), receive never -> ok end end), timer:sleep(100), say(stops), init:stop(3).

%% The system ends with these, and says why.
first_killed() -> say([erts_internal:is_system_process(P) || P <- [whereis(init), whereis(erts_code_purger), whereis(kernel_sup), self()]]), exit(whereis(init), kill), receive after 10000 -> say(still_there) end.
supervisor_killed() -> logger:set_primary_config(level, none), exit(whereis(kernel_sup), kill), receive after 10000 -> say(still_there) end.
halted_with_words() -> halt("some words").

%% What is there takes other amounts in each system, but what a program adds is as much in both.
memory_for_what() ->
    All = erlang:memory(), M = maps:from_list(All),
    say([K || {K, _} <- All]),
    say([[N > 0 || {_, N} <- All], maps:get(total, M) =:= maps:get(processes, M) + maps:get(system, M),
        maps:get(system, M) >= lists:sum([maps:get(K, M) || K <- [atom, binary, code, ets]])]),
    What = [binary, ets, processes, atom, code], Before = erlang:memory(What),
    B = binary:copy(<<"abcd">>, 1000000), T = ets:new(t, []), [ets:insert(T, {I, lists:seq(1, 20)}) || I <- lists:seq(1, 10000)], L = lists:seq(1, 200000),
    say([{K, (N - O) div 1000000} || {{K, O}, {K, N}} <- lists:zip(Before, erlang:memory(What)), K =/= processes]),
    More = erlang:memory(processes) - proplists:get_value(processes, Before),
    say({More > 3000000, More < 20000000, byte_size(B), length(L)}),
    say([try erlang:memory(X) of [] -> []; N -> N > 0 catch E:R -> {E, R} end || X <- [ets, [], foo, [foo], "a", 1, low, maximum, [total, foo]]]),
    Names = erlang:system_info(alloc_util_allocators), say(Names),
    say([lists:sort([K || K <- Names, V <- [erlang:system_info({Q, K})], [{instance, _, I} | _] <- [V], lists:keymember(mbcs, 1, I)]) || Q <- [allocator, allocator_sizes]]),
    say([try erlang:system_info(X) of _ -> ok catch E:R -> {E, R} end || X <- [{allocator, foo}, {allocator, [foo]}, {allocator_sizes, 1}, {memory_internal, a, []}, {memory_internal, make_ref(), [foo]},
        {memory_internal, make_ref(), a}, {memory_internal, make_ref(), []}, {allocator_sizes, make_ref(), [ets_alloc]}]]).

%% ---- sockets

pair(Options) ->
    {ok, L} = gen_tcp:listen(0, [{ip, {127, 0, 0, 1}}, {active, false} | Options]),
    {ok, N} = inet:port(L),
    {ok, C} = gen_tcp:connect({127, 0, 0, 1}, N, [{active, false} | Options]),
    {ok, A} = gen_tcp:accept(L),
    {C, A}.

echo() ->
    [begin
        {C, A} = pair([binary, {packet, Packet}]),
        P = spawn_link(fun() -> receive go -> back(A) end end),
        ok = gen_tcp:controlling_process(A, P), P ! go,
        say({Packet, [begin ok = gen_tcp:send(C, D), {ok, X} = gen_tcp:recv(C, case Packet of raw -> byte_size(D); _ -> 0 end), {X =:= D, erlang:phash2(X)} end || N <- [1, 10, 1000, 100000], D <- [<<(binary:copy(<<"x">>, N))/binary, "\n">>]]}),
        say([gen_tcp:recv(C, 0, 20), gen_tcp:shutdown(C, write), gen_tcp:recv(C, 0), gen_tcp:close(C)])
    end || Packet <- [raw, 4]].
back(A) -> case gen_tcp:recv(A, 0) of {ok, D} -> ok = gen_tcp:send(A, D), back(A); _ -> gen_tcp:close(A) end.

%% `ignorefd` and the state of a socket for datagrams that was opened from a file are asked about in compat/otp/sockets.erl.
datagram() ->
    [S, R] = [begin {ok, X} = gen_udp:open(0, [binary, {ip, {127, 0, 0, 1}}, {active, false}]), X end || _ <- [1, 2]],
    {ok, N} = inet:port(R),
    say([gen_udp:send(S, {127, 0, 0, 1}, N, "one"), element(3, element(2, gen_udp:recv(R, 0, 1000))), inet:setopts(R, [{active, once}]), gen_udp:send(S, {127, 0, 0, 1}, N, <<"two">>), receive {udp, R, _, _, D} -> D after 1000 -> late end, inet:getopts(R, [active])]).

%% What is put back comes first.
unread() ->
    {C, A} = pair([binary]),
    say([gen_tcp:unrecv(C, "before "), gen_tcp:send(A, "after"), gen_tcp:recv(C, 7, 1000), gen_tcp:recv(C, 5, 1000)]).

%% ---- what goes differently by choice. run.py has both answers.

%% OTP sends them all the same, with the head of a shorter one, and whoever reads takes the rest for the next packets.
too_long_for_its_head() ->
    [begin
        {C, A} = pair([binary, {packet, Packet}]),
        say([gen_tcp:send(C, binary:copy(<<1>>, N)), gen_tcp:send(C, "next"), case gen_tcp:recv(A, 0, 1000) of {ok, X} -> byte_size(X); E -> E end])
    end || {Packet, N} <- [{1, 256}, {2, 65536}]].

%% OTP makes its buffer as long as what is put back, which is then too short for anything.
put_nothing_back() -> {C, A} = pair([binary]), say([gen_tcp:unrecv(C, ""), gen_tcp:send(A, "abc"), gen_tcp:recv(C, 0, 1000)]).
