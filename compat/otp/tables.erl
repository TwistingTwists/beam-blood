%% Random work with tables, on OTP and on the VM. compare.py runs this on both and compares. steps.erl says how.
%%
%% A round makes two tables of random kinds and does 40 random things to them: single rows, whole tables, patterns, match
%% specifications, traversals, other processes. The order in which a table that is no `ordered_set` lists its rows is not
%% defined, so there the rows are put in order before they are compared.
-module(tables).
-export([again/0, one_round/1, tables/0]).
-import(steps, [attempt/1, in_another/1, many/3, pick/2, plain/1, random/2]).

-define(STEPS, 40).

tables() -> steps:print(?MODULE, 3000).
again() -> steps:again(?MODULE).

one_round(S) ->
    {T1, K1, S1} = new(one, S * 7919 + 1), {T2, K2, S2} = new(two, S1),
    put(kinds, [{T1, K1}, {T2, K2}]),
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{T, K}, SJ} = pick([{T1, K1}, {T1, K1}, {T2, K2}], SI),
        {{F, Arguments, Do}, SK} = step(T, K, SJ),
        {Elsewhere, SL} = random(15, SK),
        Said = case Elsewhere of 0 -> in_another(Do); _ -> attempt(Do) end,
        {{["ets:", atom_to_list(F)], steps:number(S, I), {plain(Arguments), Said, state(T, K)}}, SL} end, S2, lists:seq(1, ?STEPS)),
    [catch ets:delete(T) || T <- [T1, T2]],
    flush(),
    Lines.

flush() -> receive _ -> flush() after 0 -> ok end.

%% What there is after each step, in short.
state(T, {Kind, _}) ->
    case ets:info(T, size) of
        undefined -> gone;
        N -> {N, erlang:phash2(try rows(Kind, ets:tab2list(T)) catch error:_ -> private end)}
    end.

rows(ordered_set, L) -> L;
% Rows with the same key keep their order, but that is a matter of `lookup`.
rows(_, L) when is_list(L) -> lists:sort(fun(A, B) -> erts_internal:cmp_term(A, B) =< 0 end, L);
rows(_, X) -> X.

%% ---- tables

new(Name, S) ->
    {Kind, S1} = pick([set, set, ordered_set, ordered_set, bag, duplicate_bag], S), {Position, S2} = pick([1, 1, 1, 2], S1),
    {Access, S3} = pick([public, public, public, protected, private], S2),
    {More, S4} = options(S3), {Named, S5} = pick([[], [named_table]], S4),
    {ets:new(Name, [Kind, {keypos, Position}, Access] ++ More ++ Named), {Kind, Position}, S5}.
options(S) ->
    {A, S1} = pick([[], [], [{read_concurrency, true}], [{write_concurrency, true}], [{write_concurrency, auto}], [{decentralized_counters, true}]], S),
    {B, S2} = pick([[], [], [compressed]], S1),
    {A ++ B, S2}.

%% ---- steps: {Function, Arguments, what to do}

