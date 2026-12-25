#!/usr/bin/env escript
%% Runs OTP's own restart rule over every nondecreasing sequence of five times from 0 to 7, for every
%% limit from 0 to 3 and period from 1 to 4. The rule is cut out of the installed supervisor.erl, so
%% nothing is copied by hand. `intensity_tests.blood` expects the three numbers this prints.
main(_) ->
    {ok, Bin} = file:read_file(filename:join([code:lib_dir(stdlib), "src", "supervisor.erl"])),
    {match, [Rule]} = re:run(Bin, "\nadd_restart\\((?:State=)?#state\\{intensity ?= ?0\\}.*?(?=\n%%% -----)", [dotall, {capture, first, binary}]),
    {match, [Limit]} = re:run(Bin, "\n-define\\(DIRTY_RESTART_LIMIT, *([0-9]+)\\)", [{capture, all_but_first, binary}]),
    Clocked = binary:replace(Rule, <<"erlang:monotonic_time(second)">>, <<"get(now)">>, [global]),
    nomatch = binary:match(Clocked, <<"monotonic_time">>),
    Text = binary:replace(Clocked, <<"?DIRTY_RESTART_LIMIT">>, Limit, [global]),
    Head = "-module(rule).\n-export([new/2, add_restart/1]).\n-record(state, {intensity, period, restarts = [], nrestarts = 0}).\n"
           "new(I, P) -> #state{intensity = I, period = P}.\n",
    {ok, rule, Beam} = compile:forms(forms(Head ++ binary_to_list(Text)), [binary]),
    {module, rule} = code:load_binary(rule, "rule", Beam),
    Outcomes = [outcome(rule:new(I, P), [A, B, C, D, E], 1) || I <- lists:seq(0, 3), P <- lists:seq(1, 4),
        A <- lists:seq(0, 7), B <- lists:seq(A, 7), C <- lists:seq(B, 7), D <- lists:seq(C, 7), E <- lists:seq(D, 7)],
    Digest = lists:foldl(fun(O, Acc) -> (Acc * 31 + O) rem 1000000007 end, 0, Outcomes),
    io:format("OTP ~s: ~b sequences, gave up in ~b, digest ~b~n",
        [erlang:system_info(otp_release), length(Outcomes), length([O || O <- Outcomes, O > 0]), Digest]).

%% The place of the first failure the rule does not allow, or 0.
outcome(_, [], _) -> 0;
outcome(S, [T | Ts], N) ->
    put(now, T),
    case rule:add_restart(S) of
        {ok, S1} -> outcome(S1, Ts, N + 1);
        {terminate, _} -> N
    end.

forms(Text) ->
    {ok, Tokens, _} = erl_scan:string(Text),
    split(Tokens, [], []).

split([], [], Acc) -> lists:reverse(Acc);
split([{dot, _} = Dot | Rest], Form, Acc) ->
    {ok, Parsed} = erl_parse:parse_form(lists:reverse([Dot | Form])),
    split(Rest, [], [Parsed | Acc]);
split([T | Rest], Form, Acc) -> split(Rest, [T | Form], Acc).
