%% Calls every exported function of OTP's own library modules, and prints a hash of what each call answered: its value,
%% or class, reason and the stack trace down to this module. compare.py runs this on OTP and on the VM and compares. Of
%% calls whose hashes differ it asks `again/0` for all there is to see, because printing that for each call takes OTP minutes.
%%
%% The modules are those of the installation, so the same .beam files run on both sides. A table says which kinds of
%% arguments a function takes. Now and then one of them is replaced by something else, for the errors. A function that
%% is neither in the table nor in the list of those that cannot be compared stops the program, so none is forgotten.
-module(library).
-export([again/0, lists/0, maps/0, string/0, binary/0, trees/0, small/0, rand/0, more/0]).

lists() -> run([lists], 1000).
maps() -> run([maps], 1200).
string() -> run([string], 400).
binary() -> run([binary, base64], 700).
trees() -> run([gb_trees, gb_sets], 500).
small() -> run([orddict, queue], 500).
rand() -> run([rand], 300).
more() -> run([sets, ordsets, dict, proplists, array, calendar, unicode, json, uri_string], 200).

run(Modules, Times) ->
    [begin
        Exported = [FA || {F, _} = FA <- M:module_info(exports), F =/= module_info, F =/= behaviour_info],
        Table = [{F, length(hd(Kinds)), Kinds} || {F, Kinds} <- table(M)],
        [] = [{M, FA, not_covered} || {F, A} = FA <- Exported, not lists:any(fun({G, B, _}) -> {G, B} =:= {F, A} end, Table), not lists:member(FA, left_out(M))],
        lists:foldl(fun({F, A, Kinds}, S) ->
            case lists:member({F, A}, Exported) of
                true -> times(Times div 100, S, fun(S1) -> hundred(M, F, A, Kinds, S1) end);
                % Only another release has it.
                false -> S
            end end, erlang:phash2(M) + 1, Table)
    end || M <- Modules],
    ok.

times(0, S, _) -> S;
times(N, S, F) -> times(N - 1, F(S), F).

%% One write for many lines. OTP makes one for each part of a term with `erlang:display/1`. With FEWER=10 in the environment
%% these are ten calls and not a hundred.
hundred(M, F, A, Kinds, S) ->
    Name = [atom_to_list(M), $:, atom_to_list(F), $/, integer_to_list(A), $\s],
    {Lines, Last} = lists:mapfoldl(fun(_, S1) ->
        {Said, S2} = one(M, F, Kinds, S1),
        {[Name, integer_to_list(S1), $\s, integer_to_list(erlang:phash2(Said, 1 bsl 32)), $\n], S2} end, S, lists:seq(1, 100 div list_to_integer(os:getenv("FEWER", "1")))),
    erlang:display_string(stdout, lists:flatten(Lines)),
    Last.

%% The calls in the environment variable AGAIN, with commas in between: the hash, and what it is of.
again() ->
    [begin
        [M, F, A, S] = string:lexemes(Call, ":/ "),
        Module = list_to_atom(M),
        [Kinds] = [K || {G, [K1 | _] = K} <- table(Module), G =:= list_to_atom(F), length(K1) =:= list_to_integer(A)],
        {Said, _} = one(Module, list_to_atom(F), Kinds, list_to_integer(S)),
        erlang:display({erlang:phash2(Said, 1 bsl 32), Said})
    end || Call <- string:lexemes(os:getenv("AGAIN"), ",")],
    ok.

one(M, F, Kinds, S) ->
    {Kinds1, S1} = pick(Kinds, S),
    {Arguments, S2} = lists:mapfoldl(fun make/2, S1, Kinds1),
    {Odd, S3} = random(12, S2),
    {Given, S4} = case Odd of
        % These go on until they reach something, and never do from everywhere.
        0 when Arguments =/= [], F =/= seed58, F =/= bc64, {M, F} =/= {array, from} ->
            {At, S30} = random(length(Arguments), S3),
            {New, S31} = pick(odd(), S30),
            {lists:sublist(Arguments, At) ++ [New | lists:nthtail(At + 1, Arguments)], S31};
        _ -> {Arguments, S3}
    end,
    M =:= rand andalso rand:seed(exsss, {1, 2, S}),
    fresh(),
    Said = try result(M, F, apply(M, F, Given)) catch C:R:Trace -> {C, failure(M, R), place(M, R, Trace)} end,
    {{{M, F}, S, plain(Given), Said}, S4}.

fresh() -> case erlang:is_builtin(erlang, yield, 0) of true -> erlang:yield(); false -> true end.

%% ---- what is compared

%% The order of the keys of a map is not defined, so what depends on it is put in order.
result(maps, F, X) when F =:= keys; F =:= values; F =:= to_list -> plain(lists:sort(X));
result(maps, iterator, X) -> plain(lists:sort(maps:to_list(X)));
% If the head says that it is a tuple, the compiler believes that this never returns, and drops the rest.
result(maps, next, X) when X =/= none -> plain(lists:sort(maps:to_list(X)));
result(proplists, get_keys, X) -> plain(lists:sort(X));
result(json, F, X) when F =/= decode, F =/= decode_start, F =/= decode_continue -> try iolist_to_binary(X) catch _:_ -> plain(X) end;
result(_, _, X) -> plain(X).

%% With another order another element is the first to fail.
failure(maps, {Kind, _}) when Kind =:= badarity; Kind =:= badfun; Kind =:= bad_filter -> Kind;
failure(_, Reason) -> plain(Reason).

%% As long as it is about the library, and with lines. The JIT does two things the BEAM does not do without it: it forgets
%% who called a function whose last call is of something that is no fun, and has other lines for what was inlined.
place(_, {badfun, _}, Trace) -> plain(hd(Trace));
place(base64, badarg, [{erlang, F, A, L} | _]) -> plain({F, A, L});
place(M, _, Trace) -> [case T of {N, F, A, L} when is_list(A) -> {N, F, if M =:= maps, N =/= maps -> length(A); true -> plain(A) end, plain(L)}; _ -> plain(T) end || T <- lists:takewhile(fun(T) -> element(1, T) =/= ?MODULE end, Trace)].

plain(F) when is_function(F) -> case erlang:fun_info(F, type) of {type, external} -> F; _ -> {function, element(2, erlang:fun_info(F, arity))} end;
plain([H | T]) -> [plain(H) | plain(T)];
%% What binary:compile_pattern/1 makes is nobody's business.
plain({K, _}) when K =:= bm; K =:= ac -> K;
plain(T) when is_tuple(T) -> list_to_tuple([plain(E) || E <- tuple_to_list(T)]);
plain(M) when is_map(M) -> {map, lists:sort(fun(A, B) -> erts_internal:cmp_term(A, B) =< 0 end, [{plain(K), plain(V)} || K := V <- M])};
plain(X) when is_float(X) -> {float, <<X/float>>};
plain(X) when is_pid(X); is_reference(X); is_port(X) -> opaque;
plain(X) -> X.

%% ---- random values

random(N, S) -> Next = (S * 1103515245 + 12345) band 16#7fffffff, {(Next bsr 8) rem N, Next}.
pick(List, S) -> {I, S1} = random(length(List), S), {lists:nth(I + 1, List), S1}.

many(Most, Kind, S) -> {N, S1} = random(Most + 1, S), exactly(N, Kind, S1).
exactly(N, Kind, S) -> lists:mapfoldl(fun(_, S1) -> make(Kind, S1) end, S, lists:seq(1, N)).
with(Kind, S, F) -> {X, S1} = make(Kind, S), {F(X), S1}.

