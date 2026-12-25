%% What processes do to each other: links, monitors, exit signals, names, aliases, timers, `receive`, and the tables and
%% modules they share. compare.py runs this on OTP and on the VM and compares.
%%
%% `cases` answers questions one by one, each in a process of its own and all at the same time. `random` lets groups of
%% processes do things to each other that nobody has chosen, and tells what each of them has seen in the end. `binaries`
%% passes binaries around, some of them long enough to be shared.
-module(processes).
-export([cases/0, random/0, binaries/0, prepare/0]).
-export([keep/1, wake/1, id/1]).

%% ---- questions

cases() ->
    quiet(),
    All = signals() ++ names() ++ sending() ++ monitors() ++ aliases() ++ spawning() ++ flags() ++ information() ++ timers() ++ receiving() ++ tables() ++ terms() ++ modules() ++ urgent() ++ requests() ++ suspending() ++ waiting(),
    Asked = [{Name, ask(F)} || {Name, F} <- All],
    [erlang:display({Name, answer(P)}) || {Name, P} <- Asked],
    [erlang:display({Name, answer(ask(F))}) || {Name, F} <- alone()],
    ok.

%% They hold up everybody else, so nothing else may run at that time.
alone() -> [
    %% The timeout starts after a long call, in the same turn, and whoever looks at a clock in between would help it.
    %% A call takes longer when the computer is busy, so half of the shortest one is what a later one takes for certain.
    {after_long_call, fun() -> Shortest = fun() -> lists:min([took(fun long/0) || _ <- [1, 2, 3]]) end, Before = Shortest(), Took = [took(fun() -> long(), F() end) || F <- [
        fun() -> receive x -> x after 150 -> ok end end, fun() -> N = id(150), receive x -> x after N -> ok end end, fun() -> erlang:send_after(150, self(), x), receive x -> ok end end]], Long = min(Before, Shortest()), [T >= Long div 2 + 149000 || T <- Took] end},
    {after_nothing, fun() -> [receive x -> x after N -> N end || N <- [0, 0, 1, 0]] end},
    {after_clocks, fun() -> A = erlang:system_time() - erlang:monotonic_time() - erlang:time_offset(), long(), receive after 1 -> ok end, B = erlang:system_time() - erlang:monotonic_time() - erlang:time_offset(),
        C = os:system_time(millisecond) - erlang:system_time(millisecond), [abs(A) < 5000000, abs(B) < 5000000, abs(C) < 100] end}
].

%% Some 40 milliseconds of work.
long() -> byte_size(erlang:md5(binary:copy(<<7>>, 8000000))).
took(F) -> T = erlang:monotonic_time(microsecond), F(), erlang:monotonic_time(microsecond) - T.

%% Functions that cannot answer at once, called in every way there is. A call that starts over must find its arguments
%% where they were.
waiting() ->
    P = idle(),
    Calls = [{erlang, system_time, [millisecond]}, {os, system_time, [second]}, {erlang, statistics, [wall_clock]}, {erlang, send_after, [0, self(), 1]}, {erlang, start_timer, [0, self(), 1, []]},
             {erlang, timestamp, []}, {erlang, localtime, []}, {erlang, process_info, [P, message_queue_len]}, {erlang, is_process_alive, [P]}, {erlang, check_process_code, [P, processes]},
             {erlang, garbage_collect, [P]}, {ets, new, [some, []]}, {erlang, spawn_opt, [erlang, display_string, [""], []]}, {erlang, open_port, [{spawn_driver, "none"}, []]},
             {erlang, system_time, [never]}, {prim_file, get_cwd, []}, {erl_ddll, info, []}, {erlang, port_info, [none]}],
    [{{waiting, How, F, length(As)}, fun() -> kind(call(How, M, F, As)) end} || How <- lists:seq(1, 12), {M, F, As} <- Calls].

call(1, M, F, As) -> apply(M, F, As);
call(2, M, F, As) -> X = apply(M, F, As), id(X);
call(3, M, F, As) -> apply(id(named(M, F, As)), As);
call(4, M, F, As) -> X = apply(id(named(M, F, As)), As), id(X);
call(5, M, F, [A]) -> G = fun M:F/1, G(A);
call(5, M, F, [A, B]) -> M:F(A, B);
call(5, M, F, []) -> M:F();
call(5, M, F, As) -> erlang:apply(M, F, As);
call(6, M, F, [A]) -> X = M:F(A), id(X);
call(6, M, F, [A, B]) -> G = fun M:F/2, X = G(A, B), id(X);
call(6, M, F, []) -> X = M:F(), id(X);
call(6, M, F, As) -> X = erlang:apply(M, F, As), id(X);
call(7, M, F, As) -> apply(id(fun erlang:apply/3), [M, F, As]);
call(8, M, F, As) -> X = apply(id(fun erlang:apply/2), [named(M, F, As), As]), id(X);
call(9, M, F, As) -> (id(fun erlang:apply/3))(M, F, As);
call(10, M, F, As) -> X = (id(fun erlang:apply/2))(named(M, F, As), As), id(X);
call(11, M, F, As) -> {P, R} = spawn_monitor(fun() -> exit({said, apply(M, F, As)}) end), receive {'DOWN', R, process, P, {said, X}} -> X; {'DOWN', R, process, P, {X, _}} -> X end;
call(12, M, F, As) -> [X] = lists:map(fun(As1) -> apply(erlang, apply, [M, F, As1]) end, [As]), X.

named(M, F, As) -> N = length(As), fun M:F/N.

%% What does not change from one call to the next.
kind(N) when is_integer(N), N > 1000000 -> {digits, length(integer_to_list(N))};
kind(N) when is_integer(N) -> integer;
kind(R) when is_reference(R) -> reference;
kind(P) when is_pid(P) -> pid;
kind(T) when is_tuple(T) -> list_to_tuple([kind(X) || X <- tuple_to_list(T)]);
kind(L) when is_list(L) -> list;
kind(X) -> X.

ask(F) -> spawn_monitor(fun() -> exit({said, try F() catch C:R:_ -> {C, R} end}) end).
answer({P, R}) -> receive {'DOWN', R, _, P, {said, X}} -> X; {'DOWN', R, _, P, Why} -> {died, hide(Why)} after 5000 -> timeout end.

%% Reports of crashes are not compared.
quiet() -> case whereis(logger) of undefined -> ok; _ -> logger:set_primary_config(level, none) end.

%% Everything that has arrived and what still comes soon.
all() -> receive M -> [M | all()] after 100 -> [] end.
dead() -> {P, R} = spawn_monitor(fun() -> ok end), receive {'DOWN', R, _, _, _} -> P end.
idle() -> spawn(fun() -> receive go -> ok end end).
trap() -> process_flag(trap_exit, true).
ended(P, R) -> receive {'DOWN', R, _, _, W} -> hide(W) after 3000 -> {alive, is_process_alive(P)} end.
fate(F) -> {P, R} = spawn_monitor(F), ended(P, R).
seen(P, R) -> [seen(M, P, R) || M <- all()].
seen({'EXIT', P, W}, P, _) -> {exit, hide(W)};
seen({'DOWN', R, A, P, W}, P, R) -> {down, A, hide(W)};
seen(M, _, _) -> hide(M).

%% Addresses differ, and so do stack traces that show OTP's own functions.
hide(X) when is_pid(X) -> pid;
hide(X) when is_reference(X) -> ref;
hide(X) when is_port(X) -> port;
hide(X) when is_function(X) -> function;
hide([{M, F, A, L} | _]) when is_atom(M), is_atom(F), is_list(L) -> {trace, M, F, hide(A)};
hide([H | T]) -> [hide(H) | hide(T)];
hide(X) when is_tuple(X) -> list_to_tuple(hide(tuple_to_list(X)));
hide(X) -> X.

id(X) -> X.

