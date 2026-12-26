%% For suites.py: runs a suite of OTP with `common_test`, whose hook this is too, and writes one line for each test that has ended.
-module(hear).
-export([go/1, id/1, init/2, on_tc_fail/4, on_tc_skip/4, post_end_per_testcase/5, terminate/1]).

%% go([DirectoryOfSuites, DirectoryForLogs, Suite, Test...])
go([Suites, Logs, Suite | Tests]) ->
    ok = filelib:ensure_path(Logs),
    X = ct:run_test([{dir, Suites}, {suite, list_to_atom(Suite)}, {logdir, Logs}, {auto_compile, false}, {ct_hooks, [hear]}, {config, filename:join(Suites, "local.config")}, {abort_if_missing_suites, true}
        | [{testcase, [list_to_atom(T) || T <- Tests]} || Tests =/= []]]),
    io:format("~p~n", [X]), halt().

id(_) -> ?MODULE.
init(_, _) -> {ok, none}.
terminate(_) -> ok.
post_end_per_testcase(Suite, Test, _, Result, S) ->
    case Result of {'EXIT', _} -> ok; {T, _} when T =:= failed; T =:= timetrap_timeout; T =:= skip; T =:= skipped -> ok; _ -> say("~0p:~0p ok~n", [Suite, Test]) end,
    {Result, S}.
on_tc_fail(Suite, Test, Why, S) -> say("~0p:~0p failed ~0P~n", [Suite, Test, Why, 40]), S.
on_tc_skip(Suite, Test, Why, S) -> say("~0p:~0p skipped ~0P~n", [Suite, Test, Why, 20]), S.
say(Format, Arguments) -> {ok, D} = file:open(os:getenv("RESULTS"), [append]), io:format(D, Format, Arguments), file:close(D).
