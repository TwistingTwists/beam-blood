%% Random steps of term comparison and of maps, to run on OTP and on this project's VM and compare line by line.
%%
%%   tm_fuzz:compare/0, tm_fuzz:maps/0     print one line per step: its number, what it did and a hash of all it answered
%%   SEED=n STEPS=n                        which steps, and how many (default 1 and 100000)
%%   RAW=1                                 a second hash per line of the answers as they are, with the order in which maps list
%%                                         their keys, the reductions the step took and the size of the heap after it. Only two
%%                                         builds of this VM agree in that.
%%   FULL=n                                prints the answers of step n in full
%%
%% Before hashing, maps become sorted lists of pairs, because Erlang leaves the order of the keys of a map open. Pids,
%% references and funs become what stays the same from one run to the next.
-module(tm_fuzz).
-export([compare/0, maps/0]).

%% ---- running

compare() -> run(fun compare_step/1, undefined).
maps() -> run(fun maps_step/1, pool()).

run(Step, State0) ->
    Seed = list_to_integer(os:getenv("SEED", "1")),
    Steps = list_to_integer(os:getenv("STEPS", "100000")),
    Raw = os:getenv("RAW", "0") =/= "0",
    Full = list_to_integer(os:getenv("FULL", "0")),
    put(seed, Seed * 7919 + 17),
    put(things, {self(), make_ref(), make_ref()}),
    loop(1, Steps, Step, State0, Raw, Full, []),
    ok.

loop(I, N, _, _, _, _, Lines) when I > N -> flush(Lines);
loop(I, N, Step, State0, Raw, Full, Lines) ->
    R0 = reductions(),
    {What, Answer, State} = if State0 =:= undefined -> {W, A} = Step(I), {W, A, undefined}; true -> Step(State0) end,
    R1 = reductions(),
    Line = [integer_to_list(I), $\s, atom_to_list(What), $\s, hash(canon(Answer)),
            case Raw of true -> [$\s, hash(plain(Answer)), $\s, integer_to_list(R1 - R0), $\s, integer_to_list(element(2, process_info(self(), total_heap_size)))]; false -> [] end, $\n],
    case I =:= Full of true -> erlang:display({What, canon(Answer)}); false -> ok end,
    case I rem 500 of
        0 -> flush([Line | Lines]), loop(I + 1, N, Step, State, Raw, Full, []);
        _ -> loop(I + 1, N, Step, State, Raw, Full, [Line | Lines])
    end.

flush(Lines) -> erlang:display_string(stdout, lists:flatten(lists:reverse(Lines))).

reductions() -> {reductions, R} = process_info(self(), reductions), R.

hash(T) -> hex(erlang:md5(term_to_binary(T, [{minor_version, 2}]))).
hex(<<A:32, _/binary>>) -> integer_to_list(A, 16).

%% What can be compared between two systems.
canon({'$raw_only', _}) -> skipped;
canon(T) when is_map(T) -> {'$map', order([{canon(K), canon(V)} || {K, V} <- maps:to_list(T)])};
canon([H | T]) -> [canon(H) | canon(T)];
canon(T) when is_tuple(T) -> list_to_tuple([canon(X) || X <- tuple_to_list(T)]);
canon(T) -> plain_leaf(T).

%% In the order in which maps have their keys, where an integer and a float are never the same.
order(L) -> lists:sort(fun(A, B) -> erts_internal:cmp_term(A, B) =< 0 end, L).

%% The same for terms that may have maps in them: by what they are without them.
ordered(L) -> [X || {_, X} <- order([{canon(X), X} || X <- L])].

%% OTP compares two maps of at most 32 keys key by key in the order in which it keeps them when it is asked for the order of
%% map keys (`erts_internal:cmp_term/2`), and it keeps atoms in the order of their numbers, which is another one in every
%% system. Such an answer is compared between builds of this VM only.
odd(T) when is_map(T) -> length([K || K <- maps:keys(T), is_atom(K)]) > 1 orelse lists:any(fun({K, V}) -> odd(K) orelse odd(V) end, maps:to_list(T));
odd([H | T]) -> odd(H) orelse odd(T);
odd(T) when is_tuple(T) -> odd(tuple_to_list(T));
odd(_) -> false.

