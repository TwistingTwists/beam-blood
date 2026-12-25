%% Built-in functions that do much at once: tables, regular expressions, compression, and functions of native libraries. Timed as in sequential.erl. The part of
%% a name before the first `_` is its group. run.py gives each group a mean of its own, because each has its own limit. With
%% GROUP=ets only that one runs.
-module(libraries).
-export([start/0]).

-define(ROWS, 20000).

start() ->
    Only = os:getenv("GROUP", ""),
    [group(Group) || Group <- [ets, re, zlib, nif, crypto], Only =:= "" orelse Only =:= atom_to_list(Group)],
    0.

group(ets) ->
    [tables(Kind, Short) || {Kind, Short} <- [{set, set}, {ordered_set, ordered}, {bag, bag}, {duplicate_bag, duplicate}]],
    run(ets_counter, 2, fun() -> T = ets:new(t, [public]), ets:insert(T, {n, 0}), counts(100000, T) end),
    run(ets_named, 2, fun() -> ets:new(names, [named_table]), ets:insert(names, {k, 7}), S = named(100000, 0), ets:delete(names), S end),
    run(ets_match, 2, fun() -> T = filled(set), S = matches(200, T, 0), ets:delete(T), S end),
    run(ets_foldl, 5, fun() -> T = filled(ordered_set), S = ets:foldl(fun({_, V, _}, A) -> A + V end, 0, T), ets:delete(T), S end);
group(re) -> expressions();
group(zlib) ->
    Data = data(1048576),
    run(zlib_compress, 1, fun() -> erlang:crc32(zlib:compress(Data)) end),
    Packed = zlib:compress(Data),
    run(zlib_uncompress, 4, fun() -> byte_size(zlib:uncompress(Packed)) end);
group(nif) ->
    %% The library of compat/otp/native.c. What is compared is the way there and back, so it does next to nothing.
    native:loaded(),
    run(nif_integer, 1, fun() -> calls(300000, 0) end),
    run(nif_error, 1, fun() -> errors(30000, 0) end);
group(crypto) ->
    {ok, _} = application:ensure_all_started(crypto),
    Data = data(1048576),
    run(crypto_hash, 20, fun() -> erlang:crc32(crypto:hash(sha256, Data)) end),
    run(crypto_hash_short, 1, fun() -> erlang:crc32(lists:foldl(fun(_, H) -> crypto:hash(sha256, H) end, <<>>, lists:seq(1, 20000))) end),
    run(crypto_cipher, 10, fun() -> erlang:crc32(crypto:crypto_one_time(aes_256_ctr, <<1:256>>, <<2:128>>, Data, true)) end).

calls(0, S) -> S;
calls(N, S) -> calls(N - 1, native:add(S, N rem 7)).
errors(0, S) -> S;
errors(N, S) -> errors(N - 1, try native:add(a, 1) catch error:badarg -> S + 1 end).

run(Name, Times, F) ->
    F(),
    T0 = erlang:monotonic_time(nanosecond),
    Answer = again(Times, F),
    T1 = erlang:monotonic_time(nanosecond),
    erlang:display({Name, (T1 - T0) div 1000, Answer}).
again(1, F) -> F();
again(N, F) -> F(), again(N - 1, F).

%% ---- tables: a number as the key, and rows of three elements

tables(Kind, Short) ->
    Name = fun(What) -> list_to_atom("ets_" ++ What ++ "_" ++ atom_to_list(Short)) end,
    run(Name("insert"), 2, fun() -> T = filled(Kind), N = ets:info(T, size), ets:delete(T), N end),
    T = filled(Kind),
    run(Name("lookup"), 1, fun() -> lookups(100000, T, 0) end),
    run(Name("select"), 5, fun() -> length(ets:select(T, [{{'$1', '$2', '_'}, [{'>', '$2', 500}, {'<', '$1', 15000}], [{{'$2', '$1'}}]}])) end),
    run(Name("walk"), 6, fun() -> walk(T, ets:first(T), 0) end),
    ets:delete(T).
