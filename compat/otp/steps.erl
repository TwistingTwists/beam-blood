%% What tables.erl, streams.erl, disk.erl and others share: rounds of random steps, each printed as a function, a number
%% and a hash of what it answered. A module has `one_round(Number)`, which gives a list of `{Function, Number, Said}`.
-module(steps).
-export([print/2, again/1, number/2, attempt/1, in_another/1, plain/1, random/2, pick/2, many/3]).

print(Module, Rounds) ->
    Some = Rounds div list_to_integer(os:getenv("FEWER", "1")),
    [erlang:display_string(stdout, lists:flatten([[F, $\s, integer_to_list(N), $\s, integer_to_list(erlang:phash2(Said, 1 bsl 32)), $\n] || {F, N, Said} <- Module:one_round(S)]))
        || S <- lists:seq(1, Some)],
    ok.

%% The steps in the environment variable AGAIN: the hash, and what it is of. The whole round is done for each.
again(Module) ->
    %% compare.py sets BUMP to ask once more with another number of reductions left.
    Bump = list_to_integer(os:getenv("BUMP", "0")),
    [begin
        [_, Number] = string:lexemes(Step, " "),
        N = list_to_integer(Number),
        Bump > 0 andalso erlang:bump_reductions(Bump),
        erlang:display(hd([{erlang:phash2(Said, 1 bsl 32), F, Said} || {F, M, Said} <- Module:one_round(N div 100), M =:= N]))
    end || Step <- string:lexemes(os:getenv("AGAIN"), ",")],
    ok.

%% The number of a step. A round has less than 100.
number(Round, I) -> Round * 100 + I.

%% What a function answers or how it fails, with those calls of the trace that are not of the modules here.
attempt(Do) ->
    try Do()
    catch C:R:Trace -> {C, plain(R), [plain(E) || E <- lists:takewhile(fun(E) -> not lists:member(element(1, E), [steps, tables, streams, disk, cells, packets, expressions, ram, traces, native, drivers, programs, mistakes, secrets, encodings]) end, Trace)]}
    end.
in_another(Do) ->
    {_, M} = spawn_monitor(fun() -> exit({said, attempt(Do)}) end),
    receive {'DOWN', M, _, _, {said, X}} -> {elsewhere, X}; {'DOWN', M, _, _, X} -> {ended, X} after 30000 -> late end.

%% A term without what differs from run to run.
plain([H | T]) -> [plain(H) | plain(T)];
plain(T) when is_tuple(T) -> list_to_tuple([plain(E) || E <- tuple_to_list(T)]);
plain(M) when is_map(M) -> maps:from_list([{plain(K), plain(V)} || K := V <- M]);
plain(X) when is_pid(X); is_reference(X); is_port(X); is_function(X) -> opaque;
plain(X) -> X.

random(N, S) -> Next = (S * 1103515245 + 12345) band 16#7fffffff, {(Next bsr 8) rem N, Next}.
pick(List, S) -> {I, S1} = random(length(List), S), {lists:nth(I + 1, List), S1}.
many(Most, F, S) -> {N, S1} = random(Most + 1, S), lists:mapfoldl(fun(_, SI) -> F(SI) end, S1, lists:seq(1, N)).