exact(A, B) -> case odd(A) orelse odd(B) of true -> {'$raw_only', erts_internal:cmp_term(A, B)}; false -> erts_internal:cmp_term(A, B) end.

%% Whether there is something in a term that every system numbers in its own way, so that its hash is another one, too.
local(T) when is_map(T) -> local(maps:to_list(T));
local([H | T]) -> local(H) orelse local(T);
local(T) when is_tuple(T) -> local(tuple_to_list(T));
local(T) -> is_pid(T) orelse is_reference(T) orelse is_port(T) orelse is_function(T).

%% The same with maps as they are.
plain({'$raw_only', T}) -> plain(T);
plain(T) when is_map(T) -> {'$map', [{plain(K), plain(V)} || {K, V} <- maps:to_list(T)]};
plain([H | T]) -> [plain(H) | plain(T)];
plain(T) when is_tuple(T) -> list_to_tuple([plain(X) || X <- tuple_to_list(T)]);
plain(T) -> plain_leaf(T).

plain_leaf(T) when is_pid(T) -> '$pid';
plain_leaf(T) when is_reference(T) -> {R1, R2} = {element(2, get(things)), element(3, get(things))}, if T =:= R1 -> '$ref1'; T =:= R2 -> '$ref2'; true -> '$ref' end;
plain_leaf(T) when is_function(T) ->
    case erlang:fun_info(T, type) of
        {type, external} -> {'$export', erlang:fun_info(T, module), erlang:fun_info(T, name), erlang:fun_info(T, arity)};
        {type, local} -> {env, Env} = erlang:fun_info(T, env), {'$fun', erlang:fun_info(T, arity), erlang:fun_info(T, new_index), canon(Env)}
    end;
plain_leaf(T) -> T.

%% ---- random numbers: the same everywhere

rnd(N) ->
    X = (get(seed) * 1103515245 + 12345) band 16#7fffffff,
    put(seed, X),
    (X bsr 7) rem N.

pick(L) -> lists:nth(1 + rnd(length(L)), L).

%% ---- random terms

gen() -> gen(3).
gen(D) ->
    case rnd(if D =< 0 -> 12; true -> 20 end) of
        0 -> rnd(7) - 3;
        1 -> rnd(2001) - 1000;
        2 -> integer();
        3 -> float();
        4 -> float();
        5 -> atom();
        6 -> atom();
        7 -> bits();
        8 -> bits();
        9 -> [];
        10 -> other();
        11 -> rnd(7) - 3;
        12 -> [gen(D - 1) || _ <- lists:seq(1, rnd(4))];
        13 -> [gen(D - 1) || _ <- lists:seq(1, rnd(4))];
        14 -> list_to_tuple([gen(D - 1) || _ <- lists:seq(1, rnd(5))]);
        15 -> list_to_tuple([gen(D - 1) || _ <- lists:seq(1, rnd(5))]);
        16 -> maps:from_list([{gen(D - 1), gen(D - 1)} || _ <- lists:seq(1, rnd(5))]);
        17 -> [gen(D - 1) | gen(D - 1)];
        18 -> [$a + rnd(3) || _ <- lists:seq(1, rnd(6))];
        19 -> case rnd(12) of 0 -> maps:from_list([{key(rnd(60)), rnd(3)} || _ <- lists:seq(1, 25 + rnd(30))]); _ -> {atom(), rnd(5)} end
    end.

integer() ->
    K = rnd(9) - 4,
    case rnd(12) of
        0 -> (1 bsl 59) + K;
        1 -> -(1 bsl 59) + K;
        2 -> (1 bsl 63) + K;
        3 -> -(1 bsl 63) + K;
        4 -> (1 bsl 64) + K;
        5 -> -(1 bsl 64) + K;
        6 -> (1 bsl 53) + K;
        7 -> -(1 bsl 53) + K;
        8 -> (1 bsl (60 + rnd(140))) + K;
        9 -> -(1 bsl (60 + rnd(140))) + K;
        10 -> (rnd(1 bsl 20) bsl 40) + rnd(1 bsl 20);
        11 -> K * 1000000007
    end.