step(T, K = {Kind, _}, S0) ->
    Sorted = fun(X) -> rows(Kind, X) end,
    {N, S} = random(47, S0),
    case N of
        N when N < 5 -> {R, S1} = row(K, S), {{insert, [R], fun() -> ets:insert(T, R) end}, S1};
        N when N < 7 -> {L, S1} = many(6, fun(X) -> row(K, X) end, S), {{insert, [L], fun() -> ets:insert(T, L) end}, S1};
        7 -> {R, S1} = row(K, S), {{insert_new, [R], fun() -> ets:insert_new(T, R) end}, S1};
        8 -> {L, S1} = many(4, fun(X) -> row(K, X) end, S), {{insert_new, [L], fun() -> ets:insert_new(T, L) end}, S1};
        9 -> {X, S1} = key(S), {{lookup, [X], fun() -> ets:lookup(T, X) end}, S1};
        10 -> {X, S1} = key(S), {P, S2} = random(5, S1), {{lookup_element, [X, P], fun() -> {attempt(fun() -> ets:lookup_element(T, X, P) end), attempt(fun() -> ets:lookup_element(T, X, P, none) end)} end}, S2};
        11 -> {X, S1} = key(S), {{delete, [X], fun() -> ets:delete(T, X) end}, S1};
        12 -> {R, S1} = row(K, S), {{delete_object, [R], fun() -> ets:delete_object(T, R) end}, S1};
        13 -> {X, S1} = key(S), {{take, [X], fun() -> ets:take(T, X) end}, S1};
        14 -> {X, S1} = key(S), {{member, [X], fun() -> ets:member(T, X) end}, S1};
        N when N < 18 -> {X, S1} = key(S), {O, S2} = operations(S1), {D, S3} = row(K, S2), {Which, S4} = random(2, S3),
            {{update_counter, [X, O, D], case Which of 0 -> fun() -> ets:update_counter(T, X, O) end; _ -> fun() -> ets:update_counter(T, X, O, D) end end}, S4};
        18 -> {X, S1} = key(S), {O, S2} = changes(S1), {D, S3} = row(K, S2), {Which, S4} = random(2, S3),
            {{update_element, [X, O, D], case Which of 0 -> fun() -> ets:update_element(T, X, O) end; _ -> fun() -> ets:update_element(T, X, O, D) end end}, S4};
        19 -> {{first, [], fun() -> case Kind of ordered_set -> {ets:first(T), ets:last(T), ets:first_lookup(T), ets:last_lookup(T)}; _ -> {is_there(ets:first(T)), is_there(ets:last(T))} end end}, S};
        20 when Kind =:= ordered_set -> {X, S1} = key(S), {{next, [X], fun() -> {ets:next(T, X), ets:prev(T, X), ets:next_lookup(T, X), ets:prev_lookup(T, X)} end}, S1};
        20 -> {X, S1} = key(S), {{next, [X], fun() -> {is_key(T, ets:next(T, X)), is_key(T, ets:prev(T, X))} end}, S1};
        21 -> {{walk, [], fun() -> Sorted(lists:append([ets:lookup(T, X) || X <- keys(T, ets:first(T))])) end}, S};
        22 -> {{walk_back, [], fun() -> Sorted([X || {X, _} <- back(T, ets:last_lookup(T))]) end}, S};
        23 -> {M, S1} = random(3, S), {{delete_while_walking, [M], fun() -> ets:safe_fixtable(T, true), Said = Sorted([(try ets:delete(T, X) catch error:badarg -> badarg end) =:= true andalso X || X <- keys(T, ets:first(T)), erlang:phash2(X) rem 3 =< M]), Fixed = ets:info(T, fixed), ets:safe_fixtable(T, false), {Said, Fixed} end}, S1};
        24 -> {{slot, [], fun() -> Sorted(slots(T, 0)) end}, S};
        25 -> {{info, [], fun() -> [{I, info(T, I)} || I <- [binary, compressed, decentralized_counters, fixed, keypos, name, named_table, protection, read_concurrency, safe_fixed, safe_fixed_monotonic_time, size, type, write_concurrency, nothing, 1]] ++ [lists:sort([I || {I, _} <- ets:info(T)])] end}, S};
        N when N < 28 -> {P, S1} = pattern(K, S), {{match, [P], fun() -> Sorted(ets:match(T, P)) end}, S1};
        28 -> {P, S1} = pattern(K, S), {{match_object, [P], fun() -> Sorted(ets:match_object(T, P)) end}, S1};
        29 -> {P, S1} = pattern(K, S), {{match_delete, [P], fun() -> ets:match_delete(T, P) end}, S1};
        N when N < 34 -> {M, S1} = specification(K, S), {{select, [M], fun() -> Sorted(ets:select(T, M)) end}, S1};
        34 -> {M, S1} = specification(K, S), {{select_reverse, [M], fun() -> Sorted(ets:select_reverse(T, M)) end}, S1};
        35 -> {M, S1} = specification(K, S), {{select_count, [M], fun() -> ets:select_count(T, M) end}, S1};
        36 -> {M, S1} = specification(K, S), {{select_delete, [M], fun() -> ets:select_delete(T, M) end}, S1};
        37 -> {M, S1} = replacement(K, S), {{select_replace, [M], fun() -> ets:select_replace(T, M) end}, S1};
        N when N < 40 -> {M, S1} = specification(K, S), {L, S2} = pick([1, 2, 3, 10, 0, -1, a], S1), {F, S3} = pick([select, select_reverse], S2),
            {{F, [M, L], fun() -> parts(Kind, F, ets:F(T, M, L), M) end}, S3};
        40 -> {P, S1} = pattern(K, S), {L, S2} = pick([1, 2, 7], S1), {F, S3} = pick([match, match_object], S2), {{F, [P, L], fun() -> parts(Kind, F, ets:F(T, P, L), none) end}, S3};
        41 -> {{fold, [], fun() -> {Sorted(ets:foldl(fun(X, A) -> [X | A] end, [], T)), Sorted(ets:foldr(fun(X, A) -> [X | A] end, [], T))} end}, S};
        42 -> {M, S1} = specification(K, S), {L, S2} = many(5, fun(X) -> row(K, X) end, S1), {{match_spec_run, [M, L], fun() -> {ets:match_spec_run(L, ets:match_spec_compile(M)), attempt(fun() -> ets:test_ms(hd(L ++ [{}]), M) end)} end}, S2};
        43 -> {X, S1} = pick([{delete_all_objects, fun() -> ets:delete_all_objects(T) end}, {setopts, fun() -> {ets:setopts(T, {heir, none}), attempt(fun() -> ets:setopts(T, [{protection, public}, {x, y}]) end)} end},
                {delete, fun() -> ets:delete(T) end}, {rename, fun() -> plain(ets:rename(T, new_name)) end}, {whereis, fun() -> {plain(ets:whereis(one)), plain(ets:whereis(T))} end}], S),
            {{element(1, X), [], element(2, X)}, S1};
        44 -> {{to_another, [], fun() -> Of = [Tab || {Tab, _} <- get(kinds), Tab =/= T], ets:to_dets(T, none), Of end}, S};
        45 -> {{init_table, [], fun() -> L = ets:tab2list(T), {ets:init_table(T, fun(read) -> {L, fun(read) -> end_of_input end}; (close) -> ok end), length(L)} end}, S};
        46 -> {X, S1} = pick(odd(), S), {F, S2} = pick([insert, insert_new, lookup, delete_object, match, match_object, select, select_count, select_delete, select_replace, match_delete, member, take, next, info, safe_fixtable, rename, slot, setopts], S1),
            {{F, [wrong, X], fun() -> case ets:F(T, X) of L when F =:= slot, Kind =/= ordered_set -> is_list(L); L when F =:= next, Kind =/= ordered_set -> is_key(T, L); Y -> plain(Y) end end}, S2}
    end.

