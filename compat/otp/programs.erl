%% Random work with programs of the operating system behind ports. compare.py runs this on OTP and on the VM. steps.erl
%% says how.
-module(programs).
-export([again/0, programs/0, one_round/1]).
-import(steps, [attempt/1, many/3, number/2, pick/2, plain/1, random/2]).

programs() -> steps:print(?MODULE, 120).
again() -> steps:again(?MODULE).

%% Eight programs at a time, each with a process of its own.
one_round(Round) ->
    Asked = [spawn_monitor(fun() -> exit({said, work(Round * 8191 + I * 131)}) end) || I <- lists:seq(1, 8)],
    [receive {'DOWN', M, _, _, {said, {F, Said}}} -> {atom_to_list(F), number(Round, I), Said}; {'DOWN', M, _, _, Why} -> {"died", number(Round, I), plain(Why)} end || {I, {_, M}} <- lists:enumerate(Asked)]
        ++ [{"only_reads", number(Round, 9), plain(only_reads())} || Round =:= 1].

%% A text for a port that only reads. The program is still there when it comes.
only_reads() ->
    P = open_port({spawn, "sleep 2"}, [in, exit_status]),
    Linked = process_flag(trap_exit, true),
    Said = {port_command(P, "x"), rest(P, false), erlang:port_info(P)},
    process_flag(trap_exit, Linked), Said.

work(Seed) ->
    process_flag(trap_exit, true),
    {Kind, S1} = pick([echo, echo, echo, large, lines, packets, status, status, answers, answers, both_outputs, around, around, other_files, absent], Seed),
    {{What, Options, Texts}, S2} = made(Kind, S1),
    {More, S3} = many(2, fun(S) -> pick([binary, hide, {parallelism, true}, {busy_limits_port, {50, 100}}, {busy_limits_msgq, {200, 300}}, {busy_limits_msgq, disabled}, stream, overlapped_io], S) end, S2),
    All = Options ++ [O || O <- More, not (O =:= stream andalso lists:keymember(packet, 1, Options)), not (O =:= stream andalso lists:keymember(line, 1, Options))],
    case attempt(fun() -> open_port(What, All) end) of
        P when is_port(P) ->
            Sent = [attempt(fun() -> send(Way, P, T) end) || {Way, T} <- Texts],
            {Said, _} = seen(Kind, P, All, Texts, S3),
            Certain = case Texts =/= [] andalso lists:member(in, All) andalso not lists:member(out, All) of
                %% The first text ends a port that only reads, if the program has not ended before. What it had said by then, and whether there was
                %% a port left for the other texts, depends on who was faster.
                true -> {only_reads, case lists:last(Said) of {gone, Why} when Why =:= ebadf; Why =:= normal -> gone; Last -> Last end};
                false -> {Sent, Said}
            end,
            {Kind, {What, All, [{W, short(T)} || {W, T} <- Texts], Certain, afterwards(P)}};
        Failed -> {Kind, {What, All, Failed}}
    end.

send(command, P, T) -> port_command(P, T);
send(message, P, T) -> P ! {self(), {command, T}}, true;
send(not_waiting, P, T) -> port_command(P, T, [nosuspend]), true;
send(forced, P, T) -> port_command(P, T, [force]).

%% What the program says until it has said everything back, or until it has ended.
seen(Kind, P, Options, Texts, S) when Kind =:= echo; Kind =:= large ->
    Fits = [iolist_to_binary(T) || {W, T} <- Texts, W =/= forced, is_iodata(T), fits(iolist_size(T), Options)],
    TooLong = length([T || {W, T} <- Texts, W =/= forced, is_iodata(T)]) > length(Fits),
    Said = case [N || {packet, N} <- Options] of
        [] -> until(P, iolist_size(Fits), []);
        %% That ends the port, and what comes back of the texts before depends on who is faster.
        _ when TooLong -> too_long;
        _ -> [receive {P, {data, D}} -> short(D) after 3000 -> late end || _ <- Fits]
    end,
    Told = [{I, plain(erlang:port_info(P, I))} || I <- [name, input, output, registered_name, locking, queue_size, connected, links]],
    {Way, S1} = pick([close, close, message, leave, leave_normally, kill], S),
    Over = over(Way, P),
    if TooLong -> forget(P); true -> ok end,
    {{Said, Told, Way, Over}, S1};
seen(_, P, Options, _, S) ->
    case not lists:member(out, Options) orelse lists:member(in, Options) of
        true -> {together(ended(P)), S};
        % Not even its end is told: a port that does not read cannot see it.
        false -> {{receive {P, X} -> X after 50 -> nothing end, over(close, P)}, S}
    end.

forget(P) -> receive {P, {data, _}} -> forget(P) after 0 -> ok end.
fits(N, Options) -> case [B || {packet, B} <- Options] of [] -> true; [B] -> N < 1 bsl (8 * B) end.
is_iodata(T) -> try iolist_size(T) of _ -> true catch _:_ -> false end.