signals() -> [
    {link_dead, fun() -> link(dead()) end},
    {link_dead_trapping, fun() -> trap(), P = dead(), {link(P), seen(P, x)} end},
    {link_self, fun() -> {link(self()), unlink(self()), process_info(self(), links)} end},
    {link_bad, fun() -> link(id(foo)) end}, {unlink_bad, fun() -> unlink(id(foo)) end},
    {link_twice, fun() -> P = idle(), link(P), link(P), {links, L} = process_info(self(), links), unlink(P), {length(L), process_info(self(), links)} end},
    {link_both, fun() -> trap(), S = self(), P = spawn(fun() -> link(S), S ! linked, receive go -> exit(done) end end), link(P), receive linked -> ok end, P ! go, seen(P, x) end},
    {unlink_flushes_nothing, fun() -> trap(), P = spawn_link(fun() -> exit(foo) end), timer(20), {unlink(P), seen(P, x)} end},
    {unlink_then_death, fun() -> trap(), P = spawn_link(fun() -> receive go -> exit(foo) end end), unlink(P), P ! go, seen(P, x) end},
    {order_of_exit_and_down, fun() -> trap(), {P, R} = spawn_opt(fun() -> exit(bye) end, [link, monitor]), seen(P, R) end},
    {order_monitored_first, fun() -> trap(), P = spawn(fun() -> receive go -> exit(bye) end end), R = monitor(process, P), link(P), P ! go, seen(P, R) end},
    {two_monitors, fun() -> P = idle(), A = monitor(process, P), B = monitor(process, P), P ! go, [case M of {'DOWN', A, _, _, W} -> {a, W}; {'DOWN', B, _, _, W} -> {b, W} end || M <- all()] end},
    {normal_from_partner, fun() -> P = spawn_link(fun() -> ok end), {seen(P, x), process_info(self(), links)} end},
    {normal_trapped, fun() -> trap(), P = spawn_link(fun() -> ok end), seen(P, x) end},
    {chain, fun() -> trap(), P = spawn_link(fun() -> spawn_link(fun() -> spawn_link(fun() -> exit(deep) end), receive x -> ok end end), receive x -> ok end end), seen(P, x) end},
    {chain_trapped, fun() -> S = self(), spawn(fun() -> trap(), P = spawn_link(fun() -> exit(deep) end), receive {'EXIT', P, W} -> S ! {trapped, W} end end), all() end},
    {partner_dies, fun() -> spawn_link(fun() -> exit(foo) end), all() end},
    {partner_crashes, fun() -> spawn_link(fun() -> id(1) / id(0) end), all() end},
    {partner_throws, fun() -> trap(), P = spawn_link(fun() -> throw(ball) end), seen(P, x) end},
    {partner_errs, fun() -> trap(), P = spawn_link(fun() -> error({my, reason}) end), seen(P, x) end},
    {partner_exits_kill, fun() -> spawn_link(fun() -> exit(kill) end), all() end},
    {partner_exits_kill_trapped, fun() -> trap(), P = spawn_link(fun() -> exit(kill) end), seen(P, x) end},
    {partner_is_killed, fun() -> P = spawn_link(fun() -> receive x -> ok end end), exit(P, kill), all() end},
    {exit_self_normal, fun() -> exit(self(), normal), alive end},
    {exit_self_normal_trapping, fun() -> trap(), {exit(self(), normal), seen(self(), x)} end},
    {exit_self_other, fun() -> exit(self(), foo), alive end},
    {exit_self_trapping, fun() -> trap(), self() ! first, exit(self(), foo), self() ! last, seen(self(), x) end},
    {exit_self_kill_trapping, fun() -> trap(), exit(self(), kill), alive end},
    {exit_other_normal, fun() -> P = idle(), exit(P, normal), is_process_alive(P) end},
    {exit_other_normal_trapping, fun() -> S = self(), P = spawn(fun() -> trap(), S ! up, receive M -> S ! M end end), receive up -> ok end, exit(P, normal), seen(self(), x) end},
    {exit_other_kill, fun() -> P = spawn(fun() -> trap(), receive go -> ok end end), R = monitor(process, P), exit(P, kill), seen(P, R) end},
    {exit_dead, fun() -> exit(dead(), foo) end}, {exit_bad, fun() -> exit(id(foo), bar) end},
    {exit_with_term, fun() -> trap(), P = spawn_link(fun() -> receive x -> ok end end), exit(P, {a, [b, "c", 1.5, <<1, 2, 3>>, #{d => e}]}), seen(P, x) end},
    {exit_after_message, fun() -> P = spawn(fun() -> receive a -> exit(got_a) end end), R = monitor(process, P), P ! a, exit(P, too_late), case ended(P, R) of got_a -> either; too_late -> either end end},
    {trap_after_death, fun() -> P = spawn_link(fun() -> receive go -> ok end end), trap(), exit(P, foo), seen(P, x) end},
    {trap_flag, fun() -> [process_flag(trap_exit, X) || X <- [true, true, false, false]] end},
    {uncaught_exit, fun() -> fate(fun() -> exit({a, b}) end) end}, {uncaught_throw, fun() -> fate(fun() -> throw(x) end) end},
    {uncaught_error, fun() -> fate(fun() -> hd(id([])) end) end}, {uncaught_error_term, fun() -> fate(fun() -> error("why") end) end},
    {uncaught_badmatch, fun() -> fate(fun() -> a = id(b) end) end}, {uncaught_exit_normal, fun() -> fate(fun() -> exit(normal) end) end},
    {uncaught_exit_shutdown, fun() -> fate(fun() -> exit(shutdown) end) end}
].

names() -> [
    {register_undefined, fun() -> register(undefined, self()) end}, {register_dead, fun() -> register(name1, dead()) end},
    {register_twice, fun() -> register(name2, self()), register(name3, self()) end}, {register_taken, fun() -> P = idle(), register(name4, P), register(name4, self()) end},
    {register_other, fun() -> P = idle(), {register(name5, P), whereis(name5) =:= P, process_info(P, registered_name)} end},
    {register_bad, fun() -> register("name", self()) end}, {register_bad_pid, fun() -> register(name6, id(foo)) end},
    {register_unknown, fun() -> register(name7, list_to_pid("<0.99999.0>")) end},
    {unregister_unknown, fun() -> unregister(nobody) end}, {unregister, fun() -> register(name8, self()), {unregister(name8), whereis(name8), process_info(self(), registered_name)} end},
    {register_again, fun() -> register(name9, self()), unregister(name9), register(name10, self()), {whereis(name9), whereis(name10) =:= self(), process_info(self(), registered_name)} end},
    {name_of_dead, fun() -> P = idle(), register(name11, P), R = monitor(process, P), P ! go, ended(P, R), {whereis(name11), register(name11, self())} end},
    {whereis_bad, fun() -> whereis(id("a")) end}, {whereis_unknown, fun() -> whereis(nobody) end},
    {registered, fun() -> register(name12, self()), lists:member(name12, registered()) end},
    {unregister_other, fun() -> P = idle(), register(name13, P), {unregister(name13), process_info(P, registered_name), is_process_alive(P)} end}
].

sending() -> [
    {send_reference, fun() -> make_ref() ! hello end}, {send_number, fun() -> id(12) ! hello end}, {send_unknown_name, fun() -> nobody ! hello end},
    {send_name_and_node, fun() -> {nobody, node()} ! hello end}, {send_far, fun() -> {nobody, 'x@y'} ! hello end}, {send_bad_tuple, fun() -> id({a, 1}) ! hello end},
    {send_named, fun() -> register(name20, self()), name20 ! a, {name20, node()} ! b, all() end}, {send_dead, fun() -> dead() ! hello end},
    {send3, fun() -> [erlang:send(self(), a, O) || O <- [[], [nosuspend], [noconnect], [nosuspend, noconnect]]] end},
    {send3_unknown, fun() -> erlang:send(nobody, a, []) end}, {send3_bad_option, fun() -> erlang:send(self(), a, [foo]) end}, {send3_far, fun() -> erlang:send({nobody, 'x@y'}, a, [noconnect]) end},
    {order, fun() -> S = self(), spawn(fun() -> [S ! N || N <- lists:seq(1, 200)] end), L = all(), L =:= lists:seq(1, 200) end},
    {copies, fun() -> S = self(), T = {[1, 2.5, "abc"], #{a => <<1:3>>, "b" => {}}, <<0:800>>, 1 bsl 100, fun lists:map/2, S}, P = spawn(fun() -> receive M -> S ! M end end), P ! T, receive T -> same end end},
    {large, fun() -> S = self(), T = lists:seq(1, 50000), P = spawn(fun() -> receive M -> S ! lists:sum(M) end end), P ! T, all() end},
    {part_of_binary, fun() -> S = self(), <<_:4, T:1000/bitstring, _/bitstring>> = binary:copy(<<"abcdefg">>, 100), P = spawn(fun() -> receive M -> S ! {M} end end), P ! T, receive {T} -> same end end}
].

monitors() -> [
    {monitor_bad, fun() -> monitor(process, id("x")) end}, {monitor_type, fun() -> monitor(id(foo), self()) end},
    {monitor_far, fun() -> monitor(process, {a, 'x@y'}) end}, {monitor_dead, fun() -> P = dead(), R = monitor(process, P), seen(P, R) end},
    {monitor_unknown_name, fun() -> R = monitor(process, nobody), seen({nobody, node()}, R) end},
    {monitor_name, fun() -> P = idle(), register(name30, P), R = monitor(process, name30), P ! go, seen({name30, node()}, R) end},
    {monitor_name_node, fun() -> P = idle(), register(name31, P), R = monitor(process, {name31, node()}), P ! go, seen({name31, node()}, R) end},
    {monitor_self, fun() -> R = monitor(process, self()), {demonitor(R, [info]), all()} end},
    {monitor_time, fun() -> R = monitor(time_offset, clock_service), {is_reference(R), demonitor(R, [info])} end},
    {monitor_tag, fun() -> P = dead(), R = monitor(process, P, [{tag, {my, tag}}]), [case M of {T, R, A, P, C} -> {T, A, C}; O -> O end || M <- all()] end},
    {monitor_tag_last, fun() -> P = idle(), R = monitor(process, P, [{tag, a}, {tag, b}]), P ! go, [case M of {T, R, _, P, C} -> {T, C}; O -> O end || M <- all()] end},
    {monitor_bad_option, fun() -> monitor(process, self(), [foo]) end}, {monitor_bad_alias, fun() -> monitor(process, self(), [{alias, foo}]) end}, {monitor_improper, fun() -> monitor(process, self(), id([{tag, a} | b])) end},
    {demonitor_other, fun() -> demonitor(make_ref()) end}, {demonitor_other_info, fun() -> demonitor(make_ref(), [info]) end},
    {demonitor_bad, fun() -> demonitor(id(foo)) end}, {demonitor_bad_option, fun() -> demonitor(make_ref(), [x]) end},
    {demonitor_info, fun() -> P = idle(), R = monitor(process, P), {demonitor(R, [info]), demonitor(R, [info])} end},
    {demonitor_late, fun() -> P = dead(), R = monitor(process, P), timer(20), {demonitor(R), seen(P, R)} end},
    {demonitor_flush, fun() -> P = dead(), R = monitor(process, P), timer(20), {demonitor(R, [flush]), seen(P, R)} end},
    {demonitor_flush_info, fun() -> P = dead(), R = monitor(process, P), timer(20), {demonitor(R, [flush, info]), seen(P, R)} end},
    {demonitor_flush_only_that, fun() -> P = dead(), A = monitor(process, P), B = monitor(process, P), timer(20), demonitor(A, [flush]), seen(P, B) end},
    {demonitor_from_other, fun() -> P = idle(), R = monitor(process, P), S = self(), spawn(fun() -> S ! try demonitor(R, [info]) catch C:E -> {C, E} end end), X = all(), P ! go, {X, seen(P, R)} end}
].

aliases() -> [
    {alias, fun() -> A = alias(), A ! one, B = unalias(A), A ! two, {B, unalias(A), all()} end},
    {alias_reply, fun() -> A = alias([reply]), A ! one, A ! two, {all(), unalias(A)} end},
    {alias_bad, fun() -> alias(id([foo])) end}, {alias_of_other, fun() -> S = self(), spawn(fun() -> S ! alias() end), receive A -> unalias(A) end end},
    {alias_bad_reference, fun() -> unalias(id(foo)) end}, {alias_demonitor_only, fun() -> demonitor(alias(), [info]) end},
    {alias_from_other, fun() -> A = alias(), spawn(fun() -> A ! hello end), all() end},
    {alias_monitor_explicit, fun() -> P = idle(), R = monitor(process, P, [{alias, explicit_unalias}]), R ! a, demonitor(R), R ! b, {unalias(R), R ! c, all()} end},
    {alias_monitor_demonitor, fun() -> P = idle(), R = monitor(process, P, [{alias, demonitor}]), R ! a, demonitor(R), R ! b, {unalias(R), all()} end},
    {alias_monitor_down, fun() -> P = idle(), R = monitor(process, P, [{alias, demonitor}]), P ! go, X = seen(P, R), R ! b, {X, all()} end},
    {alias_monitor_reply, fun() -> P = idle(), R = monitor(process, P, [{alias, reply_demonitor}]), R ! a, R ! b, X = all(), P ! go, {X, seen(P, R), demonitor(R, [info])} end},
    {alias_unalias_keeps_monitor, fun() -> P = idle(), R = monitor(process, P, [{alias, demonitor}]), X = unalias(R), P ! go, {X, seen(P, R)} end},
    {alias_send3, fun() -> A = alias(), {erlang:send(A, x, []), all()} end}, {alias_dead, fun() -> S = self(), {P, M} = spawn_monitor(fun() -> S ! alias() end), receive A when is_reference(A) -> ended(P, M), A ! x end end}
].

spawning() -> [
    {spawn_bad_option, fun() -> spawn_opt(fun() -> ok end, id([foo])) end}, {spawn_improper, fun() -> spawn_opt(fun() -> ok end, id([link | foo])) end},
    {spawn_bad, fun() -> spawn(id(foo)) end}, {spawn_bad3, fun() -> spawn(a, b, id(c)) end}, {spawn_wrong_arity, fun() -> hide(spawn(id(fun(X) -> X end))) end},
    {spawn_undefined, fun() -> fate2(nomod, nofun, [1]) end}, {spawn_undefined_function, fun() -> fate2(lists, nofun, [1, 2]) end}, {spawn_mfa, fun() -> fate2(erlang, exit, [hello]) end},
    {spawn_external_fun, fun() -> S = self(), spawn(lists, foreach, [fun(X) -> S ! X end, [1, 2]]), all() end},
    {spawn_monitor_options, fun() -> {P, R} = spawn_opt(fun() -> exit(x) end, [{monitor, [{tag, t}, {alias, reply_demonitor}]}]), [case M of {t, R, process, P, W} -> W end || M <- all()] end},
    {spawn_monitor_bad, fun() -> trap(), X = try spawn_opt(fun() -> ok end, id([link, {monitor, [foo]}])) catch C:E -> {C, E} end, {X, all()} end},
    {spawn_options, fun() -> P = spawn_opt(fun() -> receive go -> ok end end, [{priority, high}, {min_heap_size, 5000}, {fullsweep_after, 7}, {message_queue_data, off_heap}, {max_heap_size, 100000}, {min_bin_vheap_size, 100}]),
        [process_info(P, I) || I <- [priority, min_heap_size, fullsweep_after, message_queue_data, min_bin_vheap_size]] end},
    {spawn_bad_priority, fun() -> spawn_opt(fun() -> ok end, id([{priority, foo}])) end}, {spawn_bad_size, fun() -> spawn_opt(fun() -> ok end, id([{min_heap_size, -1}])) end},
    {parents, fun() -> S = self(), P = spawn(fun() -> receive go -> ok end end), {process_info(P, parent) =:= {parent, S}, process_info(P, group_leader) =:= {group_leader, group_leader()}} end},
    {hibernate, fun() -> {P, R} = spawn_monitor(fun() -> erlang:hibernate(erlang, exit, [hib]) end), P ! x, ended(P, R) end},
    {hibernate_waiting, fun() -> S = self(), P = spawn(fun() -> put(k, v), erlang:hibernate(?MODULE, wake, [S]) end), timer(30), I = process_info(P, current_function), P ! hello, {I, all()} end},
    {hibernate_bad, fun() -> erlang:hibernate(a, b, id(c)) end},
    {many, fun() -> S = self(), [spawn(fun() -> S ! N end) || N <- lists:seq(1, 1000)], lists:sum(all()) end},
    {heap_limit, fun() -> {P, R} = spawn_opt(fun() -> grow([]) end, [monitor, {max_heap_size, #{size => 20000, kill => true, error_logger => false}}]), ended(P, R) end}
].
fate2(M, F, A) -> {P, R} = spawn_monitor(M, F, A), ended(P, R).
wake(S) -> S ! {get(k), receive M -> M end}.
grow(L) -> grow([L, 1, 2, 3 | L]).
keep(X) -> receive go -> X end.

flags() -> [
    {flag_bad, fun() -> process_flag(id(foo), bar) end}, {flag_bad_value, fun() -> process_flag(trap_exit, id(1)) end},
    {flag_priority, fun() -> [process_flag(priority, X) || X <- [low, high, max, normal]] end}, {flag_bad_priority, fun() -> process_flag(priority, id(x)) end},
    {flags, fun() -> [{K, process_flag(K, V), process_flag(K, V)} || {K, V} <- [{error_handler, my}, {min_heap_size, 1000}, {min_bin_vheap_size, 100}, {message_queue_data, off_heap}, {fullsweep_after, 3}, {save_calls, 10}, {sensitive, true}, {async_dist, true}]] end},
    {flag_heap_limit, fun() -> [lists:sort(maps:to_list(process_flag(max_heap_size, V))) || V <- [100000, #{size => 0, kill => false}, 0]] end},
    {flag_heap_limit_small, fun() -> process_flag(max_heap_size, id(10)) end},
    {group_leader, fun() -> P = idle(), S = self(), {group_leader(S, P), process_info(P, group_leader) =:= {group_leader, S}} end},
    {group_leader_self, fun() -> G = group_leader(), group_leader(self(), self()), X = group_leader() =:= self(), group_leader(G, self()), {X, group_leader() =:= G} end},
    {group_leader_bad, fun() -> group_leader(id(foo), self()) end}, {group_leader_dead, fun() -> group_leader(self(), dead()) end}
].

information() -> [
    {info_items, fun() -> [shape(process_info(self(), I)) || I <- [registered_name, initial_call, status, message_queue_len, links, dictionary, trap_exit, error_handler, priority, group_leader, total_heap_size, heap_size, stack_size, reductions,
        suspending, monitors, monitored_by, min_heap_size, min_bin_vheap_size, magic_ref, message_queue_data, binary, memory, messages, async_dist, label, parent, fullsweep_after]] end},
    {info_all, fun() -> [K || {K, _} <- process_info(self())] end}, {info_dead, fun() -> P = dead(), {process_info(P), process_info(P, links), process_info(P, [links, status])} end},
    {info_bad, fun() -> process_info(self(), id(foo)) end}, {info_bad_list, fun() -> process_info(self(), id([links, foo])) end}, {info_bad_pid, fun() -> process_info(id(foo)) end},
    {info_list, fun() -> process_info(self(), [message_queue_len, status, trap_exit, message_queue_len]) end}, {info_none, fun() -> process_info(self(), []) end},
    {info_other, fun() -> P = spawn(?MODULE, keep, [x]), P ! a, P ! b, process_info(P, [message_queue_len, messages, initial_call, current_function, dictionary]) end},
    {info_dictionary, fun() -> P = spawn(fun() -> put(a, 1), put({b}, [2]), receive go -> ok end end), until(fun() -> process_info(P, status) =:= {status, waiting} end), {process_info(P, {dictionary, a}), process_info(P, {dictionary, x}), lists:sort(element(2, process_info(P, dictionary)))} end},
    {info_links, fun() -> S = self(), P = spawn(fun() -> link(S), monitor(process, S), S ! up, receive go -> ok end end), receive up -> ok end, {process_info(P, links) =:= {links, [S]}, process_info(P, monitors) =:= {monitors, [{process, S}]}, hide(process_info(S, monitored_by))} end},
    {info_monitored_name, fun() -> P = idle(), register(name40, P), monitor(process, name40), process_info(self(), monitors) end},
    {info_running, fun() -> P = spawn(fun F() -> F() end), timer(5), {status, X} = process_info(P, status), exit(P, kill), lists:member(X, [running, runnable]) end},
    {alive_bad, fun() -> is_process_alive(id(foo)) end}, {alive, fun() -> P = idle(), {is_process_alive(P), is_process_alive(self()), exit(P, kill), is_process_alive(P)} end},
    {processes, fun() -> P = idle(), {lists:member(P, processes()), lists:member(self(), processes()), lists:member(dead(), processes())} end}
].
%% Numbers that depend on the runtime only as numbers.
shape({I, V}) when is_integer(V), V > 2, I =/= min_heap_size, I =/= min_bin_vheap_size, I =/= fullsweep_after -> {I, number};
shape({I, V}) -> {I, hide(V)};
shape(X) -> X.

timer(Ms) -> receive after Ms -> ok end.
until(F) -> case F() of true -> ok; false -> timer(2), until(F) end.
timers() -> [
    {start_timer, fun() -> R = erlang:start_timer(10, self(), hi), [case M of {timeout, R, X} -> X; O -> O end || M <- all()] end},
    {cancel, fun() -> R = erlang:send_after(10000, self(), hi), A = erlang:read_timer(R), B = erlang:cancel_timer(R), {A > 9000, B > 9000, erlang:cancel_timer(R), erlang:read_timer(R)} end},
    {timer_negative, fun() -> erlang:send_after(-1, self(), x) end}, {timer_large, fun() -> erlang:send_after(1 bsl 60, self(), x) end}, {timer_bad_time, fun() -> erlang:send_after(id(a), self(), x) end},
    {timer_bad_target, fun() -> erlang:send_after(1, id("x"), x) end}, {timer_name, fun() -> register(name50, self()), erlang:send_after(1, name50, x), all() end},
    {timer_unknown_name, fun() -> is_reference(erlang:send_after(1, nobody, x)) end}, {timer_dead, fun() -> is_reference(erlang:send_after(1, dead(), x)) end},
    {cancel_async, fun() -> R = erlang:send_after(10000, self(), hi), A = erlang:cancel_timer(R, [{async, true}]), {A, [case M of {cancel_timer, R, X} -> X > 9000; O -> O end || M <- all()]} end},
    {cancel_quiet, fun() -> R = erlang:send_after(10000, self(), hi), {erlang:cancel_timer(R, [{info, false}]), erlang:cancel_timer(R)} end},
    {cancel_async_quiet, fun() -> R = erlang:send_after(10000, self(), hi), {erlang:cancel_timer(R, [{async, true}, {info, false}]), all()} end},
    {read_async, fun() -> R = erlang:send_after(10000, self(), hi), {erlang:read_timer(R, [{async, true}]), [case M of {read_timer, R, X} -> X > 9000; O -> O end || M <- all()]} end},
    {cancel_bad, fun() -> erlang:cancel_timer(id(foo)) end}, {cancel_bad_option, fun() -> erlang:cancel_timer(make_ref(), id([foo])) end}, {cancel_other, fun() -> erlang:cancel_timer(make_ref()) end},
    {timer_order, fun() -> [erlang:send_after(T, self(), T) || T <- [40, 10, 30, 0, 20, 10]], all() end},
    {timer_absolute, fun() -> T = erlang:monotonic_time(millisecond), erlang:send_after(T + 10, self(), x, [{abs, true}]), all() end},
    {timer_past, fun() -> T = erlang:monotonic_time(millisecond), erlang:send_after(T - 1, self(), x, [{abs, true}]), all() end},
    {timer_of_dead, fun() -> S = self(), {P, M} = spawn_monitor(fun() -> erlang:send_after(20, S, from_dead) end), ended(P, M), all() end},
    {cancel_of_other, fun() -> S = self(), R = erlang:send_after(10000, S, x), spawn(fun() -> S ! {left, erlang:cancel_timer(R) > 9000} end), all() end},
    {timer_module, fun() -> timer:sleep(5), slept end}
].

receiving() -> [
    {after_zero, fun() -> self() ! a, {receive b -> b after 0 -> none end, receive a -> a after 0 -> none end} end},
    {after_time, fun() -> T = erlang:monotonic_time(millisecond), receive x -> x after 30 -> ok end, D = erlang:monotonic_time(millisecond) - T, D >= 30 andalso D < 1000 end},
    {after_infinity, fun() -> self() ! a, receive a -> a after id(infinity) -> none end end}, {after_bad, fun() -> receive x -> x after id(foo) -> none end end},
    {after_negative, fun() -> receive x -> x after id(-1) -> none end end}, {after_large, fun() -> receive x -> x after id(1 bsl 33) -> none end end},
    {after_not_restarted, fun() -> S = self(), spawn(fun() -> [begin S ! N, timer(10) end || N <- lists:seq(1, 20)] end), T = erlang:monotonic_time(millisecond), receive never -> x after 60 -> ok end, D = erlang:monotonic_time(millisecond) - T, D >= 60 andalso D < 150 end},
    {selective, fun() -> [self() ! X || X <- [a, 1, b, 2, c, 3]], L = [receive X when is_integer(X) -> X end || _ <- [1, 2, 3]], {L, all()} end},
    {selective_reference, fun() -> [self() ! N || N <- lists:seq(1, 500)], R = make_ref(), S = self(), spawn(fun() -> S ! {R, yes} end), X = receive {R, Y} -> Y end, {X, length(all())} end},
    {nested, fun() -> [self() ! X || X <- [a, b, c, d]], receive c -> receive a -> all() end end end},
    {in_catch, fun() -> self() ! a, self() ! b, try receive a -> error(x) end catch error:x -> all() end end},
    {flush_big, fun() -> [self() ! {N, lists:duplicate(20, N)} || N <- lists:seq(1, 3000)], lists:sum([N || {N, _} <- all()]) end}
].

tables() -> [
    {table, fun() -> T = ets:new(t, []), {ets:insert(T, {a, 1}), ets:insert(T, [{b, 2}, {a, 3}]), ets:lookup(T, a), ets:lookup(T, x), ets:member(T, b), ets:delete(T, b), ets:member(T, b), ets:delete(T), try ets:lookup(T, a) catch C:E -> {C, E} end} end},
    {table_bag, fun() -> T = ets:new(t, [bag]), ets:insert(T, [{a, 1}, {a, 2}, {a, 1}, {a, 1.0}]), {ets:lookup(T, a), ets:delete_object(T, {a, 1}), ets:lookup(T, a)} end},
    {table_duplicate_bag, fun() -> T = ets:new(t, [duplicate_bag]), ets:insert(T, [{a, 1}, {a, 2}, {a, 1}]), {ets:lookup(T, a), ets:delete_object(T, {a, 1}), ets:lookup(T, a)} end},
    {table_ordered, fun() -> T = ets:new(t, [ordered_set]), ets:insert(T, [{1, a}, {1.0, b}, {2, c}]), {ets:lookup(T, 1), ets:lookup(T, 2.0)} end},
    {table_set_numbers, fun() -> T = ets:new(t, [set]), ets:insert(T, [{1, a}, {1.0, b}]), {ets:lookup(T, 1), ets:lookup(T, 1.0)} end},
    {table_named, fun() -> T = ets:new(table1, [named_table, public]), {T, ets:insert(table1, {x}), is_reference(ets:whereis(table1)), ets:whereis(table2), try ets:new(table1, [named_table]) catch C:E -> {C, E} end} end},
    {table_protected, fun() -> T = ets:new(t, []), ets:insert(T, {a, 1}), S = self(), spawn(fun() -> S ! {ets:lookup(T, a), try ets:insert(T, {b, 1}) catch C:E -> {C, E} end} end), all() end},
    {table_private, fun() -> T = ets:new(t, [private]), ets:insert(T, {a, 1}), S = self(), spawn(fun() -> S ! try ets:lookup(T, a) catch C:E -> {C, E} end end), all() end},
    {table_owner_dies, fun() -> S = self(), {P, M} = spawn_monitor(fun() -> S ! ets:new(t, [public]) end), T = receive X when is_reference(X) -> X end, ended(P, M), ets:lookup(T, a) end},
    {table_heir, fun() -> S = self(), P = spawn(fun() -> T = ets:new(t, [{heir, S, data}]), ets:insert(T, {a, 1}) end), receive {'ETS-TRANSFER', T, P, D} -> {D, ets:lookup(T, a), ets:insert(T, {b, 2})} end end},
    {table_counter, fun() -> T = ets:new(t, []), ets:insert(T, {a, 1, 5}), {ets:update_counter(T, a, 2), ets:update_counter(T, a, {3, -10, 0, 7}), ets:update_counter(T, a, [{2, 1}, {3, 1}]), ets:update_counter(T, b, 5, {b, 0}), ets:lookup(T, a),
        [try ets:update_counter(T, K, U) catch C:E -> {C, E} end || {K, U} <- [{x, 1}, {a, {1, 1}}, {a, {9, 1}}, {a, foo}]]} end},
    {table_element, fun() -> T = ets:new(t, []), ets:insert(T, {a, 1, 5}), {ets:update_element(T, a, {2, x}), ets:update_element(T, a, [{2, y}, {3, z}]), ets:update_element(T, b, {2, x}), ets:lookup_element(T, a, 3), ets:lookup_element(T, b, 3, default),
        [try F() catch C:E -> {C, E} end || F <- [fun() -> ets:lookup_element(T, b, 3) end, fun() -> ets:lookup_element(T, a, 4) end, fun() -> ets:update_element(T, a, {1, k}) end]]} end},
    {table_new_take, fun() -> T = ets:new(t, []), {ets:insert_new(T, {a, 1}), ets:insert_new(T, {a, 2}), ets:insert_new(T, [{b, 1}, {a, 2}]), ets:member(T, b), ets:take(T, a), ets:take(T, a)} end},
    {table_bad, fun() -> [try F() catch C:E -> {C, E} end || F <- [fun() -> ets:new("t", []) end, fun() -> ets:new(t, [foo]) end, fun() -> ets:insert(ets:new(t, []), a) end, fun() -> ets:insert(ets:new(t, [{keypos, 2}]), {a}) end, fun() -> ets:lookup(nothing, a) end]] end},
    {table_many, fun() -> T = ets:new(t, []), [ets:insert(T, {N, N * N}) || N <- lists:seq(1, 5000)], [ets:delete(T, N) || N <- lists:seq(1, 5000, 3)], lists:sum([V || N <- lists:seq(1, 5000), {_, V} <- ets:lookup(T, N)]) end},
    {persistent, fun() -> persistent_term:put({k, 1}, [v]), persistent_term:put({k, 1}, [w]), {persistent_term:get({k, 1}), persistent_term:get({k, 2}, none), persistent_term:erase({k, 1}), persistent_term:erase({k, 1}), persistent_term:get({k, 1})} end}
].

terms() -> [
    {node, fun() -> {node(make_ref()), node(self()), node(), nodes(), nodes([this, visible]), nodes(this, #{node_type => true, connection_id => true}), nodes(visible, #{}), is_alive()} end}, {node_bad, fun() -> node(id(foo)) end},
    {pid_text, fun() -> pid_to_list(list_to_pid("<0.1.2>")) end}, {pid_text_bad, fun() -> list_to_pid("<0.1.x>") end}, {pid_text_far, fun() -> list_to_pid(id("<9.1.2>")) end},
    {pid_external, fun() -> S = self(), binary_to_term(term_to_binary({S, [S]})) =:= {S, [S]} end}, {reference_external, fun() -> R = make_ref(), binary_to_term(term_to_binary(R)) =:= R end},
    {pids_ordered, fun() -> A = idle(), B = idle(), {A =:= A, A == B, (A < B) =:= (B > A), (A < B) =/= (A > B)} end}, {kinds_ordered, fun() -> [hide(X) || X <- lists:sort([self(), make_ref(), 1, a, {}, fun lists:map/2, [], <<>>, #{}, 1.0])] end},
    {reference_grows, fun() -> A = make_ref(), B = make_ref(), A < B end},
    {fun_sent, fun() -> S = self(), K = 7, P = spawn(fun() -> receive F -> S ! F(3) end end), P ! fun(X) -> X * K end, all() end},
    {fun_far, fun() -> F = far(nosuch, 7, 3, [x]), {is_function(F, 1), is_function(F, 2), F =:= far(nosuch, 7, 3, [x]), F =:= far(nosuch, 8, 3, [x]), F =:= far(nosuch, 7, 3, [y]), erlang:fun_info(F, name), erlang:fun_info(F, env), erlang:fun_info(F, new_index), erlang:fun_info(F, index)} end},
    {fun_far_called, fun() -> F = far(nosuch, 7, 3, []), F(1) end}, {fun_far_called_loaded, fun() -> F = far(lists, 7, 3, []), try F(1) catch error:{badfun, F} -> badfun end end}, {fun_far_arity, fun() -> F = far(nosuch, 7, 3, []), try F(1, 2) catch error:{badarity, {F, A}} -> A end end}
].
far(M, Digest, Index, Free) ->
    Name = atom_to_binary(M),
    B = <<1, Digest:128, Index:32, (length(Free)):32, 119, (byte_size(Name)), Name/binary, 97, 4, 97, 5, 88, 119, 13, "nonode@nohost", 0:96, (<< <<(external(X))/binary>> || X <- Free >>)/binary>>,
    binary_to_term(<<131, 112, (byte_size(B) + 4):32, B/binary>>).
external(X) -> <<131, B/binary>> = term_to_binary(X), B.

modules() -> [
    {ensure_loaded, fun() -> {code:ensure_loaded(string), code:ensure_loaded(nosuchmodule), code:is_loaded(nosuchmodule)} end},
    {undefined, fun() -> try (id(nosuchmodule)):f(1) catch C:E:T -> {C, E, hd(T)} end end}, {undefined_function, fun() -> try (id(string)):nosuch(1) catch C:E:T -> {C, E, hd(T)} end end},
    {load_bad, fun() -> code:load_binary(junk, "junk", <<"no module">>) end},
    {load, fun() -> {made(plain1), code:is_loaded(plain1), plain1:f(), plain1:g()} end},
    {load_newer, fun() -> made(plain2), F = fun plain2:f/0, A = F(), made(plain3), {A, F(), plain2:f()} end},
    {load_wrong_name, fun() -> code:load_binary(foo, "", element(2, made:get(plain4))) end},
    {on_load, fun() -> {made(ready), ready:f()} end},
    {on_load_refuses, fun() -> {made(refuses), code:is_loaded(refuses), try refuses:f() catch C:E -> {C, E} end} end},
    {on_load_crashes, fun() -> {made(crashes), code:is_loaded(crashes)} end},
    {on_load_slow, fun() -> S = self(), spawn(fun() -> S ! {loader, code:ensure_loaded(slow)} end), timer(20), spawn(fun() -> S ! {caller, try slow:f() catch _:E -> E end} end), lists:sort([receive M -> M after 3000 -> late end || _ <- [1, 2]]) end},
    {on_load_keeps_old, fun() -> made(old), {made(bad_update), old:f()} end},
    {environment, fun() -> {os:getenv("NO_SUCH_VARIABLE"), os:putenv("SOME_VARIABLE", "é"), os:getenv("SOME_VARIABLE"), os:unsetenv("SOME_VARIABLE"), os:getenv("SOME_VARIABLE", "x"), try os:putenv("A=B", "c") catch C:E -> {C, E} end} end},
    {socket, fun() -> {ok, S} = socket:open(inet, stream, tcp), {socket:close(S), socket:close(S), socket:open(inet, stream, udp), socket:open(foo, stream, tcp), socket:open(inet, foo, tcp), socket:open(inet, stream, foo)} end}
].
made(Which) -> {Name, B} = made:get(Which), code:load_binary(Name, atom_to_list(Name), B).

%% The compiler is not a part of what is compared, so OTP makes the modules that `modules/0` loads beforehand: this
%% writes the module `made`, which has them as constants, and one that is to be found by its name.
prepare() ->
    Ok = {atom, 1, ok},
    Modules = [{plain1, plain1, [], 42}, {plain2, plain2, [], 1}, {plain3, plain2, [], 2}, {plain4, plain4, [], 1}, {ready, ready, Ok, 4}, {refuses, refuses, {atom, 1, no}, 5},
        {crashes, crashes, {call, 1, {remote, 1, {atom, 1, erlang}, {atom, 1, error}}, [{atom, 1, oh}]}, 6}, {slow, slow, {'receive', 1, [], {integer, 1, 60}, [Ok]}, 7},
        {old, old, [], 1}, {bad_update, old, {atom, 1, no}, 2}],
    Function = fun(Name, Body) -> {function, 1, Name, 0, [{clause, 1, [], [], [Body]}]} end,
    Compiled = [begin
        First = [{attribute, 1, on_load, {start, 0}} || OnLoad =/= []], Last = [Function(start, OnLoad) || OnLoad =/= []],
        {ok, Name, B} = compile:forms([{attribute, 1, module, Name}, {attribute, 1, export, [{f, 0}, {g, 0}]}] ++ First ++ [Function(f, {integer, 1, N}), Function(g, {call, 1, {atom, 1, f}, []})] ++ Last),
        {Key, Name, B} end || {Key, Name, OnLoad, N} <- Modules],
    [file:write_file("slow.beam", B) || {slow, _, B} <- Compiled],
    Clauses = [{clause, 1, [{atom, 1, Key}], [], [erl_parse:abstract({Name, B})]} || {Key, Name, B} <- Compiled],
    {ok, made, All} = compile:forms([{attribute, 1, module, made}, {attribute, 1, export, [{get, 1}]}, {function, 1, get, 1, Clauses}]),
    file:write_file("made.beam", All).

%% Messages that go before others: OTP 28 and later.
urgent() ->
    Bad = fun(F) -> try F() catch C:E -> {C, E} end end,
    [
    {urgent_send, fun() -> A = alias([priority]), self() ! 1, self() ! 2, S = [erlang:send(A, {x, N}, [priority]) || N <- [1, 2]], A ! 3, erlang:send(A, 4, []), {S, all()} end},
    {urgent_to_plain_alias, fun() -> A = alias(), self() ! 1, {erlang:send(A, x, [priority]), all()} end},
    {urgent_to_pid, fun() -> self() ! 1, {Bad(fun() -> erlang:send(self(), x, [priority]) end), all()} end},
    {urgent_to_name, fun() -> register(urgent1, self()), self() ! 1, {Bad(fun() -> erlang:send(urgent1, x, [priority]) end), Bad(fun() -> erlang:send({urgent1, node()}, y, [priority]) end), all()} end},
    {urgent_after_unalias, fun() -> A = alias([priority]), unalias(A), {erlang:send(A, x, [priority]), all()} end},
    {urgent_reply, fun() -> A = alias([reply, priority]), self() ! 1, erlang:send(A, x, [priority]), erlang:send(A, y, [priority]), all() end},
    {urgent_from_other, fun() -> A = alias([priority]), self() ! 1, P = spawn(fun() -> A ! 2, erlang:send(A, x, [priority]), erlang:send(A, y, [priority]) end), dead_of(P), all() end},
    {urgent_while_looking, fun() -> S = self(), A = alias([priority]), [S ! N || N <- lists:seq(1, 20)], spawn(fun() -> timer(20), erlang:send(A, {x, 1}, [priority]) end), X = receive {x, N} -> N end, {X, length(all())} end},
    {urgent_while_calling, fun() -> A = alias([priority]), self() ! 1, R = make_ref(), spawn(fun() -> timer(20), erlang:send(A, {R, answer}, [priority]) end), X = receive {R, Y} -> Y after 2000 -> none end, {X, all()} end},
    {urgent_before_marked, fun() -> A = alias([priority]), self() ! 1, P = idle(), R = monitor(process, P), erlang:send(A, {R, answer}, [priority]), X = receive {R, Y} -> Y after 100 -> none end, {X, all()} end},
    {urgent_monitor, fun() -> P = idle(), R = monitor(process, P, [priority]), self() ! 1, self() ! 2, P ! go, timer(50), seen(P, R) end},
    {urgent_monitor_alias, fun() -> P = idle(), R = monitor(process, P, [priority, {alias, reply_demonitor}]), self() ! 1, erlang:send(R, x, [priority]), P ! go, timer(20), seen(P, R) end},
    {urgent_link, fun() -> trap(), P = idle(), X = link(P, [priority]), self() ! 1, self() ! 2, P ! go, timer(50), {X, seen(P, x)} end},
    {urgent_link_again, fun() -> trap(), P = idle(), link(P), link(P, [priority]), self() ! 1, P ! go, timer(50), seen(P, x) end},
    {urgent_link_undone, fun() -> trap(), P = idle(), link(P, [priority]), link(P), self() ! 1, P ! go, timer(50), seen(P, x) end},
    {urgent_link_plain, fun() -> trap(), P = idle(), X = link(P, []), self() ! 1, P ! go, timer(50), {X, seen(P, x)} end},
    {urgent_link_twice, fun() -> trap(), P = idle(), link(P, [priority]), unlink(P), link(P), self() ! 1, P ! go, timer(50), seen(P, x) end},
    {urgent_spawn, fun() -> trap(), {P, R} = spawn_opt(fun() -> receive go -> ok end end, [{link, [priority]}, {monitor, [priority]}]), self() ! 1, P ! go, timer(50), seen(P, R) end},
    {urgent_exit, fun() -> trap(), A = alias([priority]), self() ! 1, X = exit(A, foo, [priority]), {X, seen(self(), x)} end},
    {urgent_exit_plain, fun() -> trap(), A = alias([priority]), self() ! 1, X = [exit(A, foo, []), exit(self(), bar, []), exit(self(), baz, [priority])], timer(20), {X, seen(self(), x)} end},
    {urgent_exit_alias, fun() -> trap(), A = alias(), X = exit(A, foo), timer(20), unalias(A), Y = exit(A, foo), {X, Y, seen(self(), x)} end},
    {urgent_exit_kills, fun() -> A = alias([priority]), self() ! 1, exit(A, foo, [priority]), all() end},
    {urgent_exit_other, fun() -> S = self(), P = spawn(fun() -> S ! alias([priority]), receive x -> ok end end), A = receive X -> X end, R = monitor(process, P), {exit(A, foo, [priority]), ended(P, R)} end},
    {urgent_info, fun() -> A = alias([priority]), self() ! 1, self() ! 2, erlang:send(A, x, [priority]), {process_info(self(), messages), process_info(self(), message_queue_len), receive 1 -> ok end, erlang:send(A, y, [priority]), all()} end},
    {urgent_taken_apart, fun() -> A = alias([priority]), self() ! 1, [erlang:send(A, {x, N}, [priority]) || N <- [1, 2, 3]], receive {x, 2} -> ok end, self() ! 2, erlang:send(A, {x, 4}, [priority]), receive nothing -> ok after 5 -> ok end, all() end},
    {urgent_exit_reply, fun() -> trap(), A = alias([reply, priority]), self() ! 1, exit(A, foo, [priority]), erlang:send(A, x, [priority]), erlang:send(A, y, [priority]), timer(20), seen(self(), x) end},
    {urgent_known, fun() -> I = fun() -> element(2, process_info(self(), priority_messages)) end, X0 = I(), A = alias([priority]), X1 = I(), unalias(A), X2 = I(), P = idle(), R = monitor(process, P, [priority]), X3 = I(), demonitor(R), X4 = I(), link(P, [priority]), X5 = I(), link(P), X6 = I(), link(P, [priority]), unlink(P), {X0, X1, X2, X3, X4, X5, X6, I()} end},
    {urgent_many, fun() -> A = alias([priority]), [begin self() ! {o, N}, erlang:send(A, {u, N}, [priority]) end || N <- lists:seq(1, 300)], [receive {u, N} -> ok end || N <- lists:seq(1, 300, 3)], L = all(), {length(L), lists:sublist(L, 5), lists:nthtail(length(L) - 3, L), L =:= [{u, N} || N <- lists:seq(1, 300), N rem 3 =/= 1] ++ [{o, N} || N <- lists:seq(1, 300)]} end},
    {urgent_bad, fun() -> P = idle(), A = alias([priority]), [Bad(F) || F <- [fun() -> erlang:send(A, x, [foo]) end, fun() -> link(P, [foo]) end, fun() -> link(P, priority) end, fun() -> exit(P, x, [foo]) end, fun() -> exit(foo, x, []) end, fun() -> exit(foo, x) end,
        fun() -> monitor(process, P, [foo]) end, fun() -> alias([foo]) end, fun() -> link(foo, [priority]) end]] end}
    ].
dead_of(P) -> R = monitor(process, P), receive {'DOWN', R, _, _, _} -> ok end.

%% Starting without waiting for it.
requests() ->
    Bad = fun(F) -> try F() catch C:E -> {C, E} end end, Said = fun(R) -> [case M of {T, R, ok, P} -> {T, ok, is_pid(P)}; {T, R, X, Y} -> {T, X, Y}; _ -> hide(M) end || M <- all()] end,
    [
    {request, fun() -> R = spawn_request(fun() -> ok end), {is_reference(R), Said(R)} end},
    {request_function, fun() -> S = self(), R = spawn_request(erlang, send, [S, hello]), Said(R) end},
    {request_monitor, fun() -> R = spawn_request(fun() -> exit(bye) end, [monitor]), Said(R) end},
    {request_link, fun() -> trap(), R = spawn_request(fun() -> exit(bye) end, [link, {reply_tag, tag}]), Said(R) end},
    {request_silent, fun() -> R = spawn_request(fun() -> exit(bye) end, [{reply, no}, monitor]), Said(R) end},
    {request_only_errors, fun() -> R = spawn_request(fun() -> ok end, [{reply, error_only}]), Said(R) end},
    {request_only_success, fun() -> R = spawn_request(fun() -> ok end, [{reply, success_only}]), Said(R) end},
    {request_bad_option, fun() -> R = spawn_request(fun() -> ok end, [foo]), {is_reference(R), Said(R)} end},
    {request_bad_option_silent, fun() -> R = spawn_request(fun() -> ok end, [foo, {reply, success_only}]), {is_reference(R), Said(R)} end},
    {request_bad_options, fun() -> [Bad(F) || F <- [fun() -> Said(spawn_request(fun() -> ok end, [link | monitor])) end, fun() -> Said(spawn_request(fun() -> ok end, foo)) end, fun() -> spawn_request(foo, []) end, fun() -> spawn_request(1, f, []) end, fun() -> spawn_request(m, f, [a | b], []) end,
        fun() -> Said(spawn_request(fun() -> ok end, [{reply, foo}])) end, fun() -> Said(spawn_request(fun() -> ok end, [{priority, foo}])) end]] end},
    {request_options, fun() -> [Said(spawn_request(fun() -> ok end, O)) || O <- [[foo, {reply_tag, a}], [{reply_tag, a}, foo], [foo, {reply, no}], [{reply, no}, foo], [{reply, foo}, {reply, no}], [foo, bar, {reply, no}, {reply, yes}], [{reply, error_only}, foo], [{reply_tag, a}, {reply_tag, b}]]] end},
    {request_abandoned, fun() -> R = spawn_request(fun() -> receive after 20 -> ok end end, [monitor]), X = spawn_request_abandon(R), {is_boolean(X), Bad(fun() -> spawn_request_abandon(foo) end), spawn_request_abandon(make_ref())} end},
    {request_far, fun() -> R = spawn_request('nowhere@nohost', erlang, self, []), Said(R) end},
    {request_far_silent, fun() -> R = spawn_request('nowhere@nohost', erlang, self, [], [{reply, no}]), Said(R) end},
    {request_monitor_options, fun() -> R = spawn_request(fun() -> exit(bye) end, [{monitor, [{tag, gone}]}]), Said(R) end},
    %% The process that ends in its place logs that first, which needs all of kernel.
    {spawn_far, fun() -> trap(), P = spawn_link('nowhere@nohost', erlang, self, []), {node(P), [exit || {exit, _} <- seen(P, x)]} end}
    ].

suspending() ->
    Bad = fun(F) -> try F() catch C:E -> {C, E} end end, Status = fun(P) -> process_info(P, status) end,
    [
    {suspend, fun() -> S = self(), P = spawn(fun() -> receive go -> S ! gone end end), X = erlang:suspend_process(P), A = Status(P), P ! go, B = all(), Y = erlang:resume_process(P), {X, A, B, Y, all()} end},
    {suspend_twice, fun() -> S = self(), P = spawn(fun() -> receive go -> S ! gone end end), X = [erlang:suspend_process(P), erlang:suspend_process(P)], P ! go, erlang:resume_process(P), A = all(), erlang:resume_process(P), {X, A, all()} end},
    {suspend_unless, fun() -> P = idle(), {[erlang:suspend_process(P, [unless_suspending]) || _ <- [1, 2]], erlang:resume_process(P), Bad(fun() -> erlang:resume_process(P) end)} end},
    {suspend_two, fun() -> S = self(), P = idle(), erlang:suspend_process(P), Q = spawn(fun() -> erlang:suspend_process(P), S ! done, receive go -> ok end end), receive done -> ok end, erlang:resume_process(P), A = Status(P), Q ! go, dead_of(Q), timer(10), {A, Status(P)} end},
    {suspend_dead, fun() -> P = dead(), [Bad(fun() -> erlang:suspend_process(P) end), Bad(fun() -> erlang:resume_process(P) end)] end},
    {suspend_bad, fun() -> P = idle(), [Bad(F) || F <- [fun() -> erlang:suspend_process(self()) end, fun() -> erlang:suspend_process(foo) end, fun() -> erlang:suspend_process(P, [foo]) end, fun() -> erlang:resume_process(P) end, fun() -> erlang:resume_process(foo) end, fun() -> erlang:suspend_process(P, foo) end]] end},
    {suspend_later, fun() -> P = idle(), X = erlang:suspend_process(P, [asynchronous]), timer(10), {X, Status(P)} end},
    {suspend_told, fun() -> P = idle(), X = erlang:suspend_process(P, [{asynchronous, tag}]), {X, all()} end},
    {suspend_dies, fun() -> P = idle(), R = monitor(process, P), erlang:suspend_process(P), exit(P, foo), ended(P, R) end},
    {suspend_killed, fun() -> P = idle(), R = monitor(process, P), erlang:suspend_process(P), exit(P, kill), ended(P, R) end},
    {suspend_asked, fun() -> P = idle(), erlang:suspend_process(P), P ! 1, timer(5), {process_info(P, message_queue_len), is_process_alive(P), process_info(P, messages)} end},
    {suspend_info, fun() -> P = idle(), erlang:suspend_process(P), erlang:suspend_process(P), {suspending, L} = process_info(self(), suspending), [{X, A, B} || {Q, A, B} <- L, X <- [Q =:= P]] end},
    {suspend_registers, fun() -> P = idle(), erlang:suspend_process(P), {register(suspended1, P), whereis(suspended1) =:= P} end},
    {suspend_options, fun() -> P = idle(), [{Bad(F), all()} || F <- [fun() -> erlang:suspend_process(P, [{asynchronous, tag}, asynchronous]) end, fun() -> erlang:suspend_process(P, [unless_suspending, {asynchronous, tag2}]) end, fun() -> erlang:suspend_process(dead(), [{asynchronous, tag}]) end, fun() -> erlang:suspend_process(dead(), [asynchronous]) end]] end},
    {suspend_ended, fun() -> P = idle(), erlang:suspend_process(P), exit(P, kill), until(fun() -> process_info(self(), suspending) =:= {suspending, []} end), {process_info(self(), suspending), Bad(fun() -> erlang:resume_process(P) end), all()} end},
    {suspend_while_busy, fun() -> P = spawn(fun Loop() -> put(n, case get(n) of undefined -> 1; N -> N + 1 end), Loop() end), erlang:suspend_process(P), N = fun() -> process_info(P, dictionary) end, A = N(), timer(20), B = N(), erlang:resume_process(P), timer(20), C = N(), exit(P, kill), {A =:= B, A =:= C} end},
    {suspend_timer, fun() -> S = self(), P = spawn(fun() -> receive never -> ok after 10 -> S ! awake end end), erlang:suspend_process(P), A = all(), erlang:resume_process(P), {A, all()} end},
    {iterate, fun() -> P = idle(), Walk = fun Walk(I) -> case erlang:processes_next(I) of none -> []; {Q, J} -> [Q | Walk(J)] end end, All = Walk(erlang:processes_iterator()), {lists:member(P, All), lists:member(self(), All), length(All) =:= length(lists:usort(All)), Bad(fun() -> erlang:processes_next(foo) end)} end},
    {keys_of, fun() -> put(a, 1), put(b, 2), put(c, 1), {lists:sort(get_keys(1)), get_keys(3), lists:sort(get_keys())} end},
    {bump, fun() -> {_, A} = process_info(self(), reductions), X = erlang:bump_reductions(3000), {_, B} = process_info(self(), reductions), {X, B - A >= 3000, Bad(fun() -> erlang:bump_reductions(0) end), Bad(fun() -> erlang:bump_reductions(foo) end)} end},
    {flag_of_other, fun() -> P = idle(), {process_flag(P, save_calls, 5), process_flag(P, save_calls, 0), Bad(fun() -> process_flag(P, trap_exit, true) end), Bad(fun() -> process_flag(dead(), save_calls, 5) end)} end},
    {system_process, fun() -> {erts_internal:is_system_process(self()), Bad(fun() -> erts_internal:is_system_process(foo) end)} end},
    {collect_other, fun() -> P = idle(), {garbage_collect(P), garbage_collect(P, []), garbage_collect(P, [{type, minor}]), garbage_collect(dead()), Bad(fun() -> garbage_collect(P, [foo]) end), garbage_collect(self(), [{async, here}]), all()} end}
    ].

%% ---- groups

-define(GROUPS, 60).
-define(STEPS, 60).
-define(MEMBERS, 5).

%% Each group has a leader that tells its members what to do, one step after the other, and waits after each until the
%% signals it caused have arrived. What the members have seen in the end depends on nothing but the steps.
random() ->
    quiet(),
    Groups = [ask(fun() -> group(Seed) end) || Seed <- lists:seq(1, ?GROUPS)],
    [erlang:display({N, answer(G)}) || {N, G} <- lists:zip(lists:seq(1, ?GROUPS), Groups)],
    ok.

group(Seed) ->
    Members = maps:from_list([{I, spawn(fun member/0)} || I <- lists:seq(1, ?MEMBERS)]),
    Names = maps:from_list([{P, I} || {I, P} <- maps:to_list(Members)]),
    {Said, _, After, Known} = steps(?STEPS, Seed * 7919, Members, Names, []),
    {lists:reverse(Said), [{I, end_of(maps:get(I, After), Known)} || I <- lists:seq(1, ?MEMBERS)]}.

steps(0, S, Members, Names, Said) -> {Said, S, Members, Names};
steps(N, S0, Members, Names, Said) ->
    {A, S1} = pick(?MEMBERS, S0), {B, S2} = pick(?MEMBERS, S1), {What, S3} = pick(24, S2), {K, S4} = pick(4, S3),
    P = maps:get(A, Members), Q = maps:get(B, Members),
    case is_process_alive(P) of
        false ->
            New = spawn(fun member/0),
            steps(N - 1, S4, Members#{A := New}, Names#{New => {A, N}}, [{A, reborn} | Said]);
        true ->
            {Name, F} = step(What, Q, K),
            Answer = tell(P, F),
            %% Only now, because whoever is linked to the old one may end with it before it can answer.
            {Members1, Names1} = case Answer of {born, New} -> exit(Q, kill), {Members#{B := New}, Names#{New => {B, N}}}; _ -> {Members, Names} end,
            settle(maps:values(Members1)),
            steps(N - 1, S4, Members1, Names1, [{A, Name, B, named(Answer, Names1)} | Said])
    end.

pick(Most, S) -> Next = (S * 1103515245 + 12345) band 16#7fffffff, {(Next bsr 8) rem Most + 1, Next}.
%% Whoever answers has taken in all that was sent to it before. That can make it end, which others hear of, so it takes as
%% many rounds as there are members. The moment in between is for those that are just ending.
settle(Members) -> [begin [is_process_alive(P) || P <- Members], timer(1) end || _ <- Members], ok.

tell(P, F) ->
    R = monitor(process, P), P ! {do, self(), R, F},
    receive {R, X} -> demonitor(R, [flush]), X; {'DOWN', R, _, _, W} -> {gone, W} end.

member() ->
    receive {do, From, R, F} -> X = try F() catch C:E -> {C, E} end, From ! {R, X} end,
    member().

%% References by the order in which a member got them.
noted(R) -> L = case get(refs) of undefined -> []; X -> X end, put(refs, L ++ [R]), length(L) + 1.
note(K) -> case get(refs) of undefined -> make_ref(); L when length(L) >= K -> lists:nth(length(L) - K + 1, L); _ -> make_ref() end.

step(1, Q, _) -> {link, fun() -> link(Q) end};
step(2, Q, _) -> {link, fun() -> link(Q) end};
step(3, Q, _) -> {link, fun() -> link(Q) end};
step(4, Q, _) -> {unlink, fun() -> unlink(Q) end};
step(5, Q, _) -> {monitor, fun() -> noted(monitor(process, Q)) end};
step(6, Q, _) -> {monitor, fun() -> noted(monitor(process, Q)) end};
step(7, Q, K) -> {monitor_alias, fun() -> noted(monitor(process, Q, [{alias, lists:nth(min(K, 3), [explicit_unalias, demonitor, reply_demonitor])}])) end};
step(8, _, K) -> {demonitor, fun() -> demonitor(note(K), [info]) end};
step(9, _, K) -> {demonitor_flush, fun() -> demonitor(note(K), [flush, info]) end};
step(10, _, K) -> {trap, fun() -> process_flag(trap_exit, K > 1) end};
step(11, _, _) -> {trap, fun() -> process_flag(trap_exit, true) end};
step(12, Q, K) -> {exit, fun() -> exit(Q, lists:nth(K, [normal, foo, {bar, 1}, kill])) end};
step(13, Q, _) -> {exit, fun() -> exit(Q, baz) end};
step(14, _, K) -> {die, fun() -> put(end_with, K), die(K) end};
step(15, _, _) -> {spawn_link, fun() -> {born, spawn_link(fun member/0)} end};
step(16, _, _) -> {spawn_monitor, fun() -> {P, R} = spawn_monitor(fun member/0), noted(R), {born, P} end};
step(17, Q, K) -> {send, fun() -> Q ! {hello, K}, ok end};
step(18, Q, K) -> {send_alias, fun() -> R = note(K), Q ! {alias, R}, R ! {to_myself, K}, ok end};
step(19, _, _) -> {reply, fun() -> receive {alias, R} -> R ! {reply, x}, ok after 0 -> none end end};
step(20, _, K) -> {unalias, fun() -> unalias(note(K)) end};
step(21, _, _) -> {links, fun() -> {links, L} = process_info(self(), links), {set, L} end};
step(22, Q, _) -> {links_of, fun() -> case process_info(Q, links) of undefined -> dead; {_, L} -> {set, L} end end};
step(23, Q, _) -> {counts, fun() -> case process_info(Q, [monitors, monitored_by, trap_exit]) of undefined -> dead; [{_, A}, {_, B}, T] -> {set, [P || {process, P} <- A], length(B), T} end end};
step(24, _, _) -> {take, fun() -> receive {'EXIT', P, W} -> {P, W}; {'DOWN', _, _, P, W} -> {P, W} after 0 -> none end end}.

%% Not from within a `try`.
die(1) -> spawn_exit(normal);
die(2) -> spawn_exit(oops);
die(3) -> spawn_exit(shutdown);
die(4) -> spawn_exit(kill).
%% The member ends by a signal to itself, which `try` does not catch, or by `exit/1` in the only place that is left.
spawn_exit(normal) -> trapped;
spawn_exit(Why) -> exit(self(), Why), sent.

%% What a member has seen. Messages of different senders may arrive in any order.
end_of(P, Names) ->
    case tell(P, fun() -> {links, L} = process_info(self(), links), {set, L, lists:sort([(case M of {'DOWN', R, T, Q, W} -> {'DOWN', number(R), T, Q, W}; {alias, _} -> alias; _ -> M end) || M <- all()])} end) of
        {gone, W} -> {dead, W};
        X -> named(X, Names)
    end.
number(R) -> number(R, get(refs), 1).
number(R, [R | _], N) -> N;
number(R, [_ | T], N) -> number(R, T, N + 1);
number(_, _, _) -> unknown.

named({set, L}, Names) -> lists:sort(named(L, Names));
named({set, L, X}, Names) -> {lists:sort(named(L, Names)), lists:sort(named(X, Names))};
named({set, L, A, B}, Names) -> {lists:sort(named(L, Names)), A, B};
named(P, Names) when is_pid(P) -> case Names of #{P := I} -> I; _ -> somebody end;
named([H | T], Names) -> [named(H, Names) | named(T, Names)];
named(T, Names) when is_tuple(T) -> list_to_tuple(named(tuple_to_list(T), Names));
named(X, _) -> hide(X).

%% ---- binaries

-define(SHELVES, 60).
-define(TURNS, 150).
-define(PLACES, 6).

%% Each shelf has a few binaries of up to some thousand bytes, and at each turn something happens to one of them: it grows,
%% is cut, goes to another process and comes back, or lies in a table, a timer or a reason for a while. The answer has a
%% sum of every binary there has been.
binaries() ->
    quiet(),
    Shelves = [ask(fun() -> shelf(Seed) end) || Seed <- lists:seq(1, ?SHELVES)],
    [erlang:display({N, answer(S)}) || {N, S} <- lists:zip(lists:seq(1, ?SHELVES), Shelves)],
    ok.

shelf(Seed) ->
    Table = ets:new(table, []), Mirror = spawn(fun() -> mirror(<<>>) end),
    Said = turns(?TURNS, Seed * 7919, #{table => Table, mirror => Mirror}, maps:from_list([{I, <<I>>} || I <- lists:seq(1, ?PLACES)]), []),
    Mirror ! stop, ets:delete(Table),
    lists:reverse(Said).

%% It keeps the last binary, and what it answers is made of that and the new one.
mirror(Last) ->
    receive
        {From, B} -> From ! {self(), <<B/binary, 1, Last/binary>>, B}, mirror(B);
        stop -> ok
    end.

turns(0, _, _, _, Said) -> Said;
turns(N, S0, With, Shelf, Said) ->
    {What, S1} = pick(26, S0), {I, S2} = pick(?PLACES, S1), {J, S3} = pick(?PLACES, S2), {K, S4} = pick(700, S3),
    New = turn(What, maps:get(I, Shelf), maps:get(J, Shelf), K, I, With),
    Short = if byte_size(New) > 5000 -> binary:part(New, byte_size(New) - 900, 700); true -> New end,
    turns(N - 1, S4, With, Shelf#{I := Short}, [{What, byte_size(New), erlang:crc32(New)} | Said]).

turn(1, _, _, K, _, _) -> binary:copy(<<K:16, 7>>, K);
turn(2, _, _, K, _, _) -> list_to_binary(lists:duplicate(K, K rem 256));
turn(3, B, C, _, _, _) -> <<B/binary, C/binary>>;
turn(4, B, _, K, _, _) -> <<B/binary, K:32>>;
turn(5, B, _, K, _, _) -> X = <<B/binary, K:16>>, Y = <<B/binary, 9:16>>, Z = <<X/binary, 1>>, <<Z/binary, Y/binary, X/binary>>;
turn(6, B, _, K, _, _) -> grow(B, K);
turn(7, B, _, K, _, _) -> binary:part(B, 0, min(K, byte_size(B)));
turn(8, B, _, K, _, _) -> From = min(K, byte_size(B)), binary:part(B, From, byte_size(B) - From);
turn(9, B, _, K, _, _) when byte_size(B) > 0 -> <<_:3, R/bitstring>> = B, <<R/bitstring, K:3>>;
turn(10, B, _, K, _, _) when byte_size(B) > 0 -> <<F:5, R/bitstring>> = B, S = self(), P = spawn(fun() -> receive X -> S ! {self(), <<X/bitstring, F:5>>} end end), P ! R, receive {P, Y} -> <<Y/binary, K>> end;
turn(11, B, _, _, _, #{mirror := M}) -> M ! {self(), B}, receive {M, X, B} -> X end;
turn(12, B, C, _, _, #{mirror := M}) -> M ! {self(), B}, M ! {self(), C}, X = <<B/binary, 3>>, receive {M, Y, B} -> receive {M, Z, C} -> <<X/binary, Y/binary, Z/binary>> end end;
turn(13, B, _, _, I, #{table := T}) -> ets:insert(T, {I, B, [B]}), <<B/binary, 4>>;
turn(14, B, _, _, I, #{table := T}) -> case ets:lookup(T, I) of [{I, X, [X]}] -> <<X/binary, 5>>; [{I, X, Y}] -> <<X/binary, Y/binary>>; [] -> B end;
turn(15, B, _, _, I, #{table := T}) -> case ets:take(T, I) of [{I, X, _}] -> <<X/binary, B/binary>>; [] -> B end;
turn(16, B, _, _, I, #{table := T}) -> ets:insert(T, {B, I}), ets:update_element(T, I, {3, B}), [{B, I}] = ets:lookup(T, B), ets:delete(T, B), <<B/binary, 6>>;
turn(17, B, _, _, _, _) -> R = erlang:start_timer(60000, self(), B), erlang:cancel_timer(R), B;
turn(18, B, _, _, _, _) -> R = erlang:start_timer(0, self(), [B, B]), receive {timeout, R, [X, X]} -> X end;
turn(19, B, _, _, I, _) -> case put({kept, I}, B) of undefined -> B; X -> <<X/binary, 8>> end;
turn(20, B, _, _, _, _) -> {P, R} = spawn_monitor(erlang, exit, [{B, self()}]), receive {'DOWN', R, process, P, {X, _}} -> X end;
turn(21, B, C, _, _, _) -> trap(), P = spawn_link(fun() -> receive X -> exit([X | C]) end end), P ! B, receive {'EXIT', P, [X | Y]} -> <<Y/binary, X/binary>> end;
turn(22, B, _, _, _, _) -> P = dead(), P ! B, exit(P, {B}), A = alias(), unalias(A), A ! {B}, {_, R} = spawn_monitor(fun() -> self() ! B, exit(B) end), demonitor(R), B;
turn(23, B, _, _, _, _) -> garbage_collect(), B;
turn(24, B, _, _, I, _) -> persistent_term:put({shelf, self(), I}, [B]), [X] = persistent_term:get({shelf, self(), I}), persistent_term:erase({shelf, self(), I}), <<X/binary, 10>>;
turn(25, B, _, _, _, _) -> {X, _} = binary_to_term(term_to_binary({B, make_ref()})), X;
turn(26, B, _, _, _, _) -> iolist_to_binary(lists:reverse(binary:split(B, <<7>>, [global])));
turn(_, B, _, _, _, _) -> B.

grow(B, 0) -> B;
grow(B, K) -> grow(<<B/binary, K>>, K - 1).
