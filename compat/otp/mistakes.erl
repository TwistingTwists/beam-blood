%% Random calls, most of them wrong, of functions that tell why they fail. compare.py runs this on OTP and on the VM.
%% steps.erl says how. The answers have the `error_info` that OTP's own modules explain an error with.
-module(mistakes).
-export([again/0, known/1, mistakes/0, one_round/1]).
-import(steps, [attempt/1, pick/2, plain/1]).

mistakes() -> steps:print(?MODULE, 300).
again() -> steps:again(?MODULE).

one_round(S) ->
    {Lines, _} = lists:mapfoldl(fun(I, SI) ->
        {{M, F, Kinds}, S1} = pick(functions(), SI),
        {Arguments, S2} = lists:mapfoldl(fun(K, SK) -> pick(some(K), SK) end, S1, Kinds),
        {{atom_to_list(M) ++ ":" ++ atom_to_list(F), steps:number(S, I), {plain(Arguments), apart(M, F, Arguments)}}, S2}
    end, S * 7919 + 1, lists:seq(1, 60)),
    %% Once, and a few in a line.
    Lines ++ [{"mistakes:last_call", steps:number(S, 60 + I), Some} || S =:= 1, {I, Some} <- lists:enumerate(in_groups(last_calls()))].
in_groups([A, B, C | T]) -> [[A, B, C] | in_groups(T)];
in_groups(Few) -> [Few].

%% Each in a process of its own, which has a name.
apart(M, F, Arguments) ->
    {_, Monitor} = spawn_monitor(fun() ->
        register(taken, self()), process_flag(trap_exit, true),
        Dead = spawn(fun() -> ok end), Other = spawn_link(fun() -> receive stop -> ok end end),
        wait_for(Dead),
        Said = attempt(fun() -> apply(M, F, [there(A, Dead, Other) || A <- Arguments]) end),
        %% What these say is another thing each time, or on each system.
        Same = lists:member(F, [monotonic_time, system_time, time_offset, unique_integer, pid_to_list, port_to_list, ref_to_list]),
        exit({said, case Said of {error, _, _} -> Said; _ when Same -> answer; _ -> Said end})
    end),
    receive {'DOWN', Monitor, _, _, Why} -> plain(Why) after 3000 -> late end.
wait_for(Dead) -> case is_process_alive(Dead) of true -> erlang:yield(), wait_for(Dead); false -> ok end.
there('$self', _, _) -> self();
there('$dead', Dead, _) -> Dead;
there('$other', _, Other) -> Other;
there('$reference', _, _) -> make_ref();
there({process, P}, Dead, Other) -> {process, there(P, Dead, Other)};
there(X, _, _) -> X.