until(_, Left, All) when Left =< 0 -> {Left, short(iolist_to_binary(lists:reverse(All)))};
until(P, Left, All) -> receive {P, {data, D}} -> until(P, Left - iolist_size(D), [D | All]) after 3000 -> {late, Left} end.

over(close, P) -> {attempt(fun() -> port_close(P) end), rest(P, false)};
over(message, P) -> P ! {self(), close}, {rest(P, true), rest(P, false)};
over(leave, P) -> exit(P, {done, 1}), rest(P, false);
over(leave_normally, P) -> exit(P, normal), {rest(P, false)};
over(kill, P) -> exit(P, kill), rest(P, false).
rest(P, true) -> receive {P, closed} -> closed after 3000 -> late end;
rest(P, false) -> receive {'EXIT', P, Why} -> Why after 3000 -> late end.

%% Everything until the port has gone or has said that the program has.
ended(P) ->
    receive
        {P, {data, D}} -> [{data, D} | ended(P)];
        {P, eof} -> [eof, attempt(fun() -> port_close(P) end) | ended(P)];
        {P, Other} -> [Other | ended(P)];
        {'EXIT', P, Why} -> [{gone, Why}]
    after 3000 -> [late] end.

%% How many pieces the output of a program comes in is up to the operating system.
together([{data, A}, {data, B} | T]) when is_list(A), is_list(B) -> together([{data, A ++ B} | T]);
together([{data, A}, {data, B} | T]) when is_binary(A), is_binary(B) -> together([{data, <<A/binary, B/binary>>} | T]);
together([H | T]) -> [H | together(T)];
together([]) -> [].

short(T) -> case is_iodata(T) of true -> B = iolist_to_binary(T), case byte_size(B) of N when N > 60 -> {N, erlang:phash2(B)}; _ -> B end; false -> T end.

afterwards(P) -> [erlang:port_info(P), attempt(fun() -> port_command(P, "x") end), attempt(fun() -> port_close(P) end), attempt(fun() -> port_connect(P, self()) end), receive X -> {more, plain(X)} after 0 -> nothing end].

%% ---- programs

made(echo, S) ->
    {How, S1} = pick([[], [], [{packet, 1}], [{packet, 2}], [{packet, 4}], [use_stdio], [in, out], [exit_status], [eof, exit_status]], S),
    {Texts, S2} = many(5, fun text/1, S1),
    {What, S3} = pick([{spawn, "/bin/cat"}, {spawn, "cat"}, {spawn, <<"/bin/cat -u">>}, {spawn_executable, "/bin/cat"}, {spawn_executable, <<"/bin/cat">>}, {spawn, "cat; exit 6"}], S2),
    {{What, How, Texts}, S3};
made(large, S) ->
    {N, S1} = pick([5000, 65535, 65536, 70000, 200000, 400000], S),
    {How, S2} = pick([[], [{packet, 4}], [{packet, 2}], [binary]], S1),
    {Way, S3} = pick([command, message], S2),
    {{{spawn, "/bin/cat"}, How, [{Way, binary:copy(<<"0123456789">>, N div 10)}, {command, [lists:duplicate(N rem 1000, 0), <<"end">>]}]}, S3};
made(lines, S) ->
    {Text, S1} = pick(["ab\\ncdefgh\\nlast", "", "\\n\\n\\n", "one\\r\\ntwo\\r\\n", "abcdabcd\\nabcd\\nabcde", "abc", "a\\rb\\n", "\\303\\274\\nx"], S),
    {Most, S2} = pick([1, 2, 4, 5, 80], S1),
    {Ends, S3} = ends(S2),
    {{{spawn, "/usr/bin/printf '" ++ Text ++ "'"}, [{line, Most} | Ends], []}, S3};
% OTP reads nothing more after the length of a packet of 2 GB or more.
made(packets, S) ->
    {Text, S1} = pick(["\\003abc\\001x", "\\003ab", "\\000\\000\\000", "\\001", "\\000\\003abc\\000\\001x", "\\000\\000\\000\\002xy\\000", "", "\\177\\377\\377\\377abc"], S),
    {Size, S2} = pick([1, 2, 4], S1),
    {Ends, S3} = ends(S2),
    {{{spawn, "/usr/bin/printf '" ++ Text ++ "'"}, [{packet, Size} | Ends], []}, S3};
made(status, S) ->
    {Do, S1} = pick(["exit 0", "exit 1", "exit 255", "exit 256", "kill -9 $$", "kill -15 $$", "kill -1 $$", "kill -13 $$", "echo said; exit 3", "true", "(sleep 0.05; echo late) & exit 4", "exec >&-; sleep 0.05; exit 5"], S),
    {Ends, S2} = ends(S1),
    {{{spawn_executable, "/bin/sh"}, [{args, ["-c", Do]} | Ends], []}, S2};
