%% What programs can see of themselves while they run: what they have spent, how often and when their heap was collected, and how large
%% it, their stack and all of them are. Each program runs in a process of its own, which looks at itself after every round.
%%
%% `start/0` prints a line for each program, with a hash of all that was seen and the end of it. run.py compares two ways of running.
-module(inside).
-export([start/0, selective/0]).
-compile({no_auto_import, [round/1]}).

start() ->
    lists:foreach(fun({Name, F}) ->
        Me = self(),
        P = spawn_link(fun() -> Me ! {self(), rounds(F)} end),
        receive {P, Seen} -> erlang:display({Name, erlang:phash2(Seen, 1 bsl 32), lists:last(Seen)}) end end, programs()),
    erlang:display({all, erlang:statistics(garbage_collection)}),
    ok.

rounds(F) -> [round(F) || _ <- lists:seq(1, 8)].
round(F) ->
    X = erlang:phash2(F()),
    {garbage_collection_info, G} = process_info(self(), garbage_collection_info),
    {X, process_info(self(), [reductions, memory, total_heap_size, stack_size]), process_info(self(), garbage_collection), G}.

programs() -> [
    {fib, fun() -> fib(15) end}, {tak, fun() -> tak(9, 6, 3) end}, {reverse, fun() -> [rev(count(1, 200), []) || _ <- count(1, 20)], nrev(count(1, 60)) end},
    {quicksort, fun() -> quicksort(randoms(700, 1)) end}, {queens, fun() -> place(5, 5) end}, {sieve, fun() -> primes(count(2, 2000), 2000, 0) end},
    {floats, fun() -> escape(0.0, 0.0, -0.1, 0.65, 0) end}, {tuples, fun() -> tuples(3000, {0, 1, 2, 3, 4, 5, 6, 7}) end},
    {maps, fun() -> maps(3000, #{}) end}, {parse, fun() -> numbers(text(200, <<>>), 0, 0) end}, {build, fun() -> build(300, <<>>) end},
    {closures, fun() -> [fold(fun(X, A) -> X + A end, 0, map(fun(X) -> X + N end, count(1, 200))) || N <- count(1, 5)] end},
    {catches, fun() -> [try odd(N) catch throw:X -> X; error:E -> E end || N <- count(1, 500)] end},
    {funs, fun() -> F = fun(0, _) -> done; (N, G) -> G(N - 1, G) end, [F(300, F), apply(F, [20, F]), (fun lists:reverse/1)([1, 2])] end},
    {large_integers, fun() -> lists:foldl(fun(N, A) -> A * N + (A bsr 7) - (A rem N) end, 1, count(1, 200)) end},
    {whole_numbers, fun() -> [{A div B, A rem B, A band B, A bor B, A bxor B, A * B, A bsl 3, A bsr 2, A - B, A + B}
        || A <- [0, 1, -1, 7, -7, 1 bsl 58, -(1 bsl 59), (1 bsl 59) - 1], B <- [1, -1, 2, 13, 1 bsl 40, (1 bsl 59) - 1]] end},
    {ranges, fun() -> [kind(X) || X <- [$a, $5, -1, 1 bsl 40, 1 bsl 70, 1.5, x, n, "", $z, $9 + 1, self]] end},
    {messages, fun() -> [self() ! {N, count(1, N rem 7), <<N:64>>} || N <- count(1, 300)], [receive {N, _, _} -> N end || N <- lists:seq(300, 1, -1)] end},
    {selective, fun selective/0},
    {echo, fun() -> P = spawn_link(fun echo/0), R = [begin P ! {self(), N}, receive {P, Y} -> Y end end || N <- count(1, 200)], P ! stop, R end},
    {names, fun() -> register(here, self()), A = alias(), [begin here ! N, {here, node()} ! N, A ! N, erlang:send(self(), N) end || N <- count(1, 100)], unregister(here), unalias(A), drain(0) end},
    {timeouts, fun() -> [receive never -> x after 0 -> N end || N <- count(1, 100)] end},
    {sort, fun() -> lists:sort([erlang:phash2(N) || N <- count(1, 1500)]) end},
    {strings, fun() -> string:split(lists:flatten([integer_to_list(N) ++ " " || N <- count(1, 300)]), " ", all) end},
    {format, fun() -> [io_lib:format("~w ~s ~p ~.3f~n", [[N, 2.5], "abc", {N, "x"}, N / 7]) || N <- count(1, 60)] end},
    {binaries, fun() -> binary:split(binary:copy(<<"ab,cd;">>, 200), [<<",">>, <<";">>], [global]) end},
    {dictionary, fun() -> dict:to_list(lists:foldl(fun(N, D) -> dict:update_counter(N rem 50, N, D) end, dict:new(), count(1, 500))) end},
    {large_maps, fun() -> maps:fold(fun(K, V, A) -> K + V + A end, 0, maps:from_list([{N, N} || N <- count(1, 400)])) end},
    {traces, fun() -> [try element(N, {a, b}) + x catch C:E:T -> {C, E, T} end || N <- count(0, 3)] end}
].

count(I, N) when I > N -> [];
count(I, N) -> [I | count(I + 1, N)].
fib(N) when N < 2 -> N;
fib(N) -> fib(N - 1) + fib(N - 2).
tak(X, Y, Z) when Y >= X -> Z;
tak(X, Y, Z) -> tak(tak(X - 1, Y, Z), tak(Y - 1, Z, X), tak(Z - 1, X, Y)).
nrev([]) -> [];
nrev([H | T]) -> app(nrev(T), [H]).
app([], L) -> L;
app([H | T], L) -> [H | app(T, L)].
rev([], A) -> A;
rev([H | T], A) -> rev(T, [H | A]).
randoms(0, _) -> [];
randoms(N, X) -> Y = (X * 1103515245 + 12345) band 16#3fffffff, [Y bsr 8 | randoms(N - 1, Y)].
quicksort([]) -> [];
quicksort([P | T]) -> app(quicksort([X || X <- T, X < P]), [P | quicksort([X || X <- T, X >= P])]).
place(0, _) -> [[]];
place(K, N) -> [[Q | B] || B <- place(K - 1, N), Q <- count(1, N), safe(Q, 1, B)].
safe(_, _, []) -> true;
safe(Q, D, [H | T]) -> Q =/= H andalso Q =/= H + D andalso Q =/= H - D andalso safe(Q, D + 1, T).
primes([P | T], N, C) when P * P =< N -> primes([X || X <- T, X rem P =/= 0], N, C + 1);
primes(L, _, C) -> C + length(L).
escape(_, _, _, _, 60) -> 60.0;
escape(A, B, _, _, N) when A * A + B * B > 4.0 -> float(N);
escape(A, B, X, Y, N) -> escape(A * A - B * B + X, 2.0 * A * B + Y, X, Y, N + 1).
tuples(0, T) -> T;
tuples(N, T) -> I = N rem 8 + 1, tuples(N - 1, setelement(I, T, element(I, T) + N)).
maps(0, M) -> M;
maps(N, M) -> K = N rem 24, case M of #{K := V} -> maps(N - 1, M#{K := V + 1}); #{} -> maps(N - 1, M#{K => N}) end.
text(0, B) -> B;
text(N, B) -> text(N - 1, <<B/binary, (integer_to_binary(N * 37))/binary, $,>>).
numbers(<<$,, T/binary>>, X, S) -> numbers(T, 0, S + X);
numbers(<<C, T/binary>>, X, S) when C >= $0, C =< $9 -> numbers(T, X * 10 + C - $0, S);
numbers(<<>>, _, S) -> S.
build(0, B) -> B;
build(N, B) -> build(N - 1, <<B/binary, N:16, (N band 7):4, 5:4, N:32/little>>).
map(_, []) -> [];
map(F, [H | T]) -> [F(H) | map(F, T)].
fold(_, A, []) -> A;
fold(F, A, [H | T]) -> fold(F, F(H, A), T).
odd(N) when N rem 2 =:= 0 -> throw(N);
odd(N) -> {N, N rem 0}.
kind(C) when C >= $a, C =< $z -> letter;
kind(C) when $0 =< C, C =< $9 -> digit;
kind([]) -> nothing;
kind(X) when X =/= x, X < 0 -> below;
kind(X) when X < m -> before;
kind(X) when m =< X, X < q -> between;
kind(_) -> other.
drain(S) -> receive N -> drain(S + N) after 0 -> S end.
echo() -> receive {F, X} -> F ! {self(), X}, echo(); stop -> ok end.

%% I7, I9, I13. Revisit a uniform prefix with new bounds and with only
%% part of a turn left. The harness also compares reductions and GC.
selective() ->
    [self() ! {old, N} || N <- lists:seq(1, 72)],
    timeout = pick(absent),
    self() ! {early, one},
    self() ! {early, two},
    self() ! {late, three},
    one = pick(early),
    three = pick(late),
    timeout = pick(absent),
    two = pick(early),
    1 = pick(old),
    self() ! other,
    self() ! {old, wrong, size},
    self() ! {new, four},
    four = pick(new),
    [begin N = pick(old) end || N <- lists:seq(2, 72)],
    other = receive A -> A end,
    {old, wrong, size} = receive B -> B end,
    timeout = pick(old).

pick(Key) ->
    %% Preserve Key across a collection in a Y register. The tuple
    %% addresses can move but the comparison and message order cannot.
    erlang:garbage_collect(),
    receive {K, Value} when K =:= Key -> Value after 0 -> timeout end.
