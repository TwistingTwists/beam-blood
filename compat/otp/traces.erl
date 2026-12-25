%% Random tracing: who is told what of which process and which function. compare.py runs this on OTP and on the VM. steps.erl says how.
%%
%% Two processes do small jobs, and two others are told of them, partly in two sessions. After each step it is compared what those have heard of each
%% process, in this order. In which order they hear of different ones is anybody's guess, as with OTP these run at the same time.
%% All functions that are traced are in traced.erl: if those who hear of calls made some themselves, they would never stop to tell each other.
-module(traces).
-export([again/0, traces/0, one_round/1, work/0, hear/1]).
-import(steps, [attempt/1, many/3, pick/2, random/2]).
-import(traced, [catcher/1, deep/1, down/1, even/1, nothing/0, old/1, three/3, thrower/1, wait/1]).
-compile({nowarn_deprecated_function, []}).

traces() -> steps:print(?MODULE, 400).
again() -> steps:again(?MODULE).

work() -> receive {do, From, Do} -> From ! {did, attempt(Do)}, work(); {ping, From} -> From ! pong, work(); _ -> work() end.
hear(Said) -> receive {tell, From} -> From ! {heard, lists:reverse(Said)}, hear([]); M -> hear([M | Said]) end.

job(S0, Other) ->
    {What, S1} = pick([down, even, deep, deep, catcher, old, old, wait, wait, three, nothing, thrower, apply, function, built_in, built_in, built_in, send, send, dead, spawn, spawn, spawn_link, link, unlink, name, crash, reverse], S0),
    {N, S2} = random(4, S1),
    {case What of
        down -> fun() -> down(N) end;
        even -> fun() -> even(N) end;
        deep -> fun() -> deep(N) end;
        catcher -> fun() -> catcher(N) end;
        old -> fun() -> old(case N of 0 -> a; _ -> N end) end;
        wait -> fun() -> wait(N) end;
        three -> fun() -> three(N, {a, N}, [b]) end;
        nothing -> fun traced:nothing/0;
        thrower -> fun() -> thrower(N) end;
        apply -> fun() -> apply(traced, even, [N]) end;
        function -> fun() -> F = fun traced:deep/1, F(N) end;
        built_in -> fun() -> {erlang:crc32(<<N>>), erlang:adler32("a"), erlang:crc32(N, "abc")} end;
        reverse -> fun() -> erlang:crc32(case N of 0 -> a; _ -> "b" end) end;
        send -> fun() -> self() ! {go, N}, self() ! other, N end;
        dead -> fun() -> get(dead) ! {go, N}, Other ! N end;
        spawn -> fun() -> {P, M} = spawn_monitor(traced, child, [case N of 0 -> normal; _ -> N end]), receive {'DOWN', M, _, P, Why} -> Why end end;
        spawn_link -> fun() -> process_flag(trap_exit, true), P = spawn_link(traced, child, [N]), receive {'EXIT', P, Why} -> process_flag(trap_exit, false), Why end end;
        link -> fun() -> link(Other) end;
        unlink -> fun() -> unlink(Other) end;
        name -> fun() -> {register(a_name, self()), unregister(a_name)} end;
        crash -> fun() -> erlang:error(N) end
    end, S2}.

%% ---- the rounds

one_round(S) ->
    [Dead] = [P || {P, M} <- [spawn_monitor(fun traced:nothing/0)], receive {'DOWN', M, _, _, _} -> true end],
    [put(K, spawn(?MODULE, work, [])) || K <- [one, two]], [put(K, spawn(?MODULE, hear, [[]])) || K <- [ear, other_ear]], put(dead, Dead),
    [do(get(K), fun() -> put(dead, Dead) end) || K <- [one, two]],
    [put(K, trace:session_create(K, get(T), [])) || {K, T} <- [{session, ear}, {second, other_ear}]],
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{F, Arguments, Do}, SJ} = step(SI),
        {{["traces:", atom_to_list(F)], steps:number(S, I), {named(Arguments), named(attempt(Do)), heard()}}, SJ}
    end, S * 7919 + 1, lists:seq(1, 40)),
    [trace:session_destroy(get(K)) || K <- [session, second]],
    [erlang:trace_pattern({M, '_', '_'}, false, O) || M <- [traced, erlang], O <- [[], [local], [meta, call_count, call_time, call_memory]]],
    erlang:trace_pattern(send, true, []), erlang:trace_pattern('receive', true, []), erlang:trace(new_processes, false, [all]), erlang:system_flag(trace_control_word, 0),
    [begin unlink(get(K)), exit(erase(K), kill) end || K <- [one, two, ear, other_ear]],
    erase(),
    Lines.

do(P, Do) -> P ! {do, self(), Do}, receive {did, X} -> X end.