float() ->
    K = rnd(9) - 4,
    case rnd(14) of
        0 -> 0.0;
        1 -> -0.0;
        2 -> K * 1.0;
        3 -> K + 0.5;
        4 -> (rnd(2001) - 1000) * 1.0;
        5 -> 9007199254740992.0 + K;
        6 -> -9007199254740992.0 + K;
        7 -> 576460752303423488.0 * (1 + K);
        8 -> 18446744073709551616.0 * K;
        9 -> 1.0e300 * K;
        10 -> 5.0e-324 * K;
        11 -> erlang:float(integer());
        12 -> K / 3;
        13 -> 1.7976931348623157e308
    end.

atom() -> pick([a, b, ab, 'A', '', true, false, undefined, ok, nil, error, 'aa', 'a b', z, 'Z', '0', '\x{e4}', '\x{20ac}', abc, abd]).

bits() ->
    case rnd(10) of
        0 -> <<>>;
        1 -> <<(rnd(256))>>;
        2 -> pick([<<"a">>, <<"ab">>, <<"b">>, <<"abc">>, <<0>>, <<0, 0>>, <<255>>]);
        3 -> << <<(rnd(256))>> || _ <- lists:seq(1, rnd(12)) >>;
        4 -> << <<($a + rnd(2))>> || _ <- lists:seq(1, rnd(20)) >>;
        5 -> B = << <<($a + rnd(2))>> || _ <- lists:seq(1, 4 + rnd(12)) >>, S = rnd(4), binary:part(B, S, rnd(byte_size(B) - S));
        6 -> N = 1 + rnd(7), <<(rnd(1 bsl N)):N>>;
        7 -> N = 1 + rnd(7), <<($a + rnd(2)), (rnd(1 bsl N)):N>>;
        8 -> B = << <<($a + rnd(2))>> || _ <- lists:seq(1, 3 + rnd(6)) >>, N = 1 + rnd(15), <<_:N, Rest/bitstring>> = B, Rest;
        9 -> binary:copy(<<"ab">>, 100 + rnd(100))
    end.

other() ->
    {Pid, R1, R2} = get(things),
    X = rnd(3),
    case rnd(12) of
        0 -> Pid;
        1 -> R1;
        2 -> R2;
        3 -> fun erlang:abs/1;
        4 -> fun lists:sort/1;
        5 -> fun lists:sort/2;
        6 -> fun erlang:'+'/2;
        7 -> fun() -> X end;
        8 -> fun(Y) -> {X, Y} end;
        9 -> fun(Y) -> [X | Y] end;
        10 -> fun other/0;
        11 -> fun gen/1
    end.

%% A term near another one: itself, an equal one made anew, or one that differs somewhere.
near(T) ->
    case rnd(8) of
        0 -> T;
        1 -> copy(T);
        2 -> copy(T);
        3 -> gen();
        _ -> change(T)
    end.

copy(T) when is_integer(T) -> T + 0;
copy(T) when is_float(T) -> -(-T);
copy(T) when is_bitstring(T) -> <<_, Rest/bitstring>> = <<1, T/bitstring>>, case rnd(2) of 0 -> Rest; 1 -> <<T/bitstring>> end;
copy([H | T]) -> [copy(H) | copy(T)];
copy(T) when is_tuple(T) -> list_to_tuple([copy(X) || X <- tuple_to_list(T)]);
copy(T) when is_map(T) -> maps:from_list(lists:reverse([{copy(K), copy(V)} || {K, V} <- maps:to_list(T)]));
copy(T) -> T.

change(T) when is_integer(T) ->
    case rnd(5) of 0 -> T + 1; 1 -> T - 1; 2 -> -T; _ -> try erlang:float(T) catch _:_ -> T + 1 end end;
change(T) when is_float(T) ->
    %% Not `trunc(T)` as it is: OTP 28.5 and 29.1.2 answer an integer for -576460752303423488.0 that is not equal to itself written out.
    case rnd(5) of 0 -> T + 1.0; 1 -> -T; 2 -> T / 2; _ -> try list_to_integer(integer_to_list(trunc(T))) catch _:_ -> 0 end end;
change(T) when is_atom(T) -> atom();
change(T) when is_bitstring(T) ->
    case rnd(4) of 0 -> <<T/bitstring, (rnd(2)):1>>; 1 -> <<T/bitstring, (rnd(256))>>; 2 -> N = rnd(bit_size(T) + 1), <<P:N/bitstring, _/bitstring>> = T, P; 3 -> bits() end;