made(answers, S) ->
    {Do, S1} = pick(["read x; echo \"<$x>\"; exit 7", "read x; read y; echo $y$x", "read x; exit 2", "echo $((1 + 2))", "read x || echo none"], S),
    {Ends, S2} = ends(S1),
    {Ways, S3} = pick([[], [in, out], [in], [out], [out, in]], S2),
    {Way, S4} = pick([command, message, not_waiting], S3),
    Texts = [{Way, "hello\nthere\n"} || hd(Do) =:= $r],
    % Whoever starts a program that is only written to shares its output with it.
    Where = case Ways of [out] -> "exec >/dev/null 2>&1; "; _ -> "exec 2>/dev/null; " end,
    {{{spawn, "/bin/sh -c '" ++ Where ++ Do ++ "'"}, Ways ++ Ends, Texts}, S4};
made(both_outputs, S) ->
    {Ends, S1} = ends(S),
    {{{spawn, "/bin/sh -c 'echo one; echo two >&2; echo three; exit 1'"}, [stderr_to_stdout | Ends], []}, S1};
made(around, S) ->
    Do = "pwd; echo \"$A,$B,$C\"; echo \"${HOME:-none}\"; echo \"$0\" \"$#\" \"$@\"",
    {Args, S1} = many(3, fun(SI) -> pick(["a", an_atom, <<"b c">>, "", "$A", "ü", <<"ü">>, [252, 8364], "\"", "-x"], SI) end, S),
    {More, S2} = many(3, fun(SI) -> pick([{cd, "/usr"}, {cd, <<"/usr/share">>}, {cd, "/no/such/place"}, {cd, "/"}, {arg0, "other"}, {arg0, <<"name">>}, {env, [{"A", "1"}, {"HOME", false}]}, {env, [{"B", "x y"}, {"A", "2"}, {"A", "3"}]},
        {env, [{"C", [252, 8364]}]}, {env, []}, {env, [{"HOME", "/"}, {"HOME", false}, {"B", ""}]}], SI) end, S1),
    {Ends, S3} = ends(S2),
    {{{spawn_executable, "/bin/sh"}, [{args, ["-c", Do, "sh" | Args]}, {env, [{"HOME", "/home"}]}, stderr_to_stdout, {cd, "/usr/lib"}] ++ More ++ Ends, []}, S3};
made(other_files, S) ->
    {Do, S1} = pick(["read x <&3; echo got $x >&4", "echo a >&4; exit 9"], S),
    {Ends, S2} = ends(S1),
    {{{spawn, "/bin/sh -c 'exec 2>/dev/null; " ++ Do ++ "'"}, [nouse_stdio | Ends -- [in]], [{command, "hello\n"} || hd(Do) =:= $r]}, S2};
made(absent, S) ->
    {What, S1} = pick([{spawn_executable, "/no/such/program"}, {spawn_executable, "/usr"}, {spawn_executable, "/etc/hosts"}, {spawn_executable, "cat"}, {spawn, "no_such_program_at_all 1"}, {spawn, ""}, {spawn, " "}, {spawn_executable, ""},
        {spawn, [$a, 0]}, {spawn, {a, "b"}}, {spawn_executable, 5}, {spawn_executable, [97, -1]}, {spawn, "/usr/bin/true x"}, {spawn_executable, "/usr/bin/true"}], S),
    {Wrong, S2} = pick([[], [], [{args, [a]}], [{args, "ab"}], [{arg0, 1}], [{env, [{"A", 1}]}], [{env, [{"A=B", "1"}]}], [{env, [{"", "1"}]}], [{cd, 1}], [{cd, "a" ++ [0]}], [{packet, 3}], [{line, 0}], [{line, -1}], [{line, 5}, {packet, 1}], [none], [{busy_limits_port, {2, 1}}], [exit_status, exit_status], [{args, []}], [{arg0, "x"}]], S1),
    {Ends, S3} = ends(S2),
    {{What, [stderr_to_stdout | Wrong ++ Ends], []}, S3}.

ends(S) -> pick([[], [exit_status], [eof], [exit_status, eof], [exit_status, binary], [eof, binary, exit_status], [exit_status, in]], S).

text(S) ->
    {T, S1} = pick(["x", <<"some bytes">>, "", [<<"one ">>, "two", [[], 3 | <<"four">>]], lists:seq(0, 255), binary:copy(<<"long ">>, 100), lists:duplicate(254, 1), lists:duplicate(255, 1), a, [a], [256], [<<1:3>>], <<>>], S),
    {Way, S2} = pick([command, command, message, not_waiting, forced], S1),
    % A message that is not a command would end the port.
    {{case is_iodata(T) of true -> Way; false when Way =:= message -> command; false -> Way end, T}, S2}.
