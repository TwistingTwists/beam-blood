%% Random work with `atomics`, `counters` and `persistent_term`. compare.py runs this on OTP and on the VM. steps.erl says how.
-module(cells).
-export([again/0, cells/0, one_round/1]).
-import(steps, [attempt/1, in_another/1, pick/2, plain/1, random/2]).

cells() -> steps:print(?MODULE, 500).
again() -> steps:again(?MODULE).

one_round(S) ->
    {Signed, S1} = pick([true, false, none], S * 7919 + 1), {Kind, S2} = pick([[], [atomics], [write_concurrency]], S1), {Size, S3} = pick([1, 2, 5, 40], S2),
    A = atomics:new(Size, case Signed of none -> []; _ -> [{signed, Signed}] end),
    C = counters:new(Size, Kind),
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{M, F, Arguments}, SJ} = step(A, C, Size, SI),
        {Elsewhere, SK} = random(10, SJ),
        % What `write_concurrency` takes depends on the number of schedulers.
        Do = fun() -> case plain(erlang:apply(M, F, Arguments)) of #{memory := _} = Info when M =:= counters, Kind =:= [write_concurrency] -> Info#{memory := some}; X -> X end end,
        Said = case Elsewhere of 0 -> in_another(Do); _ -> attempt(Do) end,
        {{[atom_to_list(M), $:, atom_to_list(F)], steps:number(S, I), {plain(Arguments), Said, [attempt(fun() -> atomics:get(A, J) end) || J <- lists:seq(1, min(Size, 5))], [counters:get(C, J) || J <- lists:seq(1, min(Size, 5))],
            [persistent_term:get({cells, K}, none) || K <- [1, 2, 3]]}}, SK}
    end, S3, lists:seq(1, 60)),
    [persistent_term:erase({cells, K}) || K <- [1, 2, 3]],
    Lines.

step(A, C, Size, S) ->
    {N, S1} = random(24, S), {I, S2} = place(Size, S1), {V, S3} = value(S2), {W, S4} = value(S3), {K, S5} = pick([1, 1, 2, 2, 3, 4], S4),
    {case N of
        0 -> {atomics, put, [A, I, V]};
        1 -> {atomics, get, [A, I]};
        2 -> {atomics, add, [A, I, V]};
        3 -> {atomics, add_get, [A, I, V]};
        4 -> {atomics, sub, [A, I, V]};
        5 -> {atomics, sub_get, [A, I, V]};
        6 -> {atomics, exchange, [A, I, V]};
        7 -> {atomics, compare_exchange, [A, I, V, W]};
        8 -> {atomics, compare_exchange, [A, I, try atomics:get(A, I) catch _:_ -> 0 end, W]};
        9 -> {atomics, info, [A]};
        10 -> {counters, put, [C, I, V]};
        11 -> {counters, get, [C, I]};
        12 -> {counters, add, [C, I, V]};
        13 -> {counters, sub, [C, I, V]};
        14 -> {counters, info, [C]};
        15 -> {atomics, new, [few(V), []]};
        16 -> {counters, new, [2, [V]]};
        17 -> {persistent_term, put, [{cells, K}, V]};
        18 -> {persistent_term, put, [{cells, K}, {V, [W, <<0:800>>, #{a => V}]}]};
        19 -> {persistent_term, get, [{cells, K}]};
        20 -> {persistent_term, erase, [{cells, K}]};
        21 -> {persistent_term, get, [{cells, K}, W]};
        22 -> case erlang:function_exported(persistent_term, put_new, 2) of true -> {persistent_term, put_new, [{cells, K}, V]}; false -> {persistent_term, get, [{cells, K}]} end;
        23 -> {F, _} = pick([{atomics, get, [C, I]}, {counters, get, [A, I]}, {atomics, new, [2, [{signed, V}]]}, {atomics, new, [2, V]}, {counters, new, [few(V), []]}, {atomics, info, [V]}, {counters, info, [V]}, {atomics, put, [V, 1, 1]}], S5), F
    end, S5}.

%% No array for which the computer has too little memory.
few(N) when is_integer(N), N > 1000, N < 1 bsl 64 -> 1000;
few(X) -> X.
place(Size, S) -> {N, S1} = random(12, S), {case N of 0 -> 0; 1 -> Size + 1; 2 -> a; 3 -> -1; 4 -> 1 bsl 64; _ -> N rem Size + 1 end, S1}.
value(S) -> pick([0, 1, 2, -1, -2, 1000, 1 bsl 31, 1 bsl 59, -(1 bsl 59) - 1, 1 bsl 62, 1 bsl 63, (1 bsl 63) - 1, -(1 bsl 63), -(1 bsl 63) - 1, (1 bsl 64) - 1, 1 bsl 64, 1.0, a, [], "ab"], S).