filled(Kind) -> T = ets:new(t, [Kind, public]), fill(?ROWS, T), T.
fill(0, _) -> ok;
fill(N, T) -> ets:insert(T, {N * 7919 rem 20011, N rem 1000, <<"value">>}), fill(N - 1, T).
lookups(0, _, S) -> S;
lookups(N, T, S) -> case ets:lookup(T, N * 31 rem 20011) of [{_, V, _}] -> lookups(N - 1, T, S + V); [] -> lookups(N - 1, T, S) end.
walk(_, '$end_of_table', S) -> S;
walk(T, K, S) -> walk(T, ets:next(T, K), S + K).
counts(0, T) -> [{n, N}] = ets:lookup(T, n), ets:delete(T), N;
counts(N, T) -> ets:update_counter(T, n, 1), counts(N - 1, T).
named(0, S) -> S;
named(N, S) -> named(N - 1, S + ets:lookup_element(names, k, 2)).
matches(0, _, S) -> S;
matches(N, T, S) -> [[V]] = ets:match(T, {N, '$1', '_'}), matches(N - 1, T, S + V).

%% ---- regular expressions, as programs have them

expressions() ->
    Line = <<"192.168.0.17 - frank [10/Oct/2000:13:55:36 -0700] \"GET /static/images/logo.gif HTTP/1.0\" 200 2326 \"http://www.example.org/start.html\" \"Mozilla/4.08 [en] (Win98; I ;Nav)\"">>,
    Text = binary:copy(<<"The quick brown fox, aged 7, jumps over 13 lazy dogs; mail fox@example.org or call 555-0199. ">>, 40),
    one(re_number, <<"^[+-]?\\d+(\\.\\d+)?$">>, [], <<"-12345.6789">>, 30000),
    one(re_date, <<"(\\d{4})-(\\d\\d)-(\\d\\d)T(\\d\\d):(\\d\\d):(\\d\\d)">>, [], <<"2026-12-24T13:32:07Z">>, 30000),
    one(re_mail, <<"[a-z0-9._%+-]+@[a-z0-9.-]+\\.[a-z]{2,}">>, [caseless], Text, 6000),
    one(re_log, <<"^(\\S+) (\\S+) (\\S+) \\[([^\\]]+)\\] \"(\\w+) (\\S+) ([^\"]*)\" (\\d{3}) (\\d+)">>, [], Line, 10000),
    one(re_words, <<"cat|dog|bird|horse|fish">>, [], Text, 12000),
    one(re_absent, <<"zebra\\d+">>, [], Text, 4000),
    one(re_lazy, <<"<(\\w+)>(.*?)</\\1>">>, [dotall], <<"some <b>bold</b> and <i>slanted</i> text">>, 10000),
    one(re_unicode, <<"\\p{Lu}\\p{Ll}+"/utf8>>, [unicode, ucp], <<"während Österreich schläft"/utf8>>, 10000),
    {ok, Digits} = re:compile(<<"\\d+">>),
    run(re_global, 200, fun() -> {match, L} = re:run(Text, Digits, [global, {capture, first, binary}]), length(L) end),
    run(re_split, 100, fun() -> length(re:split(Text, <<"[,;. ]+">>)) end),
    run(re_replace, 200, fun() -> byte_size(re:replace(Text, <<"\\bfox\\b">>, <<"[&]">>, [global, {return, binary}])) end),
    run(re_compile, 3000, fun() -> {ok, _} = re:compile(<<"^(?:[a-z]+|\\d{1,3})(?=x)[^,;]*(?<name>foo|bar)$">>), 1 end).
one(Name, Pattern, Options, Subject, Times) ->
    {ok, C} = re:compile(Pattern, Options),
    run(Name, 1, fun() -> searches(Times, Subject, C, 0) end).
searches(0, _, _, S) -> S;
searches(N, Subject, C, S) -> searches(N - 1, Subject, C, S + case re:run(Subject, C) of {match, [{At, Size} | _]} -> At + Size; nomatch -> 1 end).

%% ---- data that can be packed to about a third

data(Size) -> iolist_to_binary(words(Size, 1)).
words(Left, _) when Left =< 0 -> [];
words(Left, S) -> Next = (S * 1103515245 + 12345) band 16#7fffffff, W = element((Next bsr 16) rem 8 + 1, {"alpha ", "beta ", "gamma ", "delta ", "epsilon ", "0123", "\n", "zeta-eta "}), [W, $a + (Next bsr 8) rem 26 | words(Left - length(W) - 1, Next)].