change([H | T]) ->
    case rnd(6) of 0 -> [change(H) | copy(T)]; 1 -> T; 2 -> [gen(1), H | T]; 3 -> [H | gen(1)]; _ -> [copy(H) | change(T)] end;
change([]) -> case rnd(2) of 0 -> [gen(1)]; 1 -> gen(1) end;
change(T) when is_tuple(T), tuple_size(T) > 0 ->
    I = 1 + rnd(tuple_size(T)),
    case rnd(6) of 0 -> erlang:append_element(T, gen(1)); 1 -> erlang:delete_element(I, T); _ -> setelement(I, copy(T), change(element(I, T))) end;
change(T) when is_map(T), map_size(T) > 0 ->
    {K, V} = pick(ordered(maps:to_list(T))),
    case rnd(6) of 0 -> maps:remove(K, T); 1 -> T#{gen(1) => gen(1)}; 2 -> (maps:remove(K, T))#{change(K) => V}; _ -> T#{K := change(V)} end;
change(_) -> gen().

%% ---- comparison

compare_step(I) ->
    case rnd(10) of
        N when N < 6 -> A = gen(), B = near(A), {pair, pair(A, B)};
        6 -> {sort, sorts()};
        7 -> {sort, sorts()};
        8 -> {search, searches()};
        9 -> case I rem 20 of 0 -> {table, table()}; _ -> A = gen(), B = near(A), C = near(B), {three, [pair(A, C), pair(C, B), literal(A), literal(B)]} end
    end.

pair(A, B) ->
    {A == B, A =:= B, A /= B, A =/= B, A < B, A =< B, A > B, A >= B, min(A, B), max(A, B), exact(A, B), exact(B, A),
     guards(A, B), same(A, B), [apply(erlang, Op, [X, Y]) || Op <- ['==', '=:=', '/=', '=/=', '<', '=<', '>', '>='], {X, Y} <- [{A, B}, {B, A}]],
     A, B}.

guards(A, B) ->
    {if A < B -> 1; true -> 0 end, if A =< B -> 1; true -> 0 end, if A > B -> 1; true -> 0 end, if A >= B -> 1; true -> 0 end,
     if A == B -> 1; true -> 0 end, if A /= B -> 1; true -> 0 end, if A =:= B -> 1; true -> 0 end, if A =/= B -> 1; true -> 0 end}.

same(A, A) -> yes;
same(_, _) -> no.