%% What has been said until now, of each process by itself.
heard() ->
    [begin get(K) ! {ping, self()}, receive pong -> ok end end || K <- [one, two]],
    R = erlang:trace_delivered(all), receive {trace_delivered, all, R} -> ok end,
    [begin get(E) ! {tell, self()}, receive {heard, L} -> lists:keysort(1, [{named(W), [message(M) || M <- L, element(2, M) =:= W]} || W <- lists:usort([element(2, M) || M <- L])]) end end || E <- [ear, other_ear]].
message(M) when element(1, M) =:= trace_ts -> L = tuple_to_list(M), named([with_time | lists:droplast(L)] ++ [kind(lists:last(L))]);
message(M) -> named(tl(tuple_to_list(M))).
kind({_, _, _}) -> time; kind({N, _}) when is_integer(N) -> strict; kind(N) when is_integer(N) -> number.

%% A term without what differs from run to run.
named(P) when is_pid(P) -> case [K || {K, V} <- get(), V =:= P] of [K | _] -> K; [] when P =:= self() -> main; [] -> somebody end;
named([H | T]) -> [named(H) | named(T)];
named({call_time, L}) when is_list(L) -> {call_time, lists:sort([{named(P), N} || {P, N, _, _} <- L])};
named({call_memory, L}) when is_list(L) -> {call_memory, lists:sort([{named(P), N} || {P, N, _} <- L])};
named(T) when is_tuple(T) -> list_to_tuple(named(tuple_to_list(T)));
named(X) when is_reference(X); is_port(X); is_function(X) -> opaque;
named(X) -> X.

step(S0) ->
    {What, S1} = pick([job, job, job, job, job, flags, flags, flags, flags, pattern, pattern, pattern, pattern, pattern, info, info, info, events, word, renew], S0),
    step(What, S1).

step(job, S) ->
    {W, S1} = pick([one, one, two], S), {Jobs, S2} = many(3, fun(SI) -> job(SI, get(case W of one -> two; two -> one end)) end, S1), P = get(W),
    {{job, [W, length(Jobs)], fun() -> [do(P, J) || J <- Jobs] end}, S2};
step(flags, S) ->
    {Who, S1} = who(S), {On, S2} = pick([true, true, true, false], S1), {Flags, S3} = flags(S2), {In, S4} = pick([none, none, session, second], S3), {Ear, S5} = pick([ear, ear, other_ear], S4),
    case In of
        none -> {{flags, [Who, On, Flags, Ear], fun() -> erlang:trace(get(Who), On, [{tracer, get(Ear)} | Flags]) end}, S5};
        _ -> {{flags, [In, Who, On, Flags], fun() -> trace:process(get(In), get(Who), On, Flags) end}, S5}
    end;
step(pattern, S) ->
    {MFA, S1} = functions(S), {Spec, S2} = specification(S1), {Options, S3} = options(S2), {In, S4} = pick([none, none, session, second], S3),
    {{pattern, [In, MFA, Spec, Options], fun() -> case In of none -> erlang:trace_pattern(MFA, Spec, Options); _ -> trace:function(get(In), MFA, Spec, Options) end end}, S4};
step(events, S) ->
    {Which, S1} = pick([send, 'receive'], S), {In, S2} = pick([none, session, second], S1),
    {Spec, S3} = pick([true, true, false, [{[main, '_'], [], []}], [{['_', {go, '$1'}], [{'>', '$1', 1}], [{message, {{'$1', {self}}}}]}], [{['_', '_', {go, '_'}], [], []}, {['_', undefined, '_'], [], [{message, undefined}]}], [{'_', [], [{message, '$_'}]}], [a], foo], S2),
    {{events, [In, Which, Spec], fun() -> case {In, Which} of {none, _} -> erlang:trace_pattern(Which, Spec, []); {_, send} -> trace:send(get(In), Spec, []); _ -> trace:recv(get(In), Spec, []) end end}, S3};
step(info, S) ->
    {What, S1} = pick([process, process, function, function, function, other, sessions], S), {In, S2} = pick([none, none, session, second], S1),
    case What of
        process -> {W, S3} = pick([one, two, dead], S2), {Item, S4} = pick([flags, tracer, flags, tracer, foo], S3), P = get(W), {{info, [In, W, Item], info(In, P, Item)}, S4};
        function -> {F, S3} = one_function(S2), {Item, S4} = pick([all, all, all, traced, match_spec, meta_match_spec, meta, call_count, call_time, call_memory, foo], S3), {{info, [In, F, Item], info(In, F, Item)}, S4};
        other -> {W, S3} = pick([new, new_processes, send, 'receive', on_load, foo, 1], S2), {Item, S4} = pick([flags, tracer, match_spec, all, traced], S3), {{info, [In, W, Item], info(In, W, Item)}, S4};
        sessions -> {W, S3} = pick([one, two, all, send, 'receive', new, new_processes, on_load, f, f, foo], S2), {F, S4} = one_function(S3),
            {{sessions, [W, F], fun() -> [N || {N, _} <- trace:session_info(case W of f -> F; _ -> case get(W) of undefined -> W; P -> P end end)] end}, S4}
    end;