functions() -> [{erlang, F, K} || {F, K} <- [{register, [name, who]}, {register, [name, who]}, {unregister, [name]}, {whereis, [name]}, {link, [who]}, {link, [who, urgent]}, {unlink, [who]}, {monitor, [type, target]},
        {monitor, [type, target, watching]}, {demonitor, [reference]}, {demonitor, [reference, demonitor]}, {exit, [who, term]}, {exit, [who, term, urgent]}, {process_flag, [flag, value]}, {process_flag, [who, flag, value]},
        {send, [target, term]}, {send, [target, term, send]}, {send_nosuspend, [target, term]}, {send_after, [time, target, term]}, {send_after, [time, target, term, timer]}, {start_timer, [time, target, term]},
        {start_timer, [time, target, term, timer]}, {cancel_timer, [reference]}, {cancel_timer, [reference, timer]}, {read_timer, [reference]}, {read_timer, [reference, timer]}, {spawn, [module, function, list]},
        {spawn_link, [module, function, list]}, {spawn_monitor, [module, function, list]}, {spawn_opt, [module, function, list, birth]}, {spawn_request, [module, function, list, birth]}, {decode_packet, [packet, bytes, options]},
        {binary_to_term, [bytes, options]}, {term_to_binary, [term, options]}, {group_leader, [who, who]}, {is_process_alive, [who]}, {process_info, [who, item]}, {alias, [watching]}, {unalias, [reference]},
        {garbage_collect, [who]}, {garbage_collect, [who, collect]}, {monitor_node, [name, term]}, {monitor_node, [name, term, options]}, {nodes, [name]}, {system_info, [name]}, {system_flag, [name, term]},
        {halt, [status, options]}, {port_close, [who]}, {port_command, [who, bytes]}, {port_control, [who, time, bytes]}, {port_connect, [who, who]}, {port_info, [who]}, {port_info, [who, name]}, {suspend_process, [dead]}, {resume_process, [who]},
        {monotonic_time, [unit]}, {system_time, [unit]}, {time_offset, [unit]}, {unique_integer, [options]}, {make_ref, []}, {node, [who]}, {check_process_code, [who, name]}, {function_exported, [module, function, arity]},
        {is_builtin, [module, function, arity]}, {fun_info, [term, name]}, {phash2, [term, time]}, {list_to_pid, [bytes]}, {list_to_ref, [bytes]}, {list_to_port, [bytes]}, {pid_to_list, [who]}, {port_to_list, [who]}, {ref_to_list, [name]},
        {put, [term, term]}, {setnode, [name, time]}, {statistics, [name]}, {external_size, [term, options]}, {bump_reductions, [time]}, {hibernate, [bad, function, list]}]]
    ++ [{M, F, K} || {M, F, K} <- [{os, set_signal, [name, name]}, {os, getenv, [bytes]}, {os, putenv, [bytes, bytes]}, {os, unsetenv, [bytes]}, {os, system_time, [unit]}, {persistent_term, get, [term]}, {persistent_term, erase, [term]},
        {atomics, new, [count, options]}, {atomics, get, [reference, time]}, {atomics, info, [reference]}, {counters, new, [count, options]}, {counters, get, [reference, time]}, {counters, add, [reference, time, time]},
        {maps, get, [term, term]}, {maps, iterator, [term]}, {maps, next, [term]}, {maps, merge, [term, term]}, {lists, keysort, [time, list]}, {math, sqrt, [time]},
        {binary, copy, [bytes, count]}, {binary, part, [bytes, time, time]}, {binary, split, [bytes, bytes, options]}, {unicode, characters_to_binary, [bytes, name]}, {re, run, [bytes, bytes, options]}, {ets, new, [name, options]}, {ets, lookup, [name, term]}]].

