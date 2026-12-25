%% Microbenchmarks of term comparison and maps. One process, timed from inside, only this module, built-in functions
%% and OTP's own `lists`, `maps`, `ordsets`, `gb_trees`.
%%
%% `start/0` prints `{Name, Microseconds, Answer}` for each. The answers must be the same everywhere.
%% With ONLY=name,name in the environment only those run.
-module(tm_bench).
-export([start/0]).

start() ->
    Only = case os:getenv("ONLY") of false -> all; S -> [list_to_atom(X) || X <- string:tokens(S, ",")] end,
    [run(Only, N, T, F) || {N, T, F} <- benches()],
    0.

benches() ->
    Ints = randoms(20000, 7),
    Atoms = atoms(),
    Tuples = [{lists:nth(1 + X rem 40, Atoms), X rem 1000, X} || X <- Ints],
    Mixed = [case X rem 3 of 0 -> X rem 5000; 1 -> (X rem 5000) * 1.0; 2 -> (X rem 5000) + 0.5 end || X <- Ints],
    Strings = [integer_to_list(X * 7919) ++ "abcdefgh" || X <- lists:sublist(Ints, 4000)],
    Bins = [<<(integer_to_binary(X * 7919))/binary, "abcdefgh">> || X <- lists:sublist(Ints, 4000)],
    Deep1 = deep(8, 1), Deep2 = deep(8, 1), Deep3 = deep(8, 2),
    Recs = [{rec, X rem 97, [X, X + 1], <<"k", (X rem 50)>>, #{a => X rem 7}} || X <- lists:sublist(Ints, 3000)],
    Recs2 = [{rec, X rem 97, [X, X + 1], <<"k", (X rem 50)>>, #{a => X rem 7}} || X <- lists:sublist(Ints, 3000)],
    AtomMap = maps:from_list([{A, I} || {A, I} <- lists:zip(lists:sublist(Atoms, 12), lists:seq(1, 12))]),
    AtomKeys = lists:sublist(Atoms, 12),
    IntMap30 = maps:from_list([{I * 3, I} || I <- lists:seq(1, 30)]),
    TupMap30 = maps:from_list([{{k, I}, I} || I <- lists:seq(1, 30)]),
    BinMap30 = maps:from_list([{integer_to_binary(I), I} || I <- lists:seq(1, 30)]),
    MixMap30 = maps:from_list([{mixkey(I), I} || I <- lists:seq(1, 30)]),
    Big1k = maps:from_list([{I, I} || I <- lists:seq(1, 1000)]),
    Big100k = maps:from_list([{I, I} || I <- lists:seq(1, 100000)]),
    BigT = maps:from_list([{{k, I, <<"x">>}, I} || I <- lists:seq(1, 20000)]),
    BigB = maps:from_list([{integer_to_binary(I * 7919), I} || I <- lists:seq(1, 20000)]),
    BigA = maps:from_list([{I, a} || I <- lists:seq(1, 50000)]),
    BigA2 = maps:from_list([{I, a} || I <- lists:seq(50000, 1, -1)]),
    BigC = maps:from_list([{I, b} || I <- lists:seq(25000, 75000)]),
    BigD = maps:from_list([{I, a} || I <- lists:seq(2, 50001)]),
    Pairs20k = [{X, X} || X <- Ints],
    PairsT = [{{k, X rem 5000, <<"x">>}, X} || X <- Ints],
    [
     %% ---- comparison
     {cmp_small_guard, 20, fun() -> count_less(Ints, 500000, 0) end},
     {cmp_mixed_guard, 20, fun() -> count_less(Mixed, 2500, 0) end},
     {eq_exact_ints, 20, fun() -> count_same(Ints, 4711, 0) end},
     {eq_mixed, 20, fun() -> count_equal(Mixed, 2500, 0) end},
     {sort_ints, 10, fun() -> hd(lists:sort(Ints)) end},
     {sort_atoms, 10, fun() -> length(lists:usort([A || {A, _, _} <- Tuples])) end},
     {sort_tuples, 5, fun() -> element(3, hd(lists:sort(Tuples))) end},
     {sort_mixed, 5, fun() -> trunc(hd(lists:sort(Mixed))) end},
     {sort_strings, 10, fun() -> length(hd(lists:sort(Strings))) end},
     {sort_binaries, 10, fun() -> byte_size(hd(lists:sort(Bins))) end},
     {keysort, 5, fun() -> element(3, hd(lists:keysort(2, Tuples))) end},
     {usort_tuples, 5, fun() -> length(lists:usort([{A, B} || {A, B, _} <- Tuples])) end},
     {eq_deep_same, 20, fun() -> eq_times(200, Deep1, Deep2, 0) end},
     {eq_deep_differs, 20, fun() -> eq_times(200, Deep1, Deep3, 0) end},
     {cmp_deep, 20, fun() -> cmp_times(200, Deep1, Deep3, 0) + cmp_times(200, Deep1, Deep2, 0) end},
     {eq_records, 20, fun() -> eq_lists(Recs, Recs2, 0) end},
     {cmp_records, 20, fun() -> lt_lists(Recs, tl(Recs2) ++ [hd(Recs2)], 0) end},
     {eq_strings, 20, fun() -> eq_lists(Strings, tl(Strings) ++ [hd(Strings)], 0) + eq_lists(Strings, [X ++ [] || X <- Strings], 0) end},
     {eq_binaries, 20, fun() -> eq_lists(Bins, [<<X/binary>> || X <- Bins], 0) end},
     {member_atoms, 20, fun() -> members(Tuples, Atoms, 0) end},
     {keyfind, 10, fun() -> keyfinds(lists:sublist(Ints, 300), lists:sublist(Pairs20k, 300), 0) end},
     {min_max, 20, fun() -> minmax(Tuples, hd(Tuples), hd(Tuples)) end},
     {ordsets_union, 5, fun() -> length(lists:foldl(fun(X, S) -> ordsets:add_element({X rem 3000, a}, S) end, [], lists:sublist(Ints, 2500))) end},
     {gb_trees_tuples, 5, fun() -> gb_trees:size(lists:foldl(fun({A, B, C}, T) -> gb_trees:enter({A, B}, C, T) end, gb_trees:empty(), Tuples)) end},
     %% ---- maps of at most 32 keys
     {small_get_atom, 20, fun() -> gets(20000, AtomKeys, AtomKeys, AtomMap, 0) end},
     {small_match_atom, 20, fun() -> matches(200000, AtomMap, 0) end},
     {small_get_int, 20, fun() -> gets_int(200000, IntMap30, 0) end},
     {small_get_tuple, 20, fun() -> gets_tuple(100000, TupMap30, 0) end},
     {small_get_binary, 20, fun() -> gets_bin(100000, BinMap30, 0) end},
     {small_get_mixed, 20, fun() -> gets_mix(100000, MixMap30, 0) end},
     {small_get_miss, 20, fun() -> misses(200000, IntMap30, 0) end},
     {small_update_atom, 20, fun() -> updates(200000, AtomMap) end},
     {small_update_int, 20, fun() -> updates_int(200000, IntMap30) end},
     {small_put_new, 20, fun() -> grows(8000, 0) end},
     {small_remove, 20, fun() -> shrinks(8000, IntMap30, 0) end},
     {small_fold, 20, fun() -> folds(15000, IntMap30, 0) end},
     {small_to_list, 20, fun() -> to_lists(30000, IntMap30, 0) end},
     {small_iterate, 20, fun() -> iterates(10000, IntMap30, 0) end},
     {small_from_list, 20, fun() -> from_lists(20000, [{I * 7 rem 31, I} || I <- lists:seq(1, 30)], 0) end},
     {small_merge, 20, fun() -> merges(30000, IntMap30, TupMap30, 0) end},
     {small_equal, 20, fun() -> eq_times(100000, IntMap30, maps:from_list(maps:to_list(IntMap30)), 0) end},
     {small_keys_values, 20, fun() -> keys_values(30000, IntMap30, 0) end},
     %% ---- large maps
     {big_get_1k, 20, fun() -> big_gets(200000, 1000, Big1k, 0) end},
     {big_get_100k, 20, fun() -> big_gets(200000, 100000, Big100k, 0) end},
     {big_get_miss, 20, fun() -> big_misses(200000, Big100k, 0) end},
     {big_get_tuple, 20, fun() -> big_gets_tuple(100000, BigT, 0) end},
     {big_get_binary, 10, fun() -> big_gets_bin(lists:sublist(Ints, 20000), BigB, 0) end},
     {big_update_100k, 10, fun() -> maps:size(big_updates(100000, 100000, Big100k)) end},
     {big_put_new, 5, fun() -> maps:size(big_puts(60000, #{})) end},
     {big_put_tuple, 5, fun() -> maps:size(lists:foldl(fun({K, V}, M) -> M#{K => V} end, #{}, PairsT)) end},
     {big_remove, 5, fun() -> maps:size(big_removes(50000, Big100k)) end},
     {big_fold, 5, fun() -> maps:fold(fun(K, V, A) -> A + K + V end, 0, Big100k) end},
     {big_to_list, 10, fun() -> length(maps:to_list(Big100k)) end},
     {big_keys_values, 10, fun() -> length(maps:keys(Big100k)) + length(maps:values(Big100k)) end},
     {big_iterate, 5, fun() -> iterate(maps:next(maps:iterator(Big100k)), 0) end},
     {big_from_list, 5, fun() -> maps:size(maps:from_list(Pairs20k)) + maps:size(maps:from_list(PairsT)) end},
     {big_merge_equal, 5, fun() -> maps:size(maps:merge(BigA, BigC)) end},
     {big_merge_small, 20, fun() -> maps:size(maps:merge(BigA, IntMap30)) + maps:size(maps:merge(TupMap30, BigA)) end},
     {big_equal, 10, fun() -> eq_times(3, BigA, BigA2, 0) end},
     {big_compare, 2, fun() -> cmp_times(1, BigA, BigD, 0) + cmp_times(1, BigA, BigA2, 0) end},
     {big_map_fun, 5, fun() -> maps:size(maps:map(fun(_, V) -> V + 1 end, Big100k)) end},
     {big_filter, 5, fun() -> maps:size(maps:filter(fun(K, _) -> K rem 2 =:= 0 end, Big100k)) end}
    ].

run(Only, Name, Times, F) ->
    case Only =:= all orelse lists:member(Name, Only) of
        false -> ok;
        true ->
            F(),
            %% This project's VM moves its clock only between slices of 10,000 reductions.
            spin(30000),
            T0 = erlang:monotonic_time(nanosecond),
            Answer = again(Times, F),
            spin(30000),
            T1 = erlang:monotonic_time(nanosecond),
            erlang:display({Name, (T1 - T0) div 1000, Answer})
    end.

spin(0) -> ok;
spin(N) -> spin(N - 1).

again(1, F) -> F();
again(N, F) -> F(), again(N - 1, F).

randoms(0, _) -> [];
randoms(N, X) -> Y = (X * 1103515245 + 12345) band 16#3fffffff, [Y bsr 8 | randoms(N - 1, Y)].

atoms() -> [alpha, beta, gamma, delta, epsilon, zeta, eta, theta, iota, kappa, lambda, mu, nu, xi, omicron, pi, rho, sigma, tau, upsilon,
            phi, chi, psi, omega, ok, error, undefined, true, false, nil, function, module, call, apply, 'fun', tuple, cons, literal, var, integer].

mixkey(I) when I rem 5 =:= 0 -> I;
mixkey(I) when I rem 5 =:= 1 -> I * 1.0;
mixkey(I) when I rem 5 =:= 2 -> {I, I * 1.0};
mixkey(I) when I rem 5 =:= 3 -> [I, a];
mixkey(I) -> integer_to_binary(I).

deep(0, X) -> {leaf, X, 1.5, <<"bin">>, "str"};
deep(N, X) -> [{node, N, deep(N - 1, X)}, #{left => deep(N - 1, X), n => N}].

count_less([H | T], X, N) when H < X -> count_less(T, X, N + 1);
count_less([_ | T], X, N) -> count_less(T, X, N);
count_less([], _, N) -> N.
count_same([H | T], X, N) when H =:= X -> count_same(T, X, N + 1);
count_same([_ | T], X, N) -> count_same(T, X, N);
count_same([], _, N) -> N.
count_equal([H | T], X, N) when H == X -> count_equal(T, X, N + 1);
count_equal([_ | T], X, N) -> count_equal(T, X, N);
count_equal([], _, N) -> N.

eq_times(0, _, _, S) -> S;
eq_times(N, A, B, S) when A =:= B -> eq_times(N - 1, A, B, S + 2);
eq_times(N, A, B, S) when A == B -> eq_times(N - 1, A, B, S + 1);
eq_times(N, A, B, S) -> eq_times(N - 1, A, B, S).
cmp_times(0, _, _, S) -> S;
cmp_times(N, A, B, S) when A < B -> cmp_times(N - 1, A, B, S + 1);
cmp_times(N, A, B, S) when A > B -> cmp_times(N - 1, A, B, S + 2);
cmp_times(N, A, B, S) -> cmp_times(N - 1, A, B, S).
eq_lists([A | As], [B | Bs], S) when A =:= B -> eq_lists(As, Bs, S + 1);
eq_lists([A | As], [B | Bs], S) when A == B -> eq_lists(As, Bs, S + 2);
eq_lists([_ | As], [_ | Bs], S) -> eq_lists(As, Bs, S);
eq_lists([], [], S) -> S.
lt_lists([A | As], [B | Bs], S) when A < B -> lt_lists(As, Bs, S + 1);
lt_lists([A | As], [B | Bs], S) when A >= B -> lt_lists(As, Bs, S);
lt_lists([], [], S) -> S.
members([{A, _, _} | T], Atoms, S) -> case lists:member(A, Atoms) of true -> members(T, Atoms, S + 1); false -> members(T, Atoms, S) end;
members([], _, S) -> S.
keyfinds([K | Ks], Pairs, S) -> case lists:keyfind(K, 1, Pairs) of {_, V} -> keyfinds(Ks, Pairs, S + V rem 3); false -> keyfinds(Ks, Pairs, S) end;
keyfinds([], _, S) -> S.
minmax([H | T], Lo, Hi) -> minmax(T, min(H, Lo), max(H, Hi));
minmax([], Lo, Hi) -> element(3, Lo) + element(3, Hi).

gets(0, _, _, _, S) -> S;
gets(N, [], All, M, S) -> gets(N - 1, All, All, M, S);
gets(N, [K | Ks], All, M, S) -> gets(N, Ks, All, M, S + maps:get(K, M)).
matches(0, _, S) -> S;
matches(N, M, S) -> #{alpha := A, zeta := Z, lambda := L} = M, matches(N - 1, M, S + A + Z + L).
gets_int(0, _, S) -> S;
gets_int(N, M, S) -> gets_int(N - 1, M, S + map_get((1 + N rem 30) * 3, M)).
gets_tuple(0, _, S) -> S;
gets_tuple(N, M, S) -> gets_tuple(N - 1, M, S + map_get({k, 1 + N rem 30}, M)).
gets_bin(0, _, S) -> S;
gets_bin(N, M, S) -> #{<<"17">> := A, <<"3">> := B} = M, gets_bin(N - 1, M, S + A + B).
gets_mix(0, _, S) -> S;
gets_mix(N, M, S) -> I = 1 + N rem 30, gets_mix(N - 1, M, S + case M of #{I := V} -> V; #{} -> 0 end + case maps:find(I * 1.0, M) of {ok, W} -> W; error -> 0 end).
misses(0, _, S) -> S;
misses(N, M, S) -> misses(N - 1, M, case maps:is_key(N, M) of true -> S + 1; false -> S end).
updates(0, M) -> map_get(alpha, M) + map_get(lambda, M);
updates(N, M) -> updates(N - 1, M#{alpha := N, lambda := N + 1}).
updates_int(0, M) -> maps:fold(fun(_, V, A) -> A + V end, 0, M);
updates_int(N, M) -> updates_int(N - 1, M#{(1 + N rem 30) * 3 := N}).
grows(0, S) -> S;
grows(N, S) -> grows(N - 1, S + maps:size(grow(30, #{}))).
grow(0, M) -> M;
grow(I, M) -> grow(I - 1, M#{(I * 7) rem 31 => I}).
shrinks(0, _, S) -> S;
shrinks(N, M, S) -> shrinks(N - 1, M, S + maps:size(shrink(30, M))).
shrink(0, M) -> M;
shrink(I, M) -> shrink(I - 1, maps:remove(((I * 7) rem 31) * 3, M)).
folds(0, _, S) -> S;
folds(N, M, S) -> folds(N - 1, M, maps:fold(fun(K, V, A) -> A + K + V end, S, M) rem 1000003).
to_lists(0, _, S) -> S;
to_lists(N, M, S) -> to_lists(N - 1, M, S + length(maps:to_list(M))).
iterates(0, _, S) -> S;
iterates(N, M, S) -> iterates(N - 1, M, iterate(maps:next(maps:iterator(M)), S) rem 1000003).
iterate(none, S) -> S;
iterate({K, V, I}, S) -> iterate(maps:next(I), S + K + V).
from_lists(0, _, S) -> S;
from_lists(N, L, S) -> from_lists(N - 1, L, S + maps:size(maps:from_list(L))).
merges(0, _, _, S) -> S;
merges(N, A, B, S) -> merges(N - 1, A, B, S + maps:size(maps:merge(A, A#{N => 1})) + maps:size(maps:merge(#{a => 1, N => 2}, B))).
keys_values(0, _, S) -> S;
keys_values(N, M, S) -> keys_values(N - 1, M, S + hd(maps:keys(M)) + hd(maps:values(M))).

big_gets(0, _, _, S) -> S;
big_gets(N, Size, M, S) -> big_gets(N - 1, Size, M, S + map_get(1 + (N * 7919) rem Size, M)).
big_misses(0, _, S) -> S;
big_misses(N, M, S) -> big_misses(N - 1, M, case M of #{-N := _} -> S + 1; #{} -> S end).
big_gets_tuple(0, _, S) -> S;
big_gets_tuple(N, M, S) -> big_gets_tuple(N - 1, M, S + map_get({k, 1 + (N * 7919) rem 20000, <<"x">>}, M)).
big_gets_bin([], _, S) -> S;
big_gets_bin([X | T], M, S) -> big_gets_bin(T, M, case maps:find(integer_to_binary((1 + X rem 20000) * 7919), M) of {ok, V} -> S + V; error -> S end).
big_updates(0, _, M) -> M;
big_updates(N, Size, M) -> big_updates(N - 1, Size, M#{1 + (N * 7919) rem Size := N}).
big_puts(0, M) -> M;
big_puts(N, M) -> big_puts(N - 1, M#{N * 7919 => N}).
big_removes(0, M) -> M;
big_removes(N, M) -> big_removes(N - 1, maps:remove(N * 2, M)).