step(word, S) -> {N, S1} = random(5, S), {{word, [N], fun() -> {erlang:system_flag(trace_control_word, N), erlang:system_info(trace_control_word)} end}, S1};
step(renew, S) ->
    {K, S1} = pick([session, second], S), {E, S2} = pick([ear, other_ear], S1),
    {{renew, [K, E], fun() -> Old = trace:session_destroy(get(K)), put(K, trace:session_create(K, get(E), [])), Old end}, S2}.

info(none, What, Item) -> fun() -> erlang:trace_info(What, Item) end;
info(In, What, Item) -> fun() -> trace:info(get(In), What, Item) end.

who(S) -> pick([one, one, one, two, two, dead], S).
%% When a process runs and is collected is for each system to say.
flags(S) ->
    many(3, fun(SI) -> pick([call, call, call, call, send, 'receive', procs, procs, set_on_spawn, set_on_first_spawn, set_on_link, set_on_first_link, arity, return_to, return_to, silent, timestamp, monotonic_timestamp, strict_monotonic_timestamp, ports, exiting,
        foo], SI) end, S).
functions(S) ->
    pick([{traced, '_', '_'}, {traced, '_', '_'}, {traced, down, 1}, {traced, even, 1}, {traced, odd, '_'}, {traced, deep, 1}, {traced, deep, 1}, {traced, thrower, 1}, {traced, catcher, 1}, {traced, old, 1}, {traced, wait, 1}, {traced, child, 1},
        {traced, three, 3}, {traced, nothing, 0}, {erlang, crc32, '_'}, {erlang, crc32, 1}, {erlang, adler32, 1}, {traced, absent, 1}, {absent, '_', '_'}, {traced, '_', 1}, on_load, foo, {a, b}], S).
one_function(S) -> pick([{traced, deep, 1}, {traced, down, 1}, {traced, even, 1}, {traced, catcher, 1}, {traced, child, 1}, {erlang, crc32, 1}, {erlang, adler32, 1}, {traced, absent, 1}, {absent, x, 1}, {traced, x}], S).
options(S) ->
    {O, S1} = pick([[], [], [global], [local], [local], [local], [local], [meta], [meta, local], [call_count], [call_time], [call_memory], [local, call_count], [meta, call_time], [local, call_memory], [call_count, call_time], [global, local], [foo], foo], S),
    {E, S2} = pick([none, none, ear, other_ear], S1),
    {if E =/= none, is_list(O) -> [case X of meta -> {meta, get(E)}; _ -> X end || X <- O]; true -> O end, S2}.
specification(S) ->
    {K, S1} = random(10, S),
    if
        K < 3 -> {true, S1};
        K =:= 3 -> {false, S1};
        K =:= 4 -> pick([restart, pause, [], foo, [{a, [], []}], [{'_', [], [{no_function, 1}]}]], S1);
        true -> many(2, fun clause/1, S1)
    end.
clause(S) ->
    {Head, S1} = pick(['_', '_', '_', ['$1'], ['$1'], [1], [2], ['$1', '_', '$2'], [], '$1'], S),
    One = Head =:= '$1' orelse is_list(Head) andalso lists:member('$1', Head),
    {Guards, S2} = many(1, fun(SI) -> pick([{'==', {self}, {self}}, {'=:=', {get_tcw}, 2}, {is_atom, {caller}}, {'<', 1, 2}, {'=:=', {get_tcw}, 0}] ++ [G || One, G <- [{is_integer, '$1'}, {'>', '$1', 1}]], SI) end, S1),
    {Body, S3} = many(3, fun(SI) -> pick([{return_trace}, {return_trace}, {exception_trace}, {exception_trace}, {message, {caller}}, {message, {caller_line}}, {message, true}, {message, false}, {message, {{a, {get_tcw}}}}, {message, '$_'}, {message, '$$'}, {silent, true},
        {silent, false}, {set_tcw, 2}, {set_tcw, a}, {enable_trace, send}, {disable_trace, send}, {trace, [], [procs]}, {trace, [procs], [silent]}, {enable_trace, foo}, {element, 1, 2}, true, foo, {const, {b}}] ++ [{message, '$1'} || One], SI) end, S2),
    {{Head, Guards, Body}, S3}.