is_there('$end_of_table') -> no;
is_there(_) -> yes.
%% Which key comes next, or whether there is one, is not defined either.
is_key(_, '$end_of_table') -> true;
is_key(T, X) -> ets:member(T, X).
keys(_, '$end_of_table') -> [];
keys(T, X) -> [X | keys(T, ets:next(T, X))].
back(_, '$end_of_table') -> [];
back(T, {X, Rows}) -> [{X, Rows} | back(T, ets:prev_lookup(T, X))].
slots(T, I) -> case ets:slot(T, I) of '$end_of_table' -> []; L -> L ++ slots(T, I + 1) end.
info(T, I) ->
    case attempt(fun() -> ets:info(T, I) end) of
        L when I =:= binary, is_list(L) -> lists:sort([Size || {_, Size, _} <- L]);
        {{_, _, _}, L} when is_list(L) -> {time, [plain(X) || X <- L]};
        {Since, L} when is_integer(Since), is_list(L) -> {time, [plain(X) || X <- L]};
        X -> plain(X)
    end.

%% All parts of a search. How many there are in one is defined for ordered tables only.
parts(ordered_set, _, '$end_of_table', _) -> ['$end_of_table'];
parts(ordered_set, F, {L, C}, M) -> [L | parts(ordered_set, F, ets:F(again(F, C, M)), M)];
parts(Kind, F, X, M) -> rows(Kind, all_parts(F, X, M)).
all_parts(_, '$end_of_table', _) -> [];
all_parts(F, {L, C}, M) -> L ++ all_parts(F, ets:F(again(F, C, M)), M).
again(_, C, none) -> C;
again(_, C, M) -> ets:repair_continuation(C, M).