%% No number here is large, because functions make things as large as they are told.
odd() -> [a, -1, 1.5, [], {}, <<>>, [a | b], #{}, "abc", <<1:1>>, <<"xyz">>, {1, 2, 3}, 0, 13, fun() -> none end, fun erlang:abs/1, [[1], x], [{a, 1} | b], undefined, [-5]].

make({one_of, List}, S) -> pick(List, S);
make({list, Kind}, S) -> many(9, Kind, S);
make({tuple, Kinds}, S) -> {L, S1} = lists:mapfoldl(fun make/2, S, Kinds), {list_to_tuple(L), S1};
make({value, X}, S) -> {X, S};
make({made, F, Kind}, S) -> with(Kind, S, F);
make({longer, N, Kind}, S) -> many(N, Kind, S);
make({one_kind, Kinds}, S) -> {K, S1} = pick(Kinds, S), make(K, S1);

make(term, S) ->
    {Kind, S1} = random(14, S), {N, S2} = random(8, S1),
    case Kind of
        K when K < 6 -> {N, S2};
        6 -> {float(N), S2};
        7 -> {lists:nth(N + 1, [a, b, c, d, true, false, undefined, '']), S2};
        8 -> {integer_to_binary(N), S2};
        9 -> many(2, term, S2);
        10 -> {{N, a}, S2};
        11 -> {#{N => a}, S2};
        12 -> {-N * 1000000000000000000000, S2};
        13 -> {N + 0.5, S2}
    end;
make(small, S) -> random(12, S);
make(whole, S) -> with(small, S, fun(N) -> N - 4 end);
make(number, S) -> {N, S1} = random(40, S), pick([N, N - 20, N / 4, float(N)], S1);
make(list, S) -> many(12, term, S);
make(long_list, S) -> many(70, term, S);
make(numbers, S) -> many(12, number, S);
make(ordered, S) -> with(list, S, fun lists:sort/1);
make(ordered_once, S) -> with(list, S, fun lists:usort/1);
make(reversed, S) -> with(list, S, fun(L) -> lists:reverse(lists:sort(L)) end);
make(reversed_once, S) -> with(list, S, fun(L) -> lists:reverse(lists:usort(L)) end);
make(pair, S) -> make({tuple, [small, term]}, S);
make(pairs, S) -> many(12, pair, S);
make(ordered_pairs, S) -> with(pairs, S, fun(L) -> lists:keysort(1, L) end);
make(ordered_once_pairs, S) -> with(pairs, S, fun(L) -> lists:ukeysort(1, L) end);
make(reversed_pairs, S) -> with(pairs, S, fun(L) -> lists:reverse(lists:keysort(1, L)) end);
make(reversed_once_pairs, S) -> with(pairs, S, fun(L) -> lists:reverse(lists:ukeysort(1, L)) end);
make(place, S) -> pick([1, 1, 1, 2, 2, 3], S);
make(deep, S) -> many(6, {one_of, [a, 1, [], [b], [[c, 2], [], [[d]]], [[[]]], <<"e">>, {f}]}, S);

make(f1, S) -> pick([fun(X) -> X end, fun(X) -> {X} end, fun(X) -> erlang:phash2(X, 5) end, fun(X) when is_integer(X) -> X + 1 end, fun(X) -> [X, X] end], S);
make(test, S) -> pick([fun erlang:is_integer/1, fun(X) -> X > 3 end, fun(X) -> erlang:phash2(X) rem 2 =:= 0 end, fun(_) -> true end, fun(X) -> X =/= 2.0 end, fun(X) -> case X of 5 -> maybe_so; _ -> true end end], S);
make(chooser, S) -> pick([fun erlang:is_integer/1, fun(X) -> {true, {X}} end, fun(X) -> case erlang:phash2(X, 3) of 0 -> true; 1 -> false; _ -> {true, X} end end, fun(X) -> X =:= 3 orelse odd end], S);
make(f2, S) -> pick([fun(A, B) -> {A, B} end, fun(A, _) -> A end, fun(A, B) -> erlang:phash2({A, B}, 9) end, fun(A, B) when A =/= 5 -> [B, A] end], S);
make(f2_adding, S) -> pick([fun(A, B) -> [A | B] end, fun(A, _) -> A end, fun(A, B) -> erlang:phash2({A, B}) end, fun(A, B) -> A + B end], S);
make(f2_both, S) -> pick([fun(A, B) -> {A, [A | B]} end, fun(A, B) -> {{A}, B} end, fun(A, B) when is_integer(A) -> {B, A} end], S);
make(f3, S) -> pick([fun(A, B, C) -> {A, B, C} end, fun(_, B, _) -> B end, fun(A, B, C) -> erlang:phash2({A, B, C}, 9) end], S);
make(f4, S) -> pick([fun(A, B, C, D) -> {A, B, C, D} end, fun(_, B, _, _) -> B end], S);
make(f3_both, S) -> pick([fun(I, A, B) -> {A, [I | B]} end, fun(I, A, B) -> {{I, A}, B} end], S);
make(order, S) -> pick([fun(A, B) -> A =< B end, fun(A, B) -> A >= B end, fun(A, B) -> A < B end, fun(A, B) -> erlang:phash2(A, 4) =< erlang:phash2(B, 4) end, fun(_, _) -> true end], S);
make(padding, S) -> pick([fail, trim, {pad, 7}, {pad, {x, y}}, oops], S);
make(padding3, S) -> pick([fail, trim, {pad, {x, y, z}}, {pad, 7}, oops], S);

%% Up to 32 keys and none of them an atom: the BEAM keeps these in order, too.
make(map, S) -> {L, S1} = many(14, {tuple, [{one_of, [0, 1, 2, 3, 4, 5, 6, 7, 2.0, <<"k">>, {k}, [k], "kk", 1 bsl 70]}, term]}, S), {maps:from_list(L), S1};
make(large_map, S) -> {L, S1} = many(120, {tuple, [{one_of, lists:seq(1, 99)}, small]}, S), {maps:from_list(L), S1};
make(key, S) -> pick([0, 1, 2, 3, 4, 5, 6, 7, 2.0, <<"k">>, {k}, [k], "kk", 1 bsl 70, missing], S);
make(keys, S) -> many(5, key, S);
make(iterator, S) -> with({one_kind, [map, map, large_map]}, S, fun maps:iterator/1);
make(ordered_iterator, S) -> {O, S1} = pick([ordered, reversed, fun(A, B) -> A >= B end], S), {M, S2} = make(map, S1), {maps:iterator(M, O), S2};
%% Total, and the same in whichever order.
make(f3_any_order, S) -> pick([fun(K, V, A) -> erlang:phash2({K, V}) bxor erlang:phash2(A, 1) bxor (if is_integer(A) -> A; true -> 0 end) end], S);

make(character, S) -> pick("aabbc  .,XyZ-1" ++ [$\n, $\t, 16#E9, 16#DF, 16#130, 16#3A3, 16#20AC, 16#1F600, 16#301, 16#308, 16#FB01, 16#1C5, 16#200D], S);
make(characters, S) -> many(10, character, S);
make(cluster, S) -> pick(["e" ++ [16#301], "\r\n", [16#1F468, 16#200D, 16#1F469], "a", [16#1F1E8, 16#1F1ED], "x", " "], S);
make(clusters, S) -> with({list, cluster}, S, fun lists:append/1);
make(utf8, S) -> with({one_kind, [characters, clusters]}, S, fun unicode:characters_to_binary/1);
make(text, S) -> make({one_kind, [characters, characters, clusters, utf8, utf8, mixed, damaged]}, S);
make(mixed, S) -> many(3, {one_kind, [characters, utf8, character]}, S);
make(damaged, S) -> pick([<<"ab", 255, "cd">>, <<"x", 16#E2, 16#82>>, [$a, 16#D800], [16#110000], [<<16#C3>>, <<16#A9>>], [a], ["a" | b]], S);
make(plain_text, S) -> many(10, {one_of, "aabbcc  .,-19"}, S);
make(separators, S) -> pick([" ", "ab", ".,", "", [16#20AC], "\r\n", ["\r\n", " "], [[$e, 16#301]], " \t\n"], S);
make(pattern, S) -> make({one_kind, [separators, {one_of, ["a", "b", <<"a">>, "ab", <<"e">>, <<>>, "aa", [16#301]]}]}, S);
make(which, S) -> pick([leading, trailing, all, both, leading, trailing], S);
make(number_text, S) -> pick(["12", "-7x", "+3.5e2", "1.5", "x", "", "1.", ".5", "1e5", <<"12.25abc">>, <<"99999999999999999999999">>, " 1", "1.0e400", ["1", <<"2.5">>], "- 1", <<"-0.0">>, "1_000", <<"١"/utf8>>], S);
make(case_text, S) -> pick(["ß", "İstanbul", "ΣΑΣ", <<"straße"/utf8>>, "ǅ", "ﬁx", "HELLO world", <<"ÀÉ"/utf8>>, ["a", <<"Bc">>, $D], "e" ++ [16#301], "ŉ"], S);

make(byte, S) -> pick([0, 1, 97, 98, 255, 97, 98], S);
make(bytes, S) -> with({longer, 14, byte}, S, fun list_to_binary/1);
make(some_bytes, S) -> {N, S1} = random(3, S), with({longer, 3, byte}, S1, fun(L) -> list_to_binary([97 | lists:sublist(L, N)]) end);
make(long_bytes, S) -> {N, S1} = random(400, S), {B, S2} = make(some_bytes, S1), {binary:copy(B, N), S2};
make(needle, S) -> make({one_kind, [some_bytes, some_bytes, {list, some_bytes}, compiled]}, S);
%% Only a program that looks inside sees what a compiled pattern is.
make(compiled, S) -> with({one_kind, [some_bytes]}, S, fun binary:compile_pattern/1);
make(range, S) -> make({tuple, [small, whole]}, S);
make(split_options, S) -> many(2, {one_kind, [{one_of, [global, trim, trim_all, bad]}, {tuple, [{value, scope}, range]}]}, S);
make(replace_options, S) -> many(2, {one_kind, [{one_of, [global, global, {insert_replaced, 0}, {insert_replaced, [1, 1]}, {insert_replaced, 9}, bad]}, {tuple, [{value, scope}, range]}]}, S);
make(scope, S) -> many(1, {tuple, [{value, scope}, range]}, S);
make(replacement, S) -> make({one_kind, [some_bytes, bytes, {one_of, [fun(B) -> <<B/binary, "!">> end, fun(_) -> <<>> end, fun(_) -> none end]}]}, S);
make(hex, S) -> with(bytes, S, fun binary:encode_hex/1);
make(base64, S) -> {B, S1} = make({one_kind, [bytes, long_bytes]}, S), {M, S2} = pick([standard, urlsafe], S1), {P, S3} = pick([true, false], S2), {base64:encode(B, #{mode => M, padding => P}), S3};
make(base64_text, S) -> {T, S1} = make({one_kind, [base64, base64, {one_of, [<<"YQ">>, <<"YQ=">>, <<"YQ==">>, <<"YW Jj\n">>, <<"YW=Jj">>, <<"Y Q = =">>, "YWJj", <<"-_-_">>, <<"+/+/">>, <<"é"/utf8>>, <<"====">>]}]}, S), {D, S2} = random(4, S1),
    {case D of 0 when is_binary(T) -> binary_to_list(T); 1 when byte_size(T) > 60 -> <<(binary:part(T, 0, 30))/binary, "\r\n ", (binary:part(T, 30, byte_size(T) - 30))/binary>>; _ -> T end, S2};
make(base64_options, S) -> pick([#{}, #{mode => standard}, #{mode => urlsafe}, #{padding => false}, #{mode => urlsafe, padding => false}, #{mode => other}, #{padding => 1}], S);

make(tree, S) ->
    {L, S1} = make(pairs, S), {More, S2} = make(pairs, S1), {Gone, S3} = many(6, small, S2),
    {lists:foldl(fun gb_trees:delete_any/2, lists:foldl(fun({K, V}, T) -> gb_trees:enter(K, V, T) end, gb_trees:from_orddict(lists:ukeysort(1, L)), More), Gone), S3};
make(gb_set, S) ->
    {L, S1} = many(20, small, S), {Gone, S2} = many(6, small, S1), {More, S3} = many(5, term, S2),
    {lists:foldl(fun gb_sets:add/2, lists:foldl(fun gb_sets:delete_any/2, gb_sets:from_list(L), Gone), More), S3};
make(direction, S) -> pick([ordered, reversed], S);
make(orddict, S) -> with(pairs, S, fun orddict:from_list/1);
make(list_orddict, S) -> with({list, {tuple, [small, list]}}, S, fun orddict:from_list/1);
make(number_orddict, S) -> with({list, {tuple, [small, number]}}, S, fun orddict:from_list/1);
make(queue, S) ->
    {L, S1} = make(list, S), {In, S2} = many(6, term, S1), {Out, S3} = random(5, S2),
    {times(Out, lists:foldl(fun queue:in/2, queue:from_list(L), In), fun(Q) -> element(2, queue:out(Q)) end), S3};
make(queue_chooser, S) -> pick([fun erlang:is_integer/1, fun(X) -> [X, X] end, fun(X) -> case erlang:phash2(X, 3) of 0 -> true; 1 -> []; _ -> [{X}] end end], S);

make(algorithm, S) -> pick([exsss, exro928ss, exrop, exs1024s, exsp, exs64, exsplus, exs1024, dummy, mwc59, other], S);
make(random_seed, S) -> make({one_kind, [{tuple, [small, small, small]}, {one_of, [0, 1, -5, 1 bsl 64, 123456789012345678901234567890]}, {value, [1, 2]}]}, S);
make(random_state, S) -> {A, S1} = pick([exsss, exro928ss, exrop, exs1024s, exsp, exs64, exsplus, exs1024], S), {N, S2} = random(9, S1), {times(N, rand:seed_s(A, S), fun(R) -> element(2, rand:uniform_s(R)) end), S2};
make(exsp_state, S) -> with({one_of, [exsp, exsplus]}, S, fun(A) -> element(2, rand:seed_s(A, S)) end);
make(exro_state, S) -> {rand:exro928_seed([S, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, S + 1]), S};
make(range_end, S) -> pick([1, 2, 6, 1000, (1 bsl 58) - 1, 1 bsl 58, (1 bsl 58) + 1, 1 bsl 64, 1 bsl 200, 3 * (1 bsl 56)], S);
make(large_number, S) -> pick([0, 1, S, S * S, (1 bsl 58) - 1, (1 bsl 59) - 5, S bsl 27], S);

make(set, S) -> {L, S1} = make(list, S), {V, S2} = pick([1, 2], S1), {sets:from_list([X || X <- L, not is_atom(X)], [{version, V}]), S2};
make(ordset, S) -> with(list, S, fun ordsets:from_list/1);
make(dict, S) -> {L, S1} = many(60, pair, S), {More, S2} = many(60, {tuple, [{one_of, lists:seq(1, 90)}, term]}, S1), {Gone, S3} = make({one_of, [[], lists:seq(5, 70)]}, S2), {lists:foldl(fun dict:erase/2, dict:from_list(L ++ More), Gone), S3};
make(number_dict, S) -> with({list, {tuple, [small, number]}}, S, fun dict:from_list/1);
make(list_dict, S) -> with({list, {tuple, [small, list]}}, S, fun dict:from_list/1);
make(property_key, S) -> pick([a, b, c, no_a, d, 1, "x"], S);
make(properties, S) -> many(8, {one_kind, [property_key, {tuple, [property_key, term]}, {tuple, [property_key, {value, true}]}, {tuple, [property_key, {value, [1, 2]}]}, {tuple, [property_key]}, {value, {a, 1, 2}}]}, S);
make(aliases, S) -> many(3, {tuple, [property_key, property_key]}, S);
make(expansions, S) -> many(3, {tuple, [{one_kind, [property_key, {tuple, [property_key, small]}]}, properties]}, S);
make(stages, S) -> many(2, {one_kind, [{tuple, [{value, aliases}, aliases]}, {tuple, [{value, negations}, aliases]}, {tuple, [{value, expand}, expansions]}]}, S);
make(array, S) ->
    {Options, S1} = make(array_options, S), {Sets, S2} = many(12, {tuple, [{one_of, [0, 1, 2, 3, 5, 9, 10, 11, 40, 99, 100, 101, 1500]}, term]}, S1), {L, S3} = make({one_of, [short, long]}, S2),
    {lists:foldl(fun({I, V}, A) -> array:set(I, V, A) end, array:relax(case L of short -> array:new(Options); long -> array:from_list(lists:seq(1, 25), 7) end), Sets), S3};
make(array_options, S) -> many(2, {one_kind, [{one_of, [fixed, {fixed, false}, {default, x}, {default, 0}]}, {tuple, [{value, size}, small]}]}, S);
make(array_index, S) -> pick([0, 1, 2, 5, 9, 10, 24, 25, 99, 100, 1500, 1501], S);
make(indexed, S) -> with(pairs, S, fun(L) -> lists:ukeysort(1, L) end);

make(year, S) -> pick([0, 1, 4, 1600, 1900, 1969, 1970, 1999, 2000, 2024, 2025, 2100, 9999], S);
make(date, S) -> make({tuple, [year, {one_of, [1, 2, 3, 6, 11, 12, 13]}, {one_of, [1, 2, 15, 28, 29, 30, 31, 32]}]}, S);
make(good_date, S) -> make({tuple, [year, {one_of, [1, 2, 3, 6, 11, 12]}, {one_of, [1, 2, 15, 28]}]}, S);
make(time, S) -> make({tuple, [{one_of, [0, 1, 12, 23]}, {one_of, [0, 30, 59]}, {one_of, [0, 1, 59]}]}, S);
make(datetime, S) -> make({tuple, [good_date, time]}, S);
make(moment, S) -> pick([0, 1, -1, 86400, 951782400, 1735689599, 1735689600123, 1735689600123456789, -62167219200, 253402300799, 62167219200], S);
make(unit, S) -> pick([second, millisecond, microsecond, nanosecond, native, 1000, bad], S);
make(rfc3339, S) -> pick(["2024-02-29T12:00:00Z", "2024-02-29T12:00:00.123456789Z", "1985-04-12T23:20:50.52Z", "1996-12-19T16:39:57-08:00", "1990-12-31t23:59:60z", "1937-01-01T12:00:27.87+00:20", "2024-02-29 12:00:00+01:30", <<"2018-02-01T16:17:58.189Z">>, "2024-13-01T00:00:00Z", "x", "2024-02-30T00:00:00Z"], S);
make(rfc3339_options, S) -> many(3, {one_of, [{unit, millisecond}, {unit, second}, {unit, nanosecond}, {time_designator, $\s}, {offset, "Z"}, {offset, "-05:00"}, {offset, 3600}, {offset, "+01:30"}, {return, binary}, {unit, bad}]}, S);

make(encoding, S) -> pick([latin1, utf8, unicode, utf16, {utf16, little}, utf32, {utf32, big}, {utf32, little}, {utf8, bad}], S);
make(encoded, S) -> {T, S1} = make(text, S), {E, S2} = make(encoding, S1), {try unicode:characters_to_binary(T, unicode, E) of B when is_binary(B) -> B; _ -> <<1, 2, 3>> catch _:_ -> <<"abc">> end, S2};
make(code_point, S) -> pick([$a, $1, $_, $\s, 16#A0, 16#20AC, 16#1F600, 16#10FFFF, 16#110000, 16#D800, 16#3B1, 16#3000, -1], S);

make(json, S) ->
    {Kind, S1} = random(9, S),
    case Kind of
        0 -> pick([0, -1, 12345678901234567890, 17], S1);
        1 -> pick([1.5, -0.0, 1.0e100, 0.1], S1);
        2 -> pick([true, false, null, name], S1);
        3 -> make(utf8, S1);
        4 -> many(3, json, S1);
        5 -> with({longer, 3, {tuple, [json_key, json]}}, S1, fun maps:from_list/1);
        6 -> pick([<<"a\"b\\c/\n", 1, 127>>, <<"é€😀"/utf8>>, <<255>>, {a, b}, <<>>, [], #{}], S1);
        _ -> with({longer, 2, {tuple, [json_key, json]}}, S1, fun maps:from_list/1)
    end;
make(json_key, S) -> pick([<<"a">>, <<"b">>, <<"key">>, <<"é"/utf8>>], S);
make(json_text, S) ->
    {Kind, S1} = random(3, S),
    case Kind of
        0 -> pick([<<"[1, 2.5, -3e2, \"x\\u00e9\\n\"]">>, <<"{\"a\": {\"b\": [null, true, false]}}">>, <<" 1 ">>, <<"[1,]">>, <<"{\"a\" 1}">>, <<"nul">>, <<"\"\\ud83d\\ude00\"">>, <<"\"\\ud83d\"">>, <<"01">>, <<"1.">>, <<"-">>, <<"\"", 1, "\"">>,
                   <<"\"", 255, "\"">>, <<>>, <<"[">>, <<"{\"a\":1,\"a\":2}">>, <<"1 x">>, <<"1E400">>, <<"\"\\x\"">>, <<"[1e5, 1E-5, 0.1e+3]">>], S1);
        _ -> {J, S2} = make(json, S1), {try iolist_to_binary(json:encode(J)) catch _:_ -> <<"[]">> end, S2}
    end;
make(json_cut, S) -> {T, S1} = make(json_text, S), {N, S2} = random(byte_size(T) + 1, S1), {binary:part(T, 0, N), S2};
make(encoder, S) -> pick([fun json:encode_value/2, fun(X, _) when is_atom(X) -> json:encode_binary(atom_to_binary(X)); (X, E) -> json:encode_value(X, E) end], S);
make(formatter, S) -> pick([fun json:format_value/3], S);
make(format_state, S) -> pick([#{level => 0, col => 0, indent => 2, max => 100}, #{level => 1, col => 3, indent => 4, max => 20}], S);
make(decoders, S) -> pick([#{}, #{null => nil}, #{integer => fun erlang:binary_to_list/1}, #{array_push => fun(E, A) -> [{E} | A] end}, #{object_finish => fun(P, Old) -> {lists:reverse(P), Old} end}], S);

make(uri, S) -> pick(["http://user:pass@host.com:8080/a/b/../c?x=1&y=%20z#frag", "foo://example.com:8042/over/there?name=ferret#nose", <<"https://example.com">>, "mailto:a@b.c", "//host/path", "/a/./b/../../c", "?q", "#f", "", "a b", "http://[::1]:80/", <<"http://ex.com/%C3%A9">>,
    "http://ex.com:99999999999/", "HTTP://EX.com:80/%7Efoo", "urn:isbn:123", "http://host/ä", "../x/y", "g;x=1/../y", "http://%zz/"], S);
make(uri_map, S) -> with({longer, 5, {one_of, [{scheme, "http"}, {host, "h.com"}, {path, "/a b"}, {path, "p"}, {port, 80}, {port, undefined}, {query, "q=1"}, {fragment, <<"é"/utf8>>}, {userinfo, "u:p"}, {host, <<"::1">>}, {path, []}, {path, "//x"}]}}, S, fun maps:from_list/1);
make(query, S) -> pick(["a=1&b=2", <<"a=1&b=%20x+y">>, "a&b=", "a=%zz", "", <<"é=ü"/utf8>>, "a=1;b=2", "foo=%C3%A9&&"], S);
make(query_list, S) -> many(4, {tuple, [{one_of, ["a", "b c", <<"d">>, <<"é"/utf8>>, "&="]}, {one_of, ["1", "x y", true, <<"ü%"/utf8>>, "", false]}]}, S);
make(transcoding, S) -> many(2, {one_of, [{in_encoding, utf8}, {out_encoding, utf8}, {in_encoding, latin1}, {out_encoding, utf16}, {out_encoding, latin1}, {in_encoding, utf32}]}, S).

%% ---- which functions take what

table(lists) ->
    [{all, [[test, list]]}, {any, [[test, list]]}, {append, [[{list, list}]]}, {append, [[list, list], [list, term]]}, {concat, [[deep]]}, {delete, [[term, list]]}, {droplast, [[list]]}, {dropwhile, [[test, list]]},
     {duplicate, [[small, term]]}, {enumerate, [[list]]}, {enumerate, [[whole, list]]}, {enumerate, [[whole, whole, list]]}, {filter, [[test, list]]}, {filtermap, [[chooser, list]]}, {flatlength, [[deep]]},
     {flatmap, [[f1, list]]}, {flatten, [[deep]]}, {flatten, [[deep, list], [deep, term]]}, {foldl, [[f2_adding, term, list], [f2_adding, {value, []}, list]]}, {foldr, [[f2_adding, term, list], [f2_adding, {value, []}, list]]}, {foreach, [[f1, list]]},
     {join, [[term, list]]}, {keydelete, [[small, place, pairs]]}, {keyfind, [[small, place, pairs]]}, {keymap, [[f1, place, pairs]]}, {keymember, [[small, place, pairs]]}, {keymerge, [[place, ordered_pairs, ordered_pairs]]},
     {keyreplace, [[small, place, pairs, pair]]}, {keysearch, [[small, place, pairs]]}, {keysort, [[place, pairs]]}, {keystore, [[small, place, pairs, pair]]}, {keytake, [[small, place, pairs]]}, {last, [[list]]},
     {map, [[f1, list]]}, {mapfoldl, [[f2_both, {value, []}, list]]}, {mapfoldr, [[f2_both, {value, []}, list]]}, {max, [[list]]}, {member, [[term, list]]}, {merge, [[{list, ordered}]]}, {merge, [[ordered, ordered]]},
     {merge, [[order, ordered, ordered]]}, {merge3, [[ordered, ordered, ordered]]}, {min, [[list]]}, {nth, [[small, list]]}, {nthtail, [[small, list]]}, {partition, [[test, list]]}, {prefix, [[{list, small}, {list, small}], [{value, [1]}, {value, [1, 2]}]]},
     {reverse, [[list]]}, {reverse, [[list, list], [list, term]]}, {rkeymerge, [[place, reversed_pairs, reversed_pairs]]}, {rmerge, [[reversed, reversed]]}, {rmerge, [[order, reversed, reversed]]}, {rmerge3, [[reversed, reversed, reversed]]},
     {rukeymerge, [[place, reversed_once_pairs, reversed_once_pairs]]}, {rumerge, [[reversed_once, reversed_once]]}, {rumerge, [[order, reversed_once, reversed_once]]}, {rumerge3, [[reversed_once, reversed_once, reversed_once]]},
     {search, [[test, list]]}, {seq, [[whole, whole]]}, {seq, [[whole, whole, whole]]}, {sort, [[list], [long_list]]}, {sort, [[order, list], [order, long_list]]}, {split, [[small, list]]}, {splitwith, [[test, list]]}, {sublist, [[list, small]]},
     {sublist, [[list, small, small]]}, {subtract, [[list, list]]}, {suffix, [[{list, small}, {list, small}], [{value, [2]}, {value, [1, 2]}]]}, {sum, [[numbers]]}, {takewhile, [[test, list]]}, {ukeymerge, [[place, ordered_once_pairs, ordered_once_pairs]]},
     {ukeysort, [[place, pairs]]}, {umerge, [[{list, ordered_once}]]}, {umerge, [[ordered_once, ordered_once]]}, {umerge, [[order, ordered_once, ordered_once]]}, {umerge3, [[ordered_once, ordered_once, ordered_once]]}, {uniq, [[list], [long_list]]},
     {uniq, [[f1, list]]}, {unzip, [[pairs]]}, {unzip3, [[{list, {tuple, [term, term, term]}}]]}, {usort, [[list], [long_list]]}, {usort, [[order, list], [order, long_list]]}, {zf, [[chooser, list]]}, {zip, [[list, list], [pairs, pairs]]},
     {zip, [[list, list, padding]]}, {zip3, [[{value, [1, 2]}, {value, [a, b]}, {longer, 2, term}]]}, {zip3, [[list, list, list, padding3]]}, {zipwith, [[f2, list, list], [f2, {value, [1, 2]}, {value, [a, b]}]]}, {zipwith, [[f2, list, list, padding]]},
     {zipwith3, [[f3, list, list, list], [f3, {value, [1, 5]}, {value, [a, b]}, {value, [2, 3]}]]}, {zipwith3, [[f3, list, list, list, padding3]]}];
table(maps) ->
    Chooser = {one_of, [fun(_, V) -> is_integer(V) end, fun(K, V) -> erlang:phash2({K, V}) rem 2 =:= 0 end, fun(_, _) -> true end]},
    Changer = {one_of, [fun(K, V) -> {K, V} end, fun(_, V) -> [V] end]},
    Mixed = {one_of, [fun(_, V) -> {true, {V}} end, fun(K, V) -> case erlang:phash2({K, V}, 3) of 0 -> true; 1 -> false; _ -> {true, K} end end]},
    [{filter, [[Chooser, map], [Chooser, large_map], [Chooser, iterator]]}, {filtermap, [[Mixed, map], [Mixed, large_map], [Mixed, iterator]]}, {find, [[key, map], [small, large_map]]}, {fold, [[f3_any_order, small, map], [f3_any_order, small, large_map], [f3_any_order, small, iterator]]},
     {foreach, [[Changer, map], [Changer, large_map]]}, {from_keys, [[keys, term], [long_list, term]]}, {from_list, [[pairs], [long_list], [{longer, 90, {tuple, [{one_of, lists:seq(1, 60)}, term]}}]]}, {get, [[key, map], [small, large_map]]}, {get, [[key, map, term], [small, large_map, term]]},
     {groups_from_list, [[f1, list], [f1, long_list]]}, {groups_from_list, [[f1, f1, list]]}, {intersect, [[map, map], [large_map, large_map], [map, large_map]]}, {intersect_with, [[f3, map, map], [f3, large_map, large_map]]}, {is_iterator_valid, [[iterator], [ordered_iterator]]},
     {is_key, [[key, map], [small, large_map]]}, {iterator, [[map], [large_map]]}, {iterator, [[map, {one_of, [undefined, ordered, reversed, fun(A, B) -> A >= B end, bad]}]]}, {keys, [[map], [large_map]]}, {map, [[Changer, map], [Changer, large_map], [Changer, iterator]]},
     {merge, [[map, map], [large_map, large_map], [map, large_map], [large_map, map]]}, {merge_with, [[f3, map, map], [f3, large_map, large_map], [f3, map, large_map]]}, {new, [[]]}, {next, [[iterator], [ordered_iterator]]}, {put, [[key, term, map], [small, term, large_map]]},
     {remove, [[key, map], [small, large_map]]}, {size, [[map], [large_map]]}, {take, [[key, map], [small, large_map]]}, {to_list, [[map], [large_map], [iterator], [ordered_iterator]]}, {update, [[key, term, map], [small, term, large_map]]}, {update_with, [[key, f1, map], [small, f1, large_map]]},
     {update_with, [[key, f1, term, map], [small, f1, term, large_map]]}, {values, [[map], [large_map]]}, {with, [[keys, map], [long_list, large_map]]}, {without, [[keys, map], [long_list, large_map]]}];
table(string) ->
    [{casefold, [[case_text], [text]]}, {centre, [[plain_text, small]]}, {centre, [[plain_text, small, character]]}, {chars, [[character, small]]}, {chars, [[character, small, list]]}, {chomp, [[text], [{one_of, ["a\n", "a\r\n", <<"a\n\n">>, "\n", [<<"a\r">>, "\n"]]}]]},
     {chr, [[plain_text, character]]}, {concat, [[plain_text, plain_text]]}, {copies, [[plain_text, small]]}, {cspan, [[plain_text, plain_text]]}, {equal, [[text, text], [case_text, case_text]]}, {equal, [[case_text, case_text, {one_of, [true, false]}]]},
     {equal, [[case_text, case_text, {one_of, [true, false]}, {one_of, [none, nfc, nfd, nfkc, nfkd, bad]}]]}, {find, [[text, pattern]]}, {find, [[text, pattern, which]]}, {is_empty, [[text], [{one_of, ["", <<>>, [[], <<>>], [[]]]}]]}, {jaro_similarity, [[text, text], [plain_text, plain_text]]},
     {join, [[{list, plain_text}, plain_text]]}, {left, [[plain_text, small]]}, {left, [[plain_text, small, character]]}, {len, [[plain_text]]}, {length, [[text]]}, {lexemes, [[text, separators]]}, {list_to_float, [[number_text]]}, {list_to_integer, [[number_text]]}, {lowercase, [[case_text], [text]]},
     {next_codepoint, [[text]]}, {next_grapheme, [[text]]}, {nth_lexeme, [[text, small, separators]]}, {pad, [[text, small]]}, {pad, [[text, small, which]]}, {pad, [[text, small, which, {one_kind, [character, cluster]}]]}, {prefix, [[text, pattern]]}, {rchr, [[plain_text, character]]},
     {replace, [[text, pattern, pattern]]}, {replace, [[text, pattern, pattern, which]]}, {reverse, [[text]]}, {right, [[plain_text, small]]}, {right, [[plain_text, small, character]]}, {rstr, [[plain_text, {one_of, ["a", "ab", ""]}]]}, {slice, [[text, small]]}, {slice, [[text, small, {one_of, [0, 1, 3, 20, infinity]}]]},
     {span, [[plain_text, plain_text]]}, {split, [[text, pattern]]}, {split, [[text, pattern, which]]}, {str, [[plain_text, {one_of, ["a", "ab", ""]}]]}, {strip, [[plain_text]]}, {strip, [[plain_text, {one_of, [left, right, both]}]]}, {strip, [[plain_text, {one_of, [left, right, both]}, character]]},
     {sub_string, [[plain_text, small]]}, {sub_string, [[plain_text, small, small]]}, {sub_word, [[plain_text, small]]}, {sub_word, [[plain_text, small, character]]}, {substr, [[plain_text, small]]}, {substr, [[plain_text, small, small]]}, {take, [[text, separators]]}, {take, [[text, separators, {one_of, [true, false]}]]},
     {take, [[text, separators, {one_of, [true, false]}, which]]}, {titlecase, [[case_text], [text]]}, {to_float, [[number_text]]}, {to_graphemes, [[text]]}, {to_integer, [[number_text]]}, {to_lower, [[plain_text], [case_text], [character]]}, {to_upper, [[plain_text], [case_text], [character]]}, {tokens, [[plain_text, separators]]},
     {trim, [[text]]}, {trim, [[text, which]]}, {trim, [[text, which, separators]]}, {uppercase, [[case_text], [text]]}, {words, [[plain_text]]}, {words, [[plain_text, character]]}];
table(binary) ->
    [{at, [[bytes, small]]}, {bin_to_list, [[bytes]]}, {bin_to_list, [[bytes, range]]}, {bin_to_list, [[bytes, small, whole]]}, {copy, [[bytes], [long_bytes]]}, {copy, [[bytes, small]]}, {decode_hex, [[hex], [bytes], [{one_of, [<<"0aFf">>, <<"0g">>, <<"abc">>]}]]}, {decode_unsigned, [[bytes]]}, {decode_unsigned, [[bytes, {one_of, [big, little, x]}]]},
     {encode_hex, [[bytes], [long_bytes]]}, {encode_hex, [[bytes, {one_of, [uppercase, lowercase, x]}]]}, {encode_unsigned, [[large_number]]}, {encode_unsigned, [[large_number, {one_of, [big, little, x]}]]}, {first, [[bytes]]}, {join, [[{list, bytes}, some_bytes]]}, {last, [[bytes]]}, {list_to_bin, [[{list, {one_kind, [byte, bytes, {list, byte}]}}]]},
     {longest_common_prefix, [[{list, bytes}], [{value, [<<"abcd">>, <<"abx">>]}]]}, {longest_common_suffix, [[{list, bytes}], [{value, [<<"dcba">>, <<"xba">>]}]]}, {match, [[bytes, needle], [long_bytes, needle]]}, {match, [[bytes, needle, scope]]}, {matches, [[bytes, needle], [long_bytes, some_bytes]]}, {matches, [[bytes, needle, scope]]},
     {part, [[bytes, range]]}, {part, [[bytes, small, whole]]}, {replace, [[bytes, needle, replacement]]}, {replace, [[bytes, needle, replacement, replace_options], [long_bytes, some_bytes, replacement, {value, [global]}]]}, {split, [[bytes, needle]]}, {split, [[bytes, needle, split_options], [long_bytes, some_bytes, {value, [global]}]]}];
table(base64) ->
    [{F, [[base64_text]]} || F <- [decode, decode_to_string, mime_decode, mime_decode_to_string]] ++ [{F, [[base64_text, base64_options]]} || F <- [decode, decode_to_string, mime_decode, mime_decode_to_string]] ++
        [{F, [[bytes], [long_bytes], [{list, byte}]]} || F <- [encode, encode_to_string]] ++ [{F, [[bytes, base64_options], [long_bytes, base64_options], [{list, byte}, base64_options]]} || F <- [encode, encode_to_string]] ++
        [{format_error, [[{value, badarg}, {value, [{base64, decode, [<<"x">>], [{error_info, #{cause => #{1 => <<"y">>}}}]}]}], [term, {value, [{base64, decode, [<<"x">>], []}]}]]}];
table(gb_trees) ->
    [{balance, [[tree]]}, {delete, [[small, tree]]}, {delete_any, [[small, tree]]}, {empty, [[]]}, {enter, [[small, term, tree]]}, {from_list, [[pairs]]}, {from_orddict, [[ordered_once_pairs]]}, {get, [[small, tree]]}, {insert, [[small, term, tree]]}, {is_defined, [[small, tree]]}, {is_empty, [[tree]]}, {iterator, [[tree]]}, {iterator, [[tree, direction]]},
     {iterator_from, [[small, tree]]}, {iterator_from, [[small, tree, direction]]}, {keys, [[tree]]}, {larger, [[small, tree]]}, {largest, [[tree]]}, {lookup, [[small, tree]]}, {map, [[f2, tree]]}, {next, [[{made, fun gb_trees:iterator/1, tree}], [{made, fun(T) -> gb_trees:iterator(T, reversed) end, tree}]]}, {size, [[tree]]}, {smaller, [[small, tree]]},
     {smallest, [[tree]]}, {take, [[small, tree]]}, {take_any, [[small, tree]]}, {take_largest, [[tree]]}, {take_smallest, [[tree]]}, {to_list, [[tree]]}, {update, [[small, term, tree]]}, {values, [[tree]]}];
table(gb_sets) ->
    [{F, [[small, gb_set], [term, gb_set]]} || F <- [add, add_element, del_element, delete, delete_any, insert, is_element, is_member, larger, smaller, iterator_from]] ++ [{F, [[gb_set, gb_set]]} || F <- [difference, intersection, is_disjoint, is_equal, is_subset, subtract, union]] ++
        [{F, [[gb_set]]} || F <- [balance, is_empty, is_set, iterator, largest, size, smallest, take_largest, take_smallest, to_list]] ++ [{F, [[{list, gb_set}]]} || F <- [intersection, union]] ++
        [{empty, [[]]}, {new, [[]]}, {filter, [[test, gb_set]]}, {filtermap, [[chooser, gb_set]]}, {map, [[f1, gb_set]]}, {fold, [[f2_adding, {value, []}, gb_set]]}, {from_list, [[list], [long_list]]}, {from_ordset, [[ordered_once]]}, {singleton, [[term]]}, {iterator, [[gb_set, direction]]}, {iterator_from, [[small, gb_set, direction]]},
         {next, [[{made, fun gb_sets:iterator/1, gb_set}], [{made, fun(T) -> gb_sets:iterator(T, reversed) end, gb_set}]]}];
table(orddict) -> dictionary(orddict, list_orddict, number_orddict);
table(dict) -> dictionary(dict, list_dict, number_dict);
table(queue) ->
    [{F, [[queue]]} || F <- [daeh, drop, drop_r, get, get_r, head, init, is_empty, is_queue, lait, last, len, liat, out, out_r, peek, peek_r, reverse, tail, to_list]] ++ [{F, [[test, queue]]} || F <- [all, any, delete_with, delete_with_r]] ++ [{F, [[term, queue]]} || F <- [cons, delete, delete_r, in, in_r, member]] ++
        [{filter, [[test, queue], [queue_chooser, queue]]}, {filtermap, [[chooser, queue]]}, {fold, [[f2_adding, {value, []}, queue]]}, {from_list, [[list]]}, {join, [[queue, queue]]}, {new, [[]]}, {snoc, [[queue, term]]}, {split, [[small, queue]]}];
table(rand) ->
    [{bytes, [[small]]}, {bytes_s, [[small, random_state]]}, {export_seed, [[]]}, {export_seed_s, [[random_state]]}, {jump, [[]]}, {jump, [[random_state]]}, {normal, [[]]}, {normal, [[number, number]]}, {normal_s, [[random_state]]}, {normal_s, [[number, number, random_state]]}, {seed, [[random_state]]}, {seed, [[algorithm, random_seed]]}, {seed_s, [[random_state]]},
     {seed_s, [[algorithm, random_seed]]}, {shuffle, [[list], [long_list]]}, {shuffle_s, [[list, random_state], [long_list, random_state]]}, {uniform, [[]]}, {uniform, [[range_end]]}, {uniform_real, [[]]}, {uniform_real_s, [[random_state]]}, {uniform_s, [[random_state]]}, {uniform_s, [[range_end, random_state]]}, {exsp_next, [[exsp_state]]}, {exsp_jump, [[exsp_state]]},
     {exro928_jump_2pow20, [[exro_state]]}, {exro928_jump_2pow512, [[exro_state]]}, {exro928_next, [[exro_state]]}, {exro928_next_state, [[exro_state]]}, {exro928_seed, [[{value, lists:seq(1, 16)}]]}, {seed58, [[small, large_number]]}, {splitmix64_next, [[large_number]]}, {mwc59_seed, [[large_number]]}] ++
        [{F, [[{made, fun rand:mwc59_seed/1, small}]]} || F <- [mwc59, mwc59_float, mwc59_value, mwc59_value32]] ++ [{bc64, [[large_number]]}, {float2str, [[{one_of, [1.5, 0.1, 0.0, -2.25, 1.0e300]}]]}, {make_float, [[{one_of, [0, 1]}, {one_of, [0, 1, 1023, 2046]}, {one_of, [0, 1, 1 bsl 51]}]]}];
table(sets) -> sets(set) ++ [{from_list, [[list, {value, [{version, 1}]}], [list, {value, [{version, 2}]}], [list, {value, [bad]}]]}, {new, [[{one_of, [[], [{version, 1}], [{version, 2}], [bad]]}]]}];
table(ordsets) -> sets(ordset);
table(proplists) ->
    [{F, [[property_key, properties]]} || F <- [append_values, delete, get_all_values, get_bool, get_value, is_defined, lookup, lookup_all]] ++ [{F, [[properties]]} || F <- [compact, get_keys, to_map, unfold]] ++
        [{expand, [[expansions, properties]]}, {from_map, [[map]]}, {get_value, [[property_key, properties, term]]}, {normalize, [[properties, stages]]}, {property, [[property_key], [{tuple, [property_key, term]}]]}, {property, [[property_key, term]]}, {split, [[properties, {list, property_key}]]}, {substitute_aliases, [[aliases, properties]]},
         {substitute_negations, [[aliases, properties]]}, {to_map, [[properties, stages]]}];
table(array) ->
    Low = array_index, Fold = {one_of, [fun(I, X, A) -> [{I, X} | A] end]},
    [{F, [[array]]} || F <- [default, fix, is_array, is_fix, relax, resize, size, sparse_size, sparse_to_list, sparse_to_orddict, to_list, to_orddict, upgrade]] ++ [{F, [[Fold, {value, []}, array]]} || F <- [foldl, foldr, sparse_foldl, sparse_foldr]] ++ [{F, [[Low, Low, Fold, {value, []}, array]]} || F <- [foldl, foldr, sparse_foldl, sparse_foldr]] ++
        [{F, [[f3_both, {value, []}, array]]} || F <- [mapfoldl, mapfoldr, sparse_mapfoldl, sparse_mapfoldr]] ++ [{F, [[Low, Low, f3_both, {value, []}, array]]} || F <- [mapfoldl, mapfoldr, sparse_mapfoldl, sparse_mapfoldr]] ++
        [{append, [[term, array]]}, {prepend, [[term, array]]}, {concat, [[array, array]]}, {concat, [[{longer, 3, array}]]}, {from, [[{one_of, [fun(0) -> done; (N) -> {N, N - 1} end]}, small]]}, {from, [[{one_of, [fun(0) -> done; (N) -> {N, N - 1} end]}, small, term]]}, {from_list, [[list], [long_list]]}, {from_list, [[list, term]]}, {from_orddict, [[indexed]]}, {from_orddict, [[indexed, term]]},
         {get, [[Low, array]]}, {map, [[f2, array]]}, {new, [[]]}, {new, [[array_options], [small]]}, {new, [[small, array_options]]}, {reset, [[Low, array]]}, {resize, [[Low, array]]}, {set, [[Low, term, array]]}, {shift, [[whole, array]]}, {slice, [[Low, Low, array]]}, {sparse_map, [[f2, array]]}];
table(calendar) ->
    [{date_to_gregorian_days, [[date]]}, {date_to_gregorian_days, [[year, small, small]]}, {datetime_to_gregorian_seconds, [[datetime]]}, {day_of_the_week, [[date]]}, {day_of_the_week, [[year, small, small]]}, {gregorian_days_to_date, [[{one_of, [0, 1, 365, 366, 719528, 738000, 3652424]}]]}, {gregorian_seconds_to_datetime, [[{one_of, [0, 59, 62167219200, 63900000000]}]]},
     {is_leap_year, [[year]]}, {iso_week_number, [[good_date]]}, {last_day_of_the_month, [[year, small]]}, {now_to_datetime, [[{tuple, [{one_of, [0, 1500, 1735]}, {one_of, [0, 689600]}, small]}]]}, {now_to_universal_time, [[{tuple, [{one_of, [0, 1500, 1735]}, {one_of, [0, 689600]}, small]}]]}, {rfc3339_to_system_time, [[rfc3339]]}, {rfc3339_to_system_time, [[rfc3339, rfc3339_options]]},
     {seconds_to_daystime, [[{one_of, [0, 86399, 86400, -1, 1000000]}]]}, {seconds_to_time, [[{one_of, [0, 3661, 86399, 86400]}]]}, {system_time_to_rfc3339, [[moment, {made, fun(O) -> [{offset, "Z"} | O] end, rfc3339_options}]]}, {system_time_to_universal_time, [[moment, unit]]}, {time_difference, [[datetime, datetime]]}, {time_to_seconds, [[time]]},
     {universal_time_to_system_time, [[datetime]]}, {universal_time_to_system_time, [[datetime, rfc3339_options]]}, {valid_date, [[date]]}, {valid_date, [[year, small, small]]}];
table(unicode) ->
    [{F, [[text]]} || F <- [bin_is_7bit, characters_to_binary, characters_to_list, characters_to_nfc_binary, characters_to_nfc_list, characters_to_nfd_binary, characters_to_nfd_list, characters_to_nfkc_binary, characters_to_nfkc_list, characters_to_nfkd_binary, characters_to_nfkd_list]] ++
        [{F, [[text, encoding], [encoded, encoding]]} || F <- [characters_to_binary, characters_to_binary_int, characters_to_list, characters_to_list_int]] ++
        [{characters_to_binary, [[text, encoding, encoding], [encoded, encoding, encoding]]}, {bom_to_encoding, [[encoded], [{one_of, [<<239, 187, 191, 1>>, <<254, 255>>, <<255, 254>>, <<255, 254, 0, 0>>, <<0, 0, 254, 255>>]}]]}, {encoding_to_bom, [[encoding]]}] ++ [{F, [[code_point]]} || F <- [category, is_id_continue, is_id_start, is_whitespace]];
table(json) ->
    [{decode, [[json_text], [json_cut]]}, {decode, [[json_text, term, decoders]]}, {decode_start, [[json_cut, term, decoders]]}, {decode_continue, [[json_cut, {made, fun(T) -> try json:decode_start(T, x, #{}) of {continue, C} -> C; Done -> Done catch _:_ -> none end end, json_cut}]]}, {encode, [[json]]}, {encode, [[json, encoder]]}, {encode_atom, [[{one_of, [a, true, null]}, encoder]]},
     {encode_binary, [[utf8]]}, {encode_binary_escape_all, [[utf8]]}, {encode_float, [[{one_of, [1.5, 0.0, 1.0e22]}]]}, {encode_integer, [[large_number]]}, {encode_key_value_list, [[{list, {tuple, [json_key, json]}}, encoder]]}, {encode_key_value_list_checked, [[{list, {tuple, [json_key, json]}}, encoder]]}, {encode_list, [[{list, json}, encoder]]},
     {encode_map, [[{made, fun maps:from_list/1, {longer, 3, {tuple, [json_key, json]}}}, encoder]]}, {encode_map_checked, [[{made, fun maps:from_list/1, {longer, 3, {tuple, [json_key, json]}}}, encoder]]}, {encode_value, [[json, encoder]]}, {format, [[json]]}, {format, [[json, {one_of, [#{}, #{indent => 1}, #{max => 20}]}]]}, {format, [[json, formatter, {one_of, [#{}, #{indent => 3}]}]]},
     {format_key_value_list, [[{list, {tuple, [json_key, json]}}, formatter, format_state]]}, {format_key_value_list_checked, [[{list, {tuple, [json_key, json]}}, formatter, format_state]]}, {format_value, [[json, formatter, format_state]]}];
table(uri_string) ->
    [{allowed_characters, [[]]}, {compose_query, [[query_list]]}, {compose_query, [[query_list, {one_of, [[], [{encoding, utf8}], [{encoding, latin1}], [{encoding, x}]]}]]}, {dissect_query, [[query]]}, {is_host, [[{one_of, ["example.com", "a b", <<"::1">>, "1.2.3.4", ""]}]]}, {is_path, [[{one_of, ["/a/b", "a b", <<"x%20">>, ""]}]]}, {normalize, [[uri], [uri_map]]},
     {normalize, [[uri, {one_of, [[], [return_map]]}], [uri_map, {one_of, [[], [return_map]]}]]}, {parse, [[uri]]}, {percent_decode, [[{one_of, ["a%20b", <<"%C3%A9">>, "%zz", "%"]}], [uri_map]]}, {quote, [[text]]}, {quote, [[plain_text, {one_of, ["", " ", "a."]}]]}, {recompose, [[uri_map], [{made, fun uri_string:parse/1, uri}]]}, {resolve, [[uri, uri]]},
     {resolve, [[uri, uri, {one_of, [[], [return_map]]}]]}, {transcode, [[uri, transcoding]]}, {unquote, [[{one_of, ["a%20b", <<"%C3%A9">>, "%zz", "%"]}]]}].

dictionary(D, L, N) ->
    [{append, [[small, term, L]]}, {append_list, [[small, list, L]]}, {erase, [[small, D]]}, {fetch, [[small, D]]}, {fetch_keys, [[D]]}, {filter, [[{one_of, [fun(K, V) -> erlang:phash2({K, V}) rem 2 =:= 0 end, fun(_, _) -> true end]}, D]]}, {find, [[small, D]]}, {fold, [[f3, {value, []}, D]]}, {from_list, [[pairs], [{longer, 90, pair}]]}, {is_empty, [[D]]}, {is_key, [[small, D]]},
     {map, [[f2, D]]}, {merge, [[f3, D, D]]}, {new, [[]]}, {size, [[D]]}, {store, [[small, term, D]]}, {take, [[small, D]]}, {to_list, [[D]]}, {update, [[small, f1, D]]}, {update, [[small, f1, term, D]]}, {update_counter, [[small, number, N]]}].
sets(Set) ->
    [{F, [[term, Set]]} || F <- [add_element, del_element, is_element]] ++ [{F, [[Set, Set]]} || F <- [intersection, is_disjoint, is_equal, is_subset, subtract, union]] ++ [{F, [[Set]]} || F <- [is_empty, is_set, size, to_list]] ++ [{F, [[{list, Set}]]} || F <- [intersection, union]] ++
        [{filter, [[test, Set]]}, {filtermap, [[chooser, Set]]}, {map, [[f1, Set]]}, {fold, [[f2_adding, {value, []}, Set]]}, {from_list, [[list], [long_list]]}, {new, [[]]}].

%% Their answer is not a function of their arguments, or of the time zone, or it shows how something is made that nobody should look into.
left_out(binary) -> [{compile_pattern, 1}, {referenced_byte_size, 1}];
left_out(rand) -> [{seed, 1}, {seed_s, 1}, {mwc59_seed, 0}, {format_jumpconst58, 1}];
left_out(calendar) ->
    [{iso_week_number, 0}, {local_time, 0}, {local_time_to_system_time, 1}, {local_time_to_system_time, 2}, {local_time_to_universal_time, 1}, {local_time_to_universal_time, 2}, {local_time_to_universal_time_dst, 1}, {now_to_local_time, 1}, {system_time_to_local_time, 2}, {system_time_to_rfc3339, 1}, {universal_time, 0},
     {universal_time_to_local_time, 1}];
left_out(_) -> [].
