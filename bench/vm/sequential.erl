%% Programs of one process, for comparing interpreters. Each uses only this module and built-in functions, does a fixed
%% amount of work, and is timed from inside, so that starting a VM and loading modules does not count.
%%
%% `start/0` prints `{Name, Microseconds, Answer}` for each. The answers must be the same everywhere.
-module(sequential).
-export([start/0]).

start() ->
    run(fib, 8, fun() -> fib(27) end),
    run(tak, 100, fun() -> tak(18, 12, 6) end),
    run(reverse, 8, fun() -> reverses(400, count(1, 300), 0) end),
    run(quicksort, 10, fun() -> sorts(12, 0) end),
    run(queens, 100, fun() -> length(queens(7)) end),
    run(sieve, 15, fun() -> sieve(20000) end),
    run(floats, 10, fun() -> trunc(mandel(0, 0) * 1.0) end),
    run(tuples, 20, fun() -> tuples(60000, {0, 1, 2, 3, 4, 5, 6, 7}) end),
    run(maps, 12, fun() -> maps(40000, #{}) end),
    run(parse, 10, fun() -> parses(300, text(200, <<>>), 0) end),
    run(build, 20, fun() -> builds(150, 0) end),
    run(closures, 30, fun() -> closures(300, count(1, 200), 0) end),
    run(catches, 12, fun() -> catches(60000, 0) end),
    0.

run(Name, Times, F) ->
    F(),
    T0 = erlang:monotonic_time(nanosecond),
    Answer = again(Times, F),
    T1 = erlang:monotonic_time(nanosecond),
    erlang:display({Name, (T1 - T0) div 1000, Answer}).

again(1, F) -> F();
again(N, F) -> F(), again(N - 1, F).

fib(N) when N < 2 -> N;
fib(N) -> fib(N - 1) + fib(N - 2).

tak(X, Y, Z) when Y >= X -> Z;
tak(X, Y, Z) -> tak(tak(X - 1, Y, Z), tak(Y - 1, Z, X), tak(Z - 1, X, Y)).

count(I, N) when I > N -> [];
count(I, N) -> [I | count(I + 1, N)].

%% Naive on purpose.
reverses(0, _, S) -> S;
reverses(N, L, S) when N rem 20 =:= 0 -> [H | _] = nrev(L), reverses(N - 1, L, S + H);
reverses(N, L, S) -> [H | _] = rev(L, []), reverses(N - 1, L, S + H).
nrev([]) -> [];
nrev([H | T]) -> app(nrev(T), [H]).
app([], L) -> L;
app([H | T], L) -> [H | app(T, L)].
rev([], A) -> A;
rev([H | T], A) -> rev(T, [H | A]).

randoms(0, _) -> [];
randoms(N, X) -> Y = (X * 1103515245 + 12345) band 16#3fffffff, [Y bsr 8 | randoms(N - 1, Y)].
sorts(0, S) -> S;
sorts(N, S) -> [H | _] = quicksort(randoms(1500, N)), sorts(N - 1, S + H).
quicksort([]) -> [];
quicksort([P | T]) -> app(quicksort([X || X <- T, X < P]), [P | quicksort([X || X <- T, X >= P])]).

queens(N) -> place(N, N).
place(0, _) -> [[]];
place(K, N) -> [[Q | B] || B <- place(K - 1, N), Q <- count(1, N), safe(Q, 1, B)].
safe(_, _, []) -> true;
safe(Q, D, [H | T]) -> Q =/= H andalso Q =/= H + D andalso Q =/= H - D andalso safe(Q, D + 1, T).

sieve(N) -> primes(count(2, N), N, 0).
primes([P | T], N, C) when P * P =< N -> primes([X || X <- T, X rem P =/= 0], N, C + 1);
primes(L, _, C) -> C + length(L).

mandel(40, _) -> 0.0;
mandel(Y, 40) -> mandel(Y + 1, 0);
mandel(Y, X) -> escape(0.0, 0.0, X / 20.0 - 1.5, Y / 20.0 - 1.0, 0) + mandel(Y, X + 1).
escape(_, _, _, _, 60) -> 60.0;
escape(A, B, _, _, N) when A * A + B * B > 4.0 -> float(N);
escape(A, B, X, Y, N) -> escape(A * A - B * B + X, 2.0 * A * B + Y, X, Y, N + 1).

tuples(0, T) -> element(1, T) + element(8, T);
tuples(N, T) -> I = N rem 8 + 1, tuples(N - 1, setelement(I, T, element(I, T) + N)).

maps(0, M) -> map_size(M) + maps:get(7, M);
maps(N, M) -> K = N rem 24, case M of #{K := V} -> maps(N - 1, M#{K := V + 1}); #{} -> maps(N - 1, M#{K => N}) end.

text(0, B) -> B;
text(N, B) -> text(N - 1, <<B/binary, (integer_to_binary(N * 37))/binary, $,>>).
parses(0, _, S) -> S;
parses(N, B, S) -> parses(N - 1, B, S + numbers(B, 0, 0)).
numbers(<<$,, T/binary>>, X, S) -> numbers(T, 0, S + X);
numbers(<<C, T/binary>>, X, S) when C >= $0, C =< $9 -> numbers(T, X * 10 + C - $0, S);
numbers(<<>>, _, S) -> S.

builds(0, S) -> S;
builds(N, S) -> builds(N - 1, S + byte_size(build(300, <<>>))).
build(0, B) -> B;
build(N, B) -> build(N - 1, <<B/binary, N:16, (N band 7):4, 5:4, N:32/little>>).

closures(0, _, S) -> S;
closures(N, L, S) -> closures(N - 1, L, fold(fun(X, A) -> X + A end, S, map(fun(X) -> X + N end, L))).
map(_, []) -> [];
map(F, [H | T]) -> [F(H) | map(F, T)].
fold(_, A, []) -> A;
fold(F, A, [H | T]) -> fold(F, F(H, A), T).

catches(0, S) -> S;
catches(N, S) -> catches(N - 1, try odd(N) catch throw:X -> S + X; error:_ -> S end).
odd(N) when N rem 2 =:= 0 -> throw(N);
odd(N) -> {N, N rem 0}.