some(name) -> [undefined, true, taken, fresh, flags, 5, "x", [], <<"x">>, '$self'];
some(who) -> ['$self', '$dead', '$other', '$dead', '$other', '$reference', undefined, taken, absent, 5, [], {taken, nonode@nohost}];
some(dead) -> ['$dead', a, 5];
some(target) -> ['$self', '$dead', '$other', '$reference', undefined, taken, absent, 5, [], {taken, nonode@nohost}, {absent, nonode@nohost}, {taken, other@host}, {taken, 5}, {5, nonode@nohost}, {taken, nonode@nohost, 1}];
some(type) -> [process, process, process, port, time_offset, clock_service, a, 5];
some(reference) -> ['$reference', '$reference', '$self', a, 5, []];
some(term) -> [a, 5, true, false, [], {a, b}, #{a => 1}, normal, kill, "abc", <<1, 2, 3>>, 1.5];
some(list) -> [[], [1], [1 | 2], a, 5, [a, b, c]];
some(module) -> [erlang, lists, absent, 5, "m"];
some(function) -> [yield, seq, absent, 5, []];
some(bad) -> [5, "m", []];
some(time) -> [0, 1, 5, 100000, -1, 1 bsl 31, 1 bsl 32, 1 bsl 64, 1 bsl 70, a, 1.5, infinity, 1.0e308];
%% How many of something. Nothing that would take gigabytes.
some(count) -> [0, 1, 5, 1000, -1, 1 bsl 64, 1 bsl 70, a, 1.5];
some(arity) -> [0, 1, 2, 5, 255, 256, -1, a, 1.5];
some(unit) -> [second, native, nanosecond, seconds, milli_seconds, micro_seconds, nano_seconds, perf_counter, 5, 0, -1, a, 1.5, []];
some(status) -> [-1, -5, a, 1.5, <<>>];
some(urgent) -> [[], [priority], [other], [priority | other], a, 5, [priority, other]];
some(watching) -> [[], [{alias, explicit_unalias}], [{alias, demonitor}], [{alias, reply_demonitor}], [explicit_unalias], [reply], [{alias, other}], [{tag, other}], [priority], [other], a, [{tag, 1} | x], {tag, x}];
some(demonitor) -> [[], [flush], [info], [flush, info], [other], a, [flush | info]];
some(flag) -> [trap_exit, priority, min_heap_size, min_bin_vheap_size, max_heap_size, fullsweep_after, message_queue_data, save_calls, sensitive, error_handler, async_dist, other, 5];
some(value) -> [true, false, low, high, 0, 10, 10001, -1, 1 bsl 64, on_heap, off_heap, a, #{size => 0}, #{size => -1}, #{kill => 1, size => 0}, 1.5, "x"];
some(send) -> [[], [noconnect], [nosuspend], [noconnect, nosuspend], [other], a, [noconnect | x], [priority]];
some(timer) -> [[], [{abs, true}], [{abs, false}], [{abs, a}], [{async, true}, {info, false}], [{async, a}], [other], a, [{info, true} | x], [{info, x}]];
some(birth) -> [[], [link], [monitor], [{monitor, []}], [{monitor, [{alias, reply}]}], [{priority, high}], [{priority, a}], [{min_heap_size, -1}], [{min_heap_size, a}], [{max_heap_size, -1}], [{max_heap_size, 0}], [other], a, [link | monitor],
    [{fullsweep_after, -1}], [{message_queue_data, a}], [{reply, no}], [{reply, a}], [{reply_tag, a}], [{link, []}]];
some(packet) -> [raw, 0, 1, 2, 4, 3, line, asn1, http, httph, http_bin, tpkt, a, 5.5, "x"];
some(bytes) -> [<<>>, <<"abc">>, <<131, 97, 5>>, <<131, 97>>, <<0, 3, "abc">>, <<255, 254>>, "text", "", "<0.1.0>", "#Port<0.1>", "a=b", [0], [300], a, 5, <<1:3>>, "GET / HTTP/1.1\r\n"];
some(options) -> [[], [safe], [used], [safe | used], [{packet_size, 10}], [{line_length, -1}], [{line_delimiter, 300}], [compressed], [{compressed, 10}], [{minor_version, 5}], [positive], [monotonic, a], [{signed, true}], [signed], [other], [{capture, none}], [global],
    [named_table, public], [{keypos, 0}], a, 5];
some(item) -> [registered_name, links, trap_exit, priority, message_queue_len, monitors, a, 5, [], [links, trap_exit], [links, a], [links | a]];
some(collect) -> [[], [{type, major}], [{type, minor}], [{type, a}], [{async, a}], [other], a].

%% ---- traces of calls that are the last of a function

%% Whether the caller is still in the trace depends on how it calls what fails. Of what is no function, or has other arguments, only the
%% first line: with its JIT, OTP forgets the next one.
last_calls() ->
    A = id(a), X = id(x), Lists = id(lists), None = id(none), Me = id(mistakes), Undefined = id(undefined_here), Erl = id(erlang), ToList = id(atom_to_list), Reverse = id(reverse), Known = id(known),
    F1 = fun none:f/1, F2 = id(fun erlang:atom_to_list/1), F3 = id(fun mistakes:undefined_here/1), F4 = id(fun(_) -> z end),
    [{N, try D(), none catch C:R:S -> {C, plain(R), lists:sublist([{M, F, plain(Some)} || {M, F, Some, _} <- S], case R of {badfun, _} -> 1; {badarity, _} -> 1; _ -> 2 end)} end} || {N, D} <- [
        {last_undefined, fun() -> id(1), last_with(1, A) end}, {last_bif, fun() -> last_with(2, 1) end}, {only_undefined, fun() -> only_with(1, A) end}, {only_bif, fun() -> only_with(2, 1) end},
        {last_exported, fun() -> last_with(3, A) end}, {not_last, fun() -> last_with(4, 1) end},
        {apply_last_undefined, fun() -> apply_last(None, X, A) end}, {apply_last_undefined_here, fun() -> apply_last(Me, Undefined, A) end}, {apply_last_bif, fun() -> apply_last(Erl, ToList, 1) end}, {apply_last_atom, fun() -> apply_last(1, ToList, 1) end},
        {apply_only_undefined, fun() -> apply_only(None, X, A) end}, {apply_only_bif, fun() -> apply_only(Erl, ToList, 1) end}, {apply_last_ok, fun() -> apply_last(Lists, Reverse, A) end},
        {apply3_last_undefined, fun() -> apply3_last(None, X, [A]) end}, {apply3_last_bif, fun() -> apply3_last(Erl, ToList, [1]) end}, {apply3_only_undefined, fun() -> apply3_only(None, X, [A]) end}, {apply3_only_bif, fun() -> apply3_only(Erl, ToList, [1]) end},
        {apply3_last_wrong, fun() -> apply3_last(Erl, ToList, [1 | 2]) end}, {apply3_only_wrong, fun() -> apply3_only(Erl, ToList, [1 | 2]) end},
        {apply2_last, fun() -> apply2_last(F1, [A]) end}, {apply2_last_bif, fun() -> apply2_last(F2, [1]) end}, {apply2_last_arity, fun() -> apply2_last(F4, [1, 2]) end}, {apply2_last_wrong, fun() -> apply2_last(x, [1, 2]) end}, {apply2_only_wrong, fun() -> apply2_only(x, [1, 2]) end}, {apply2_only, fun() -> apply2_only(F1, [1]) end}, {apply2_only_bif, fun() -> apply2_only(F2, [1]) end},
        {fun_last, fun() -> fun_last(F1, A) end}, {fun_last_bif, fun() -> fun_last(F2, 1) end}, {fun_last_here, fun() -> fun_last(F3, 1) end}, {fun_last_arity, fun() -> fun_last(id(fun() -> x end), 1) end}, {fun_last_wrong, fun() -> fun_last(x, 1) end},
        {fun_only, fun() -> fun_only(F1, A) end}, {fun_only_bif, fun() -> fun_only(F2, 1) end}, {fun_only_wrong, fun() -> fun_only(x, 1) end}, {fun_only_arity, fun() -> fun_only(id(fun() -> x end), 1) end},
        {apply_error, fun() -> apply_last(Erl, id(error), 1) end}, {apply_error_only, fun() -> apply_only(Erl, id(error), 1) end}, {apply3_error, fun() -> apply3_last(Erl, id(error), [1, [2]]) end}, {apply3_error_only, fun() -> apply3_only(Erl, id(error), [1, [2]]) end}, {apply3_error_info, fun() -> apply3_only(Erl, id(error), [1, [2], [{error_info, #{cause => x}}]]) end}, {fun_error, fun() -> fun_last(id(fun erlang:error/1), 1) end}, {fun_exit, fun() -> fun_last(id(fun erlang:exit/1), 1) end}, {fun_throw, fun() -> fun_only(id(fun erlang:throw/1), 1) end}, {throw_last, fun() -> throw_last(1) end}, {throw_only, fun() -> throw_only(1) end}, {raise_last, fun() -> apply3_last(Erl, id(raise), [error, x, [{a, b, 1, []}]]) end},
        {error_last, fun() -> error_last(1) end}, {known, fun() -> apply_last(Me, Known, 1) end}, {fun_mid, fun() -> [fun_mid(F1, 1)] end}, {apply_mid, fun() -> [apply_mid(None, X, 1)] end}, {apply_mid_bif, fun() -> [apply_mid(Erl, ToList, 1)] end}]].
known(X) -> id(X), error(known).
id(X) -> case get(never) of undefined -> X; Y -> Y end.
last_with(1, A) -> B = id(A), none:f(B);
last_with(2, A) -> B = id(A), atom_to_list(B);
last_with(3, A) -> B = id(A), mistakes:undefined_here(B);
last_with(4, A) -> B = id(A), [atom_to_list(B)].
only_with(1, A) -> none:f(A);
only_with(2, A) -> atom_to_list(A).
apply_last(M, F, A) -> B = id(A), M:F(B).
apply_only(M, F, A) -> M:F(A).
apply3_last(M, F, A) -> B = id(A), apply(M, F, B).
apply3_only(M, F, A) -> apply(M, F, A).
apply2_last(F, A) -> B = id(A), apply(F, B).
apply2_only(F, A) -> apply(F, A).
fun_last(F, A) -> B = id(A), F(B).
fun_only(F, A) -> F(A).
fun_mid(F, A) -> B = id(A), [F(B)].
apply_mid(M, F, A) -> B = id(A), [M:F(B)].
throw_last(A) -> B = id(A), throw(B).
throw_only(A) -> throw(A).
error_last(A) -> B = id(A), error(B).