%% ---- random rows, patterns and specifications

key(S) -> pick([1, 2, 3, 4, 5, 6, 7, 1.0, 2.0, a, b, c, {a, 1}, {a, 2}, {b, 1.0}, {b, 1}, "ab", [1 | 2], <<"key">>, #{a => 1}, [], {}, 1 bsl 70, -1], S).
value(S) -> pick([1, 2, 3, 10, 0, -5, 2.5, a, b, "abc", {x, 1}, {x, {y, 2}}, [1, 2, 3], <<"bin">>, <<0:4000>>, #{k => 1}, #{k => 2, l => {x}}, 1 bsl 80, <<5:3>>], S).
row({_, 1}, S) -> {X, S1} = key(S), {L, S2} = many(3, fun value/1, S1), {list_to_tuple([X | L]), S2};
row({_, 2}, S) -> {X, S1} = key(S), {V, S2} = value(S1), {L, S3} = many(2, fun value/1, S2), {list_to_tuple([V, X | L]), S3}.

operations(S) ->
    One = fun(SI) -> {P, S1} = pick([1, 2, 2, 2, 3, 3, 4, 9], SI), {I, S2} = pick([1, 1, -1, 5, 1 bsl 62, 1.5, a], S1), {Limit, S3} = pick([3, 0, -2, 1 bsl 64], S2), {To, S4} = pick([0, 1, b], S3), {Kind, S5} = random(4, S4),
        {case Kind of 0 -> {P, I, Limit, To}; _ -> {P, I} end, S5} end,
    {Kind, S1} = random(3, S),
    case Kind of 0 -> pick([1, -2, 1 bsl 60, a], S1); 1 -> One(S1); 2 -> many(3, One, S1) end.
changes(S) ->
    One = fun(SI) -> {P, S1} = pick([1, 2, 2, 3, 3, 4, 0], SI), {V, S2} = value(S1), {{P, V}, S2} end,
    {Kind, S1} = random(2, S),
    case Kind of 0 -> One(S1); 1 -> many(3, One, S1) end.

%% A row with holes.
pattern(K, S) ->
    {Kind, S1} = random(12, S),
    case Kind of
        0 -> pick(['_', '$1', '$_', a, {}, {'_', '_', '_'}, {'$1', '$1'}, [a], {'$1', '$0', '$20'}], S1);
        _ -> {R, S2} = row(K, S1), {P, S3} = lists:mapfoldl(fun hole/2, S2, tuple_to_list(R)), {list_to_tuple(P), S3}
    end.
hole(X, S) ->
    {Kind, S1} = random(10, S),
    case Kind of
        N when N < 3 -> pick(['$1', '$2', '$3'], S1);
        N when N < 6 -> {'_', S1};
        6 when is_tuple(X), X =/= {} -> {L, S2} = lists:mapfoldl(fun hole/2, S1, tuple_to_list(X)), {list_to_tuple(L), S2};
        7 when is_list(X), length(X) > 1 -> {[hd(X) | '$2'], S1};
        _ -> {X, S1}
    end.

specification(K, S) ->
    {N, S1} = pick([1, 1, 1, 2, 3, 0], S),
    lists:mapfoldl(fun(_, SI) -> {P, S2} = pattern(K, SI), {G, S3} = many(2, fun(X) -> guard(3, X) end, S2), {B, S4} = body(S3), {{P, G, B}, S4} end, S1, lists:seq(1, N)).
body(S) ->
    {Kind, S1} = random(8, S),
    case Kind of
        N when N < 3 -> {['$_'], S1};
        3 -> {['$$'], S1};
        4 -> {[true], S1};
        5 -> {X, S2} = expression(2, S1), {[X], S2};
        6 -> {X, S2} = expression(2, S1), {Y, S3} = expression(1, S2), {[{{X, Y}}], S3};
        7 -> {L, S2} = many(3, fun(X) -> expression(2, X) end, S1), {L, S2}
    end.
%% What replaces a row has to keep its key, or it is refused.
replacement(K = {_, Position}, S) ->
    {Kind, S1} = random(4, S),
    {New, S2} = expression(2, S1),
    case Kind of
        0 -> specification(K, S2);
        1 -> {[{'$1', [], ['$1']}], S2};
        2 when Position =:= 1 -> {[{{'$1', '$2'}, [], [{{'$1', New}}]}], S2};
        2 -> {[{{'$2', '$1'}, [], [{{New, '$1'}}]}], S2};
        3 -> {[{'$1', [{'>', {size, '$1'}, 1}], [{setelement, 3 - Position, '$1', New}]}], S2}
    end.

guard(Depth, S) ->
    {Kind, S1} = random(10, S),
    case Kind of
        N when N < 5 -> {O, S2} = pick(['>', '<', '>=', '=<', '==', '=:=', '/=', '=/='], S1), {A, S3} = expression(Depth - 1, S2), {B, S4} = expression(Depth - 1, S3), {{O, A, B}, S4};
        N when N < 8 -> {T, S2} = pick([is_atom, is_float, is_integer, is_list, is_number, is_pid, is_tuple, is_map, is_binary, is_function, is_reference], S1), {A, S3} = expression(Depth - 1, S2), {{T, A}, S3};
        8 when Depth > 0 -> {O, S2} = pick(['and', 'or', 'xor', 'andalso', 'orelse'], S1), {A, S3} = guard(Depth - 1, S2), {B, S4} = guard(Depth - 1, S3), {{O, A, B}, S4};
        9 when Depth > 0 -> {A, S2} = guard(Depth - 1, S1), {{'not', A}, S2};
        _ -> pick([true, false, '$1', {is_record, '$_', a}, {is_record, '$_', a, 2}, {is_map_key, k, '$2'}, {unknown, 1}, a], S1)
    end.
expression(Depth, S) ->
    {Kind, S1} = random(14, S),
    case Kind of
        N when N < 5; Depth =< 0 -> pick(['$1', '$1', '$2', '$2', '$3', 1, 2, 0, a, 2.5, [], "ab", <<"bin">>], S1);
        5 -> {V, S2} = value(S1), {{const, V}, S2};
        N when N < 8 -> {O, S2} = pick(['+', '-', '*', 'div', 'rem', 'band', 'bor', 'bxor', 'bsl', 'bsr', '/'], S1), {A, S3} = expression(Depth - 1, S2), {B, S4} = expression(Depth - 1, S3), {{O, A, B}, S4};
        8 -> {O, S2} = pick([abs, hd, tl, length, size, round, trunc, 'bnot', '-', node, map_size, byte_size, bit_size, float, ceil], S1), {A, S3} = expression(Depth - 1, S2), {{O, A}, S3};
        9 -> {I, S2} = pick([1, 2, 3, 0, '$1'], S1), {{element, I, '$_'}, S2};
        10 -> {A, S2} = expression(Depth - 1, S1), {B, S3} = expression(Depth - 1, S2), {[A | B], S3};
        11 -> {A, S2} = expression(Depth - 1, S1), {#{k => A, '$1' => b}, S2};
        12 -> pick(['$_', '$$', {is_pid, {self}}, {node}, {map_get, k, '$2'}, {{}}, {{'$1'}}, {max, '$1', '$2'}, {min, 1, '$2'}, {binary_part, <<"abc">>, 0, 2}, {tuple_size, '$_'}], S1);
        13 -> {A, S2} = expression(Depth - 1, S1), {{{A, x}}, S2}
    end.

odd() -> [a, 1, -1, 1.5, [], {}, <<>>, [a | b], [{a, 1} | b], #{}, "abc", {1, 2, 3}, [{{'$1'}, [], []}], [{'$1', [], ['$1']}, x], [{'$1', [a | b], ['$1']}], [{{'$1', '_'}, [{'>', '$1'}], ['$2']}], true, self].
