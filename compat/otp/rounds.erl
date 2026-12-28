%% Rounds for sockets.erl and bare_sockets.erl, whose cases wait here and there, so that many of them run at once. A module has `cases()`,
%% lists of `{Name, Function}` that are not random and of which the first rounds consist, `steps_of(Round)` for the rounds from 101 on,
%% and `attempt(Function)`, which says what that answers without what is different every time.
-module(rounds).
-export([again/1, one/2, run/2]).

run(Module, Random) ->
    Fixed = length(rounds(Module)),
    %% What is not random waits some milliseconds here and there, which are too few if the VM collects at every chance or takes the shortest turns.
    Slow = os:getenv("HEAP") =/= false orelse os:getenv("BUDGET") =/= false,
    Rounds = [R || R <- lists:seq(1, Fixed), not Slow] ++ lists:seq(101, 100 + Random div list_to_integer(os:getenv("FEWER", "1"))),
    [io:put_chars([[F, $\s, integer_to_list(N), $\s, said(Said), $\n] || {F, N, Said} <- Lines]) || Lines <- at_once(8, [fun() -> one(Module, R) end || R <- Rounds])],
    ok.
%% The hash, or all of it if there is a variable SAID.
said(X) -> case os:getenv("SAID") of false -> integer_to_list(erlang:phash2(X, 1 bsl 32)); _ -> io_lib:format("~0p", [X]) end.
again(Module) ->
    [begin
        [_, Number] = string:lexemes(Step, " "),
        N = list_to_integer(Number),
        Said = if N < 100 -> {_, Do} = lists:nth(N, Module:alone()), one_case(Module, Do); N < 10000 -> {_, Do} = lists:nth(N rem 100, lists:nth(N div 100, rounds(Module))), one_case(Module, Do); true -> hd([X || {_, M, X} <- one(Module, N div 100), M =:= N]) end,
        io:format("~0p~n", [{erlang:phash2(Said, 1 bsl 32), Step, Said}])
    end || Step <- string:lexemes(os:getenv("AGAIN"), ",")],
    ok.

%% What these functions say, in their order, with no more than so many processes at a time.
at_once(Most, All) -> at_once(Most, lists:enumerate(All), [], []).
at_once(_, [], [], Done) -> [X || {_, X} <- lists:sort(Done)];
at_once(Most, [{I, F} | More], Busy, Done) when length(Busy) < Most ->
    {_, M} = spawn_monitor(fun() -> P = self(), spawn(fun() -> kill_later(P) end), exit({said, F()}) end),
    at_once(Most, More, [{M, I} | Busy], Done);
at_once(Most, More, Busy, Done) ->
    Known = maps:from_list(Busy),
    receive {'DOWN', M, _, _, Why} when is_map_key(M, Known) ->
        #{M := I} = Known,
        at_once(Most, More, lists:keydelete(M, 1, Busy), [{I, case Why of {said, X} -> X; _ -> {ended, Why} end} | Done])
    end.

kill_later(P) -> M = monitor(process, P), receive {'DOWN', M, _, _, _} -> ok after 40000 -> exit(P, kill) end.

%% A round has up to 99 cases.
rounds(Module) -> lists:append([portions(L) || L <- Module:cases()]).
portions(L) when length(L) > 99 -> {A, B} = lists:split(99, L), [A | portions(B)];
portions(L) -> [L].
one(Module, R) when R > 100 -> Module:steps_of(R);
one(Module, R) ->
    Cases = lists:nth(R, rounds(Module)),
    Said = at_once(25, [fun() -> process_flag(trap_exit, true), one_case(Module, Do) end || {_, Do} <- Cases]),
    [{lists:concat([Module, ":", Name]), steps:number(R, I), X} || {{Name, _}, I, X} <- lists:zip3(Cases, lists:seq(1, length(Cases)), Said)].

%% What takes too long is part of the answer.
%% In a series, give each completed step a fresh timeout for the next one.
one_case(Module, Do) when is_function(Do, 1) ->
    Me = self(),
    one_case(Module, fun() -> Do(fun() -> Me ! {progress, self()} end) end);
one_case(Module, Do) ->
    Me = self(),
    P = spawn_link(fun() -> process_flag(trap_exit, true), Me ! {said, Module:attempt(Do)} end),
    answer(P).
answer(P) ->
    receive
        {progress, P} -> answer(P);
        {said, X} -> X;
        {'EXIT', P, Why} -> {ended, Why}
    after 10000 -> exit(P, kill), hangs
    end.
