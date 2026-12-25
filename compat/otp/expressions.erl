%% Everything of `re` but the matching itself, which regex.py compares: how options, patterns and subjects are given, what is captured
%% and in which form, `global`, `replace` and `split`, exported patterns, and how calls fail. compare.py runs this on OTP and on the VM.
%% steps.erl says how.
-module(expressions).
-export([again/0, one_round/1, expressions/0]).
-import(steps, [attempt/1, many/3, pick/2, random/2]).

expressions() -> steps:print(?MODULE, 1000).
again() -> steps:again(?MODULE).

one_round(S) ->
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {What, S1} = pick([compile, run, run, run, run_text, run_text, run_two, replace, split, inspect, export, import, internal, urun], SI),
        {Call, S2} = call(What, S1),
        {{["re:", atom_to_list(What)], steps:number(S, I), {steps:plain(Call), alike(steps:plain(attempt(fun() -> made(Call) end)))}}, S2}
    end, S * 7919 + 1, lists:seq(1, 60)),
    Lines.

%% How an exported pattern looks inside is up to each engine.
alike({re_exported_pattern, _, P, O, _}) -> {re_exported_pattern, P, O};
alike([H | T]) -> [alike(H) | alike(T)];
alike(T) when is_tuple(T) -> list_to_tuple([alike(E) || E <- tuple_to_list(T)]);
alike(X) -> X.

made({compile, P, O}) ->
    case re:compile(P, O) of
        {ok, MP} -> {MP, re:inspect(MP, namelist)};
        Else -> Else
    end;
made({inspect, P, O, What}) -> {ok, MP} = re:compile(P, O), re:inspect(MP, What);
made({run, S, P, O, R}) -> {ok, MP} = re:compile(P, O), re:run(S, MP, R);
made({run_text, S, P, R}) -> re:run(S, P, R);
made({run_two, S, P}) -> re:run(S, P);
made({internal, S, P, O, R, First}) -> {ok, MP} = re:compile(P, O), re:internal_run(S, MP, R, First);
made({urun, S, P, O, R}) -> {ok, MP} = re:compile(P, O), re:urun(S, MP, R);
made({replace, S, P, With, R}) -> re:replace(S, P, With, R);
made({split, S, P, R}) -> re:split(S, P, R);
made({export, P, O, S}) ->
    {ok, {re_exported_pattern, <<"re-PCRE2", _:32, _, U, _/binary>>, Source, Options, Encoded} = E} = re:compile(P, O),
    {U, Source, Options, is_binary(Encoded), begin MP = re:import(E), {MP, re:run(S, MP, [{capture, all, binary}])} end};
made({import, E}) -> re:import(E);
made(Other) -> Other.

call(compile, S) -> {P, S1} = pattern(S), {O, S2} = options(S1), {{compile, P, O}, S2};
call(inspect, S) ->
    {P, S1} = pattern(S), {O, S2} = options(S1), {What, S3} = pick([namelist, namelist, namelist, names, []], S2),
    {{inspect, P, O, What}, S3};
call(run, S) -> {P, S1} = pattern(S), {O, S2} = options(S1), {X, S3} = subject(S2), {R, S4} = ways(S3), {{run, X, P, O, R}, S4};
call(run_text, S) ->
    {P, S1} = pattern(S), {O, S2} = options(S1), {X, S3} = subject(S2), {R, S4} = ways(S3), {{run_text, X, P, mixed(O, R)}, S4};
call(run_two, S) -> {P, S1} = pattern(S), {X, S2} = subject(S1), {{run_two, X, P}, S2};
call(internal, S) ->
    {P, S1} = pattern(S), {O, S2} = options(S1), {X, S3} = subject(S2), {R, S4} = ways(S3), {First, S5} = pick([true, true, true, maybe_so], S4),
    {{internal, X, P, O, R, First}, S5};