literal(1) -> one;
literal(1.0) -> one_float;
literal(+0.0) -> zero;
literal(-0.0) -> minus_zero;
literal(576460752303423488) -> large;
literal(a) -> a;
literal([]) -> nil;
literal(<<>>) -> empty;
literal(<<"ab">>) -> ab;
literal({a, 1}) -> a1;
literal({a, 1.0}) -> a1_float;
literal([a, 1]) -> list;
literal(#{a := 1}) -> map;
literal(M) when M =:= #{} -> no_keys;
literal(X) when X == 2 -> two;
literal(X) when X == {b, 2} -> b2;
literal(_) -> other.

some() ->
    L = [gen(2) || _ <- lists:seq(1, rnd(30))],
    case rnd(3) of 0 -> L; 1 -> L ++ [near(X) || X <- L]; 2 -> [near(X) || X <- L] ++ L ++ [copy(X) || X <- L] end.

sorts() ->
    L = some(),
    L2 = some(),
    Pairs = [{X, N} || {X, N} <- lists:zip(L, lists:seq(1, length(L)))],
    {lists:sort(L), lists:usort(L), lists:sort(fun(X, Y) -> X >= Y end, L), case odd(L) of true -> {'$raw_only', order(L)}; false -> order(L) end,
     lists:keysort(1, Pairs), lists:ukeysort(1, Pairs), lists:merge(lists:sort(L), lists:sort(L2)), lists:umerge(lists:usort(L), lists:usort(L2)),
     ordsets:union(ordsets:from_list(L), ordsets:from_list(L2)), ordsets:intersection(ordsets:from_list(L), ordsets:from_list(L2)),
     ordsets:subtract(ordsets:from_list(L), ordsets:from_list(L2)),
     case L of [] -> none; _ -> {lists:max(L), lists:min(L)} end, L, L2}.

searches() ->
    L = some(),
    L2 = some(),
    X = case L of [] -> gen(); _ -> near(pick(L)) end,
    Tuples = [case rnd(4) of 0 -> T; _ -> {T, N} end || {T, N} <- lists:zip(L, lists:seq(1, length(L)))],
    %% OTP looks for a small integer among floats as a float, so that 576460752303423483 finds 576460752303423488.0, to which it is
    %% not equal. So does this VM.
    Keys = {lists:keyfind(X, 1, Tuples), lists:keymember(X, 1, Tuples), lists:keysearch(X, 1, Tuples), lists:keyfind(X, 2, Tuples)},
    {lists:member(X, L), L -- L2, L2 -- L, (L ++ L2) -- [X], Keys, lists:delete(X, L), [Y || Y <- L, Y == X], [Y || Y <- L, Y =:= X], lists:usort(fun(P, Q) -> P =< Q end, L), X, L, L2}.

%% An ordered table has the order of terms, and `==` decides what one key is.
table() ->
    T = ets:new(t, [ordered_set]),
    L = some(),
    [ets:insert(T, {X, N}) || {X, N} <- lists:zip(L, lists:seq(1, length(L)))],
    X = case L of [] -> gen(); _ -> near(pick(L)) end,
    Answer = {ets:tab2list(T), ets:lookup(T, X), ets:member(T, X), ets:first(T), ets:last(T), ets:next(T, X), ets:prev(T, X), L, X},
    ets:delete(T),
    Answer.

%% ---- maps

%% Keys that come again and again: integers and floats of the same value, keys whose hashes are equal, and others.
key(I) ->
    case I rem 10 of
        0 -> I div 10;
        1 -> (I div 10) * 1.0;
        2 -> pick(lists:nth(1 + (I div 10) rem 6, crowds()));
        3 -> {k, I div 10};
        4 -> integer_to_binary(I div 10);
        5 -> lists:nth(1 + (I div 10) rem 20, [a, b, ab, 'A', '', true, false, undefined, ok, nil, error, 'aa', 'a b', z, 'Z', '0', '\x{e4}', '\x{20ac}', abc, abd]);
        6 -> [I div 10, a];
        7 -> case (I div 10) rem 4 of 0 -> 0.0; 1 -> -0.0; 2 -> (1 bsl 62) + I; 3 -> #{I div 10 => a} end;
        8 -> I;
        9 -> {I div 10, (I div 10) * 1.0, [<<"x">>]}
    end.

a_key() -> case rnd(12) of 0 -> gen(2); 1 -> near(key(rnd(400))); _ -> key(rnd(case rnd(3) of 0 -> 40; 1 -> 400; 2 -> 4000 end)) end.
a_value() -> case rnd(4) of 0 -> gen(1); _ -> rnd(5) end.

pool() -> list_to_tuple([#{} || _ <- lists:seq(1, 8)]).

%% A map that is not too long to be shown at each step: the whole of it, or its size and a few of its keys.
shown(M) when is_map(M), map_size(M) > 48 -> {size, map_size(M), [maps:find(key(rnd(400)), M) || _ <- lists:seq(1, 4)]};
shown(T) -> T.

maps_step(Pool) ->
    I = 1 + rnd(8),
    J = 1 + rnd(8),
    M = case rnd(40) of 0 -> gen(1); _ -> element(I, Pool) end,
    M2 = element(J, Pool),
    %% Nothing here may depend on the order in which a map lists its keys.
    K = case is_map(M) andalso map_size(M) > 0 andalso map_size(M) =< 64 andalso rnd(3) =:= 0 of
            true -> near(pick(ordered(maps:keys(M))));
            false -> a_key()
        end,
    V = a_value(),
    {What, Answer} = map_op(rnd(44), M, M2, K, V),
    New = case Answer of {ok, R} when is_map(R) -> setelement(I, Pool, R); _ -> Pool end,
    {What, case Answer of {ok, R2} when is_map(R2) -> {ok, shown(R2)}; _ -> Answer end, New}.

attempt(F) -> try {ok, F()} catch Class:Reason -> {Class, Reason} end.

map_op(0, M, _, K, V) -> {put, attempt(fun() -> M#{K => V} end)};
map_op(1, M, _, K, V) -> {put, attempt(fun() -> maps:put(K, V, M) end)};
map_op(2, M, _, K, V) -> {put, attempt(fun() -> M#{K => V, a_key() => V, a_key() => a_value()} end)};
map_op(3, M, _, K, V) -> {update, attempt(fun() -> M#{K := V} end)};
map_op(4, M, _, K, V) -> {update, attempt(fun() -> maps:update(K, V, M) end)};
map_op(5, M, _, K, _) -> {get, {attempt(fun() -> maps:get(K, M) end), attempt(fun() -> map_get(K, M) end), attempt(fun() -> maps:get(K, M, none) end),
                                attempt(fun() -> maps:find(K, M) end), attempt(fun() -> maps:is_key(K, M) end), attempt(fun() -> is_map_key(K, M) end), guarded(K, M), matched(K, M), K}};
map_op(6, M, M2, K, V) -> map_op(5, M, M2, K, V);
map_op(7, M, M2, K, V) -> map_op(5, M, M2, K, V);
map_op(8, M, _, K, _) -> {remove, attempt(fun() -> maps:remove(K, M) end)};
map_op(9, M, _, K, _) -> {take, attempt(fun() -> case maps:take(K, M) of {V, R} -> put(taken, V), R; error -> M end end)};
map_op(10, M, M2, _, _) -> {merge, attempt(fun() -> maps:merge(M, M2) end)};
map_op(11, M, M2, _, _) -> {merge, attempt(fun() -> maps:merge(M2, M) end)};
map_op(12, M, _, _, _) -> {merge, attempt(fun() -> maps:merge(M, maps:from_list([{a_key(), a_value()} || _ <- lists:seq(1, rnd(40))])) end)};
map_op(13, _, _, _, _) -> {from_list, attempt(fun() -> maps:from_list([{a_key(), a_value()} || _ <- lists:seq(1, rnd(70))]) end)};
map_op(14, _, _, _, V) -> {from_keys, attempt(fun() -> maps:from_keys([a_key() || _ <- lists:seq(1, rnd(70))], V) end)};
map_op(15, M, _, _, _) -> {to_list, attempt(fun() -> L = maps:to_list(M), {length(L), L =:= lists:zip(maps:keys(M), maps:values(M)), ordered(L) =:= ordered(walk(maps:next(maps:iterator(M)))), shown(M)} end)};
map_op(16, M, _, _, _) -> {ordered, attempt(fun() -> L = walk(maps:next(maps:iterator(M, ordered))), First = lists:sublist(L, 60), {case odd(maps:keys(M)) of true -> {'$raw_only', First}; false -> First end, L =:= lists:reverse(walk(maps:next(maps:iterator(M, reversed)))), length(L)} end)};
map_op(17, M, M2, _, _) -> {equal, attempt(fun() -> C = copy(M), {M == M2, M =:= M2, M < M2, M > M2, exact(M, M2), C == M, C =:= M, erts_internal:cmp_term(C, M), map_size(M), map_size(M2)} end)};
map_op(18, M, _, K, V) -> {differ, attempt(fun() -> C = (copy(M))#{K => V}, {M == C, M =:= C, M < C, exact(M, C), exact(C, M), maps:is_key(K, M), K, V} end)};
map_op(19, M, _, _, _) -> {grow, attempt(fun() -> lists:foldl(fun(_, A) -> A#{a_key() => a_value()} end, M, lists:seq(1, 1 + rnd(40))) end)};
map_op(20, M, _, _, _) -> {shrink, attempt(fun() -> lists:foldl(fun(X, A) -> maps:remove(X, A) end, M, [X || X <- ordered(maps:keys(M)), rnd(3) > 0]) end)};
map_op(21, M, _, _, _) -> {shrink, attempt(fun() -> lists:foldl(fun(X, A) -> maps:remove(X, A) end, M, lists:sublist(ordered(maps:keys(M)), rnd(12))) end)};
map_op(22, M, _, _, _) -> {fold, attempt(fun() -> ordered(maps:fold(fun(X, Y, A) when is_integer(Y) -> [{X, Y + 1} | A]; (_, _, A) -> A end, [], M)) =:= ordered([{X, Y + 1} || {X, Y} <- maps:to_list(M), is_integer(Y)]) end)};
map_op(23, M, _, _, _) -> {filter, attempt(fun() -> maps:filter(fun(X, Y) when is_integer(X) -> X rem 3 > 0 orelse Y =:= 1; (X, Y) -> is_float(X) orelse is_tuple(X) orelse Y =/= 0 end, M) end)};
map_op(24, M, _, _, _) -> {map, attempt(fun() -> maps:map(fun(_, Y) when is_integer(Y) -> Y + 1; (_, Y) -> Y end, M) end)};
map_op(25, M, M2, _, _) -> {with, attempt(fun() -> maps:with(lists:sublist(ordered(maps:keys(M2)), 40) ++ [a_key()], M) end)};
map_op(26, M, M2, _, _) -> {without, attempt(fun() -> maps:without(lists:sublist(ordered(maps:keys(M2)), 40) ++ [a_key()], M) end)};
map_op(27, M, M2, _, _) -> {intersect, attempt(fun() -> maps:intersect(M, M2) end)};
map_op(28, M, M2, _, _) -> {merge_with, attempt(fun() -> maps:merge_with(fun(_, X, Y) -> {X, Y} end, M, M2) end)};
map_op(29, _, _, _, _) -> {many, attempt(fun() -> N = rnd(3000), maps:from_list([{key(rnd(6000)), rnd(5)} || _ <- lists:seq(1, N)]) end)};
map_op(30, M, _, _, _) -> {crowd, attempt(fun() -> lists:foldl(fun(X, A) -> A#{X => a_value()} end, M, [X || X <- pick(crowds()), rnd(2) =:= 0]) end)};
map_op(31, M, _, _, _) -> {crowd, attempt(fun() -> lists:foldl(fun(X, A) -> maps:remove(X, A) end, M, [X || X <- pick(crowds()), rnd(2) =:= 0]) end)};
map_op(32, M, _, _, _) -> {whole, attempt(fun() -> {map_size(M), lists:sublist(ordered(maps:to_list(M)), 300)} end)};
map_op(33, M, _, K, V) -> {key_map, attempt(fun() -> Inner = M, #{Inner => V, K => Inner} end)};
map_op(34, _, _, K, V) -> {wrong, {attempt(fun() -> maps:get(K, V) end), attempt(fun() -> maps:put(K, V, K) end), attempt(fun() -> maps:merge(V, #{}) end), attempt(fun() -> maps:merge(#{}, K) end),
                                   attempt(fun() -> map_size(K) end), attempt(fun() -> maps:from_list(K) end), attempt(fun() -> maps:from_list([{K, V} | V]) end), attempt(fun() -> maps:remove(K, V) end),
                                   attempt(fun() -> maps:update(K, V, #{}) end), attempt(fun() -> maps:take(K, V) end), attempt(fun() -> maps:find(K, V) end), attempt(fun() -> V#{K := 1} end), attempt(fun() -> K#{V => 1} end),
                                   attempt(fun() -> ordered(maps:keys(K)) end), attempt(fun() -> ordered(maps:values(V)) end), forged(K, attempt(fun() -> ordered(maps:to_list(K)) end)), attempt(fun() -> maps:is_key(K, V) end), attempt(fun() -> ordered(walk(maps:next(maps:iterator(V)))) end)}};
map_op(35, M, _, _, _) -> {steps, attempt(fun() -> part(maps:next(maps:iterator(M)), 5 + rnd(60), M, 0) end)};
map_op(36, M, _, K, _) -> {sorted, attempt(fun() -> L = [M, copy(M), M#{K => 0}, maps:remove(K, M), #{}, #{K => M}, a, {}, [], [M], {M}], {[shown(X) || X <- lists:sort(L)], length(lists:usort(L))} end)};
map_op(37, M, _, _, _) -> {keys, attempt(fun() -> Ks = maps:keys(M), {case local(M) of true -> {'$raw_only', erlang:phash2(M)}; false -> erlang:phash2(M) end, length(Ks), lists:sublist(ordered(Ks), 80), lists:sublist(ordered(maps:values(M)), 80)} end)};
map_op(38, M, M2, _, _) -> {key_of_map, attempt(fun() -> Big = #{M => 1, M2 => 2, copy(M) => 3}, {map_size(Big), maps:find(copy(M2), Big), maps:find(M, Big)} end)};
map_op(39, M, _, _, _) -> {grow, attempt(fun() -> N = rnd(10000), lists:foldl(fun(X, A) -> A#{N + X => X} end, M, lists:seq(1, rnd(40))) end)};
map_op(40, M, _, _, _) -> {numbers, attempt(fun() -> N = rnd(40), M1 = M#{N => i, N * 1.0 => f}, {map_get(N, M1), map_get(N * 1.0, M1), maps:find(N + 0.0, M1), maps:is_key(N + 0.5, M1), map_size(M1) - map_size(M),
                                                       maps:find(0.0, M1#{0.0 => p}), maps:find(-0.0, M1#{0.0 => p}), maps:find(0, M1#{-0.0 => m}), maps:find(-0.0, M1#{-0.0 => m, 0.0 => p})} end)};
map_op(41, M, M2, K, V) -> map_op(rnd(5), M, M2, K, V);
map_op(42, M, M2, K, V) -> map_op(8 + rnd(2), M, M2, K, V);
map_op(43, M, _, _, _) -> {term, attempt(fun() -> B = binary_to_term(term_to_binary(M)), {B =:= M, B == M, map_size(B), maps:to_list(B) =:= maps:to_list(M)} end)}.

guarded(K, M) when is_map_key(K, M) -> {yes, map_get(K, M)};
guarded(_, _) -> no.

matched(K, #{a := A} = M) -> {a, A, case M of #{K := V} -> {yes, V}; #{} -> no end};
matched(K, M) -> case M of #{K := V, 0 := Z} -> {yes, V, Z}; #{K := V} -> {yes, V}; #{} -> no; _ -> wrong end.

%% `maps:to_list/1` also takes an iterator: a list cell in front of a map, if its head is a path that the map has. Which paths a
%% map with more than 32 keys has depends on the order in which it lists them. Those are compared between builds only.
forged([_ | M], Answer) when map_size(M) > 32 -> {'$raw_only', Answer};
forged(_, Answer) -> Answer.

walk(none) -> [];
walk({K, V, I}) -> [{K, V} | walk(maps:next(I))].

%% The first keys of a walk, and how many there were in all. Every key must come once.
part(none, _, M, N) -> {N =:= map_size(M), N};
part({K, V, I}, Left, M, N) ->
    V = map_get(K, M),
    case Left > 0 of
        true -> {Rest, Count} = part(maps:next(I), Left - 1, M, N + 1), {Rest, Count};
        false -> part(maps:next(I), 0, M, N + 1)
    end.

crowds() -> [[-447936631003020718,368737473179116047,59375912896490674,55913651034776387,34789749197399977,-484545571055378785,-219403614142886121,427587038352920913,110460345753752248,317749273642227185,-399870896648641809,19781509748321167,-498224404655280575,-403161971775376374],
  [63029035936335590,160152748072980553,488826918516884514,126888425977544685,364047657182464120,-19105423640884385,305418768270209225,4292627195327382,121859315160239188,376966016717673717,-469577831915318641,84665354769402660,111611726871916839,442223229088016853],
  [-491410632776397621,179106100542005732,-95107641656878989,195977977745678424,-110639792985767300,57134507099038180,13469604629993415,-169533896627388442,-201170969214623282,-74494681492424931,473830405810341783,-89470824309881789,210669770793789275,29826479869538028,-303717299635262593],
  [32433215670512935,273822667383020247,573333898420820950,-152039005164766203,332531861043352882,121966714067101594,-357214114727885415,-498711193167570568,-276416721401742592,118626883632004495,-152203324509692565,-437875084588410297],
  [33504524879824590,49531286641114032,350162998398093645,554396559442636922,30758215738695849,-249618375206591278,-101592752336696131,-90652787139508927,-380889335223954814,-455231359370351052,-231928572198254881,444302117521354211,-220776007305972193,269959895101374063,546055864466728483,-424225365999934571,-424217887428062693,-375615617699145456],
  [-50888511176719463,-295978399198562363,499780895796585776,22845626902625173,-82438439244416870,-541287489378957396,549125834414838753,-543047208032818900,328832121538772584,489249111651396388,-469144926909092464,-138281191932913612,505271731681694170,464601112867085772,-15146327792884585,18714320566110556,438275678831315512]].