call(urun, S) -> {P, S1} = pattern(S), {X, S2} = subject(S1), {R, S3} = ways(S2), {{urun, X, P, [unicode], R}, S3};
call(replace, S) ->
    {P, S1} = pattern(S), {X, S2} = subject(S1), {With, S3} = pick(["-", <<"[&]">>, "\\1\\2", ["<", <<"\\g{1}">>, ">"], "\\\\&\\&", "\x{e9}", [16#20ac], "", <<"é"/utf8>>, x, fun(_, G) -> [$(, G, $)] end], S2),
    {O, S4} = options(S3), {R, S5} = returns(S4), {{replace, X, P, With, mixed(O, R)}, S5};
call(split, S) ->
    {P, S1} = pattern(S), {X, S2} = subject(S1), {O, S3} = options(S2), {R, S4} = returns(S3),
    {M, S5} = pick([[], [], [trim], [group], [group, trim], [{parts, 2}], [{parts, 1}, group], [{parts, infinity}], [{parts, 0}], [{parts, a}]], S4),
    {{split, X, P, mixed(O, mixed(R, M))}, S5};
call(export, S) -> {P, S1} = pattern(S), {O, S2} = options(S1), {X, S3} = subject(S2), {{export, P, mixed([export], O), X}, S3};
call(import, S) ->
    {P, S1} = pattern(S), {O, S2} = options(S1),
    {Head, S3} = pick([<<"re-PCRE2", 0:32, 0, 0>>, <<"re-PCRE2", 0:32, 0, 1>>, <<"re-PCRE2", 0:32, 7, 0, "more">>, <<"re-PCRE2", 0:32, 1, 0>>, <<"re-PCRE2", 0:32, 0>>, <<"re-PCRE1", 0:32, 0, 0>>, <<>>, a], S2),
    {Tail, S4} = pick([<<>>, <<1>>, a], S3),
    {Tag, S5} = pick([re_exported_pattern, re_exported_pattern, re_exported_pattern, re_exported_pattern, re_pattern], S4),
    %% With form 1 and an empty rest the sum would be right, and PCRE2 would read what is not there.
    {{import, {Tag, Head, P, O, if Tail =:= <<>>, Head =:= <<"re-PCRE2", 0:32, 1, 0>> -> <<1>>; true -> Tail end}}, S5}.

%% Both lists in one, also behind an end that is none.
mixed(A, B) when is_list(A), is_list(B) -> try A ++ B catch error:_ -> A end;
mixed(A, _) -> A.

pattern(S) ->
    {P, S1} = pick(["b", "(b)(c)?", "(?<one>a)|(?<two>b)", "(?<n>a)?(b)(?<m>c)?", "", "x*", "\\b", "(", "[a-", "a{2,1}", "(?J)(?<n>a)|(?<n>b)", "(?<n>a)|(?<n>b)", "\\R", "$", "^", "(?<z>.)(?<a>.)", ",\\s*", "(a)|(b)|(c)|(d)",
        "\x{e9}", "\\x{e9}", "[\xe9-\xff]+", "\\X", ".", "(.)(.)", "(?<=a)b", "a+", "(*CRLF).$", "(*UTF)\\x{20ac}", "\\C", "(*BSR_ANYCRLF)\\R", "(?=b)", "b\\K"], S),
    {Wide, S2} = pick(lists:duplicate(30, P) ++ [[16#20ac], [$(, 16#20ac, $)], [16#d800], [-1]], S1),
    form(Wide, S2).
subject(S) ->
    {Some, S1} = many(12, fun(X) -> pick(["a", "b", "c", "d", ",", " ", "\n", "\r\n", "\r", "\x{e9}", "ab", "abc", "bb"], X) end, S),
    {Kind, S2} = random(20, S1),
    Text = lists:append(Some),
    case Kind of
        0 -> form(Text ++ [16#20ac, $b], S2);
        1 -> form(lists:append(lists:duplicate(12, Text ++ "abc")), S2);
        _ -> form(Text, S2)
    end.

%% The same text as different terms.
form(Text, S) ->
    {Kind, S1} = random(60, S), {At, S2} = random(length(Text) + 1, S1),
    {A, B} = lists:split(At, Text),
    {try case Kind of
        0 -> <<>>;
        1 -> list_to_binary([]);
        2 -> [A, list_to_binary(B)];
        3 -> [A | list_to_binary(B)];
        4 -> <<_:3, Odd/bits>> = <<0:3, (list_to_binary(Text))/binary>>, Odd;
        5 -> <<(list_to_binary(Text))/binary, 1:3>>;
        6 -> [[A], [[B]]];
        7 -> unicode:characters_to_binary(Text);
        8 -> [A, unicode:characters_to_binary(B)];
        9 -> <<_, Part/binary>> = <<$x, (unicode:characters_to_binary(Text))/binary>>, Part;
        10 -> unicode:characters_to_binary(Text);
        11 -> a;
        _ when Kind < 20 -> [A, list_to_binary(B)];
        _ when Kind < 40 -> list_to_binary(Text);
        _ -> Text
    end catch error:_ -> Text end, S2}.

options(S) ->
    {Some, S1} = many(2, fun(X) -> pick([caseless, dollar_endonly, dotall, extended, firstline, multiline, no_auto_capture, dupnames, dupnames, ungreedy, unicode, unicode, unicode, unicode, ucp, never_utf,
        no_start_optimize, anchored, bsr_anycrlf, bsr_unicode, {newline, any}, {newline, crlf}, {newline, lf}, {newline, nul}, {newline, anycrlf}, {newline, cr}], X) end, S),
    wrong(Some, [notbol, foo, {newline, foo}, global, {capture, all}, 1, "a", {unicode, true}, export], S1).
%% What `run` wants to know.
ways(S) ->
    {Some, S1} = many(3, fun(X) ->
        {Kind, X1} = random(10, X),
        if
            Kind < 5 -> {Values, X2} = values(X1), {Type, X3} = pick([index, index, index, list, list, list, list, binary, binary, binary, binary, foo], X2), {{capture, Values, Type}, X3};
            Kind =:= 5 -> {Values, X2} = values(X1), {{capture, Values}, X2};
            Kind =:= 6 -> pick([{offset, 0}, {offset, 1}, {offset, 2}, {offset, 5}, {offset, 40}], X1);
            true -> pick([global, global, notbol, noteol, notempty, notempty_atstart, report_errors, anchored, {newline, any}, {newline, lf}, bsr_unicode, bsr_anycrlf, {match_limit, 2}, {match_limit_recursion, 1}], X1)
        end
    end, S),
    wrong(Some, [caseless, unicode, foo, {offset, -1}, {offset, 1 bsl 31}, {offset, a}, {match_limit, -1}, {match_limit_recursion, x}, {capture, all, index, 1}, {capture}, {}, [], <<>>, export, {newline, x}], S1).
returns(S) ->
    {Some, S1} = many(2, fun(X) -> pick([global, global, {return, list}, {return, binary}, {return, iodata}, {return, x}, {offset, 1}, notempty, {newline, any}], X) end, S),
    wrong(Some, [foo, {capture, all}, {offset, -1}], S1).
values(S) ->
    {Kind, S1} = random(9, S),
    case Kind of
        0 -> pick([all, all, all_but_first, first, none, []], S1);
        1 -> pick([all_names, all_names, all_names, all_names, all_names, all_names, foo, 1, {a}, [a | b]], S1);
        2 -> pick([all, all_but_first, first, none], S1);
        _ -> many(4, fun(X) -> pick([0, 1, 2, 3, 7, n, m, one, "two", <<"z">>, a, "n", <<"m", 0, "x">>, ["o" | <<"ne">>], none, all], X) end, S1)
    end.
wrong(L, Bad, S) ->
    {Kind, S1} = random(50, S),
    case Kind of
        0 -> {X, S2} = pick(Bad, S1), {L ++ [X], S2};
        1 -> {X, S2} = pick(Bad, S1), {[X | L], S2};
        2 -> pick([L ++ [[]], [L | x], x, <<>>, L, L], S1);
        _ -> {L, S1}
    end.
