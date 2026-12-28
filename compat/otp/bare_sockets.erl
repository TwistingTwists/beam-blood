%% Sockets without a driver: the modules `prim_socket` and `prim_net`, on which `socket` and `net` stand, and whose other half the VM has
%% written anew. compare.py runs this in a booted system of OTP and of the VM, and rounds.erl says how. The first rounds have what is not
%% random: who comes first when several processes want something of the same socket, every option with many values, messages with
%% everything that can go with them, files, names and interfaces. All is between sockets of this computer.
-module(bare_sockets).
-export([again/0, alone/0, attempt/1, bare_sockets/0, cases/0, one_round/1, steps_of/1]).
-ifdef(TEST).
-export([close_controls/0]).
-export([bigfile_close_controls/0]).
-endif.
-import(steps, [pick/2, random/2]).
%% Notes what this answers, or how it fails.
-define(S(E), noted(t(fun() -> E end))).

bare_sockets() ->
    %% What is counted for all sockets together comes before there are others.
    [io:put_chars(["bare_sockets:", atom_to_list(Name), $\s, integer_to_list(I), $\s, integer_to_list(erlang:phash2(attempt(Do), 1 bsl 32)), $\n]) || {I, {Name, Do}} <- lists:enumerate(alone())],
    rounds:run(?MODULE, 200).
again() -> rounds:again(?MODULE).
one_round(R) -> rounds:one(?MODULE, R).
cases() -> [several(), rest()].

%% All that a case has noted. A reference and a process have their numbers in the order in which they first come up.
attempt(Do) -> put(said, []), X = t(Do), noted(X), Said = lists:reverse(erase(said)), [erase(K) || {{r, _} = K, _} <- get()], erase(k), Said.
noted(X) -> put(said, [plain(X) | case get(said) of undefined -> []; L -> L end]), X.
t(F) -> try F() catch C:E:T -> {C, E, [{M, G, if is_list(A) -> length(A); true -> A end} || {M, G, A, _} <- lists:sublist(T, 1), M =/= ?MODULE]} end.
plain({'$socket', _}) -> socket;
plain(X) when is_reference(X) -> case get({r, X}) of undefined -> K = case get(k) of undefined -> 1; N -> N + 1 end, put(k, K), put({r, X}, K), {r, K}; K -> {r, K} end;
plain(X) when is_pid(X) -> pid;
plain(X) when is_port(X) -> port;
plain(X) when is_function(X) -> function;
plain(X) when is_tuple(X) -> list_to_tuple([plain(Y) || Y <- tuple_to_list(X)]);
plain([H | T]) -> [plain(H) | plain(T)];
%% The number of a port is different every time, and so is that of a file.
plain(#{ctype := {fromfd, _}} = X) -> plain(X#{ctype := fromfd});
plain(X) when is_map(X) -> L = [{K, plain(V)} || {K, V} <- maps:to_list(maps:remove(port, X))], if map_size(X) > 32 -> lists:sort(L); true -> L end;
plain(<<"bare", N, _/binary>>) when N >= $0, N =< $9 -> name;
plain(X) when is_binary(X), byte_size(X) > 200 -> {long, byte_size(X), erlang:phash2(X)};
plain(X) -> X.

z(Ms) -> receive after Ms -> ok end.
r() -> X = make_ref(), plain(X), X.
%% A name for a file, short enough for the address of a socket.
path() -> F = "bare" ++ integer_to_list(erlang:unique_integer([positive])), file:delete(F), F.

%% Others who want something of the socket, too.
new() -> Me = self(), spawn(fun() -> M = monitor(process, Me), obey(Me, M) end).
obey(Boss, M) -> receive {do, Ref, F} -> R = t(F), Boss ! {Ref, R}, obey(Boss, M); {flush, Ref} -> Boss ! {Ref, fl()}, obey(Boss, M); {hear, Ref, S} -> Boss ! {Ref, told(S)}, obey(Boss, M); stop -> ok; {'DOWN', M, _, _, _} -> ok end.
asked(P, Question) -> R = make_ref(), P ! setelement(2, Question, R), receive {R, X} -> X after 7000 -> hangs end.
on(P, F) -> asked(P, {do, x, F}).
fl(P) -> asked(P, {flush, x}).
%% What has come, except what `new/0` is asked.
fl() -> receive {do, _, _} = X -> [X | fl()]; {flush, _} = X -> [X | fl()]; X -> [X | fl()] after 30 -> [] end.
told(S) -> receive {'$socket', {'$socket', S}, _, _} = X -> X after 5000 -> late end.

sock(D, T, P) -> {ok, S} = prim_socket:open(D, T, P, #{}), S.
bound(D, T, P, A) -> S = sock(D, T, P), ok = prim_socket:bind(S, A), {ok, N} = prim_socket:sockname(S), {S, N}.
bound_name(D, A) ->
    {S, N} = bound(D, dgram, default, A),
    case D =:= local andalso A =:= #{family => local, path => []} andalso os:type() =:= {unix, linux} of
        true -> autobind(S, N, prim_socket:sockname(S));
        false -> N
    end.

%% Linux chooses five hex digits in the abstract namespace. Check the same
%% name twice and send to it to prove it belongs to this very socket.
autobind(S, N, Again) ->
    #{family := local, path := <<0, Hex:5/binary>>} = N,
    true = lists:all(fun(C) -> ($0 =< C andalso C =< $9) orelse ($a =< C andalso C =< $f) end, binary_to_list(Hex)),
    {ok, N} = Again,
    ok = prim_socket:sendto(S, <<"name">>, N, [], make_ref()),
    {ok, {N, <<"name">>}} = prim_socket:recvfrom(S, 0, [], zero),
    N#{path := autobind}.

u4() -> bound(inet, dgram, udp, #{family => inet, addr => loopback, port => 0}).
u6() -> bound(inet6, dgram, udp, #{family => inet6, addr => loopback, port => 0}).
lo() -> #{family => inet, addr => loopback, port => 0}.
listener() -> listener(#{}).
listener(O) -> {ok, L} = prim_socket:open(inet, stream, tcp, O), ok = prim_socket:bind(L, lo()), ok = prim_socket:listen(L, 5), {ok, N} = prim_socket:sockname(L), {L, N}.
pair() -> pair(inet, tcp, lo()).
pair(Family, Protocol, Address) ->
    {L, N} = bound(Family, stream, Protocol, Address), ok = prim_socket:listen(L, 5),
    C = sock(Family, stream, Protocol), ok = socket:connect({'$socket', C}, N), {ok, {'$socket', A}} = socket:accept({'$socket', L}), prim_socket:close(L), prim_socket:finalize_close(L), {C, A}.

st(S) -> case t(fun() -> prim_socket:info(S) end) of #{} = M -> maps:with([rstates, wstates, num_readers, num_writers, num_acceptors], M); X -> X end.
%% What has been counted, apart from what depends on how often somebody was told to try again.
cn(S) -> maps:filter(fun(_, V) -> V =/= 0 end, maps:get(counters, prim_socket:info(S))).
acn(S) -> maps:with([acc_tries, acc_waits, acc_success, acc_fails], cn(S)).
inf(S) -> maps:with([domain, type, protocol, ctype, rstates, wstates], prim_socket:info(S)).
%% The time of a message is another one every time.
ctrl(X) -> case X of {ok, #{ctrl := C} = M} -> {ok, M#{ctrl := [case Y of #{type := timestamp, value := #{sec := _, usec := _}} -> Y#{value := time, data := byte_size(maps:get(data, Y))}; _ -> Y end || Y <- C]}}; _ -> X end.

%% What is sent takes a moment, even within one computer.
send(S, D, Flags, R) -> after_a_moment(prim_socket:send(S, D, Flags, R)).
sendto(S, D, To, Flags, R) -> after_a_moment(prim_socket:sendto(S, D, To, Flags, R)).
sendmsg(S, M, Flags, R, D) -> after_a_moment(prim_socket:sendmsg(S, M, Flags, R, D)).
sendv(S, D, R) -> after_a_moment(prim_socket:sendv(S, D, R)).
after_a_moment(X) -> z(3), X.

%% ---- all sockets together

alone() -> [
    {supported, fun() -> [?S(lists:sort(prim_socket:supports(X))) || X <- [foo, 5, netns, "x", options, msg_flags, protocols, ioctl_requests, ioctl_flags]], ?S(prim_socket:supports()), [?S(prim_socket:is_supported(X)) || X <- [ipv6, sctp, sendfile, local, foo]] end},
    {commands, fun() -> [?S(prim_socket:nif_command(X)) || X <- [foo, #{}, #{command => foo}, #{command => foo, data => true}, #{command => debug, data => foo}, #{command => use_registry, data => foo}, #{command => use_registry, data => true}, #{command => socket_debug, data => false}, #{command => debug, data => false}]], ?S(prim_socket:info()) end},
    {registered, fun() -> N = fun() -> {length(socket:which_sockets()), socket:number_of()} end, ?S(N()), {ok, S} = socket:open(inet, stream, tcp), ?S(N()), ?S(socket:close(S)), z(10), ?S(N()), {ok, S2} = prim_socket:open(inet, stream, tcp, #{use_registry => false}), ?S(N()), ?S(prim_socket:setopt(S2, {otp, use_registry}, true)), z(10), ?S(N()), prim_socket:close(S2), prim_socket:finalize_close(S2), z(10), ?S(N()) end},
    {counted, fun() -> N = fun() -> maps:get(counters, prim_socket:info()) end, S = [sock(D, T, P) || {D, T, P} <- [{inet, stream, tcp}, {inet6, stream, tcp}, {local, stream, default}, {inet, dgram, udp}, {inet6, dgram, default}, {local, dgram, default}]], ?S(N()), [begin prim_socket:close(X), prim_socket:finalize_close(X), ?S(N()) end || X <- S] end},
    %% Those that nobody has closed go with the process that opened them.
    {left, fun() -> N = fun() -> maps:get(num_sockets, maps:get(counters, prim_socket:info())) end, ?S(N()), P = new(), on(P, fun() -> put(some, [sock(inet, stream, tcp) || _ <- [1, 2, 3]]), ok end), ?S(N()), P ! stop, z(30), ?S(N()) end}
].

%% ---- who comes first, and what becomes of the others

%% I6, I7. Check the entire drain with the original socket and reference,
%% before plain/1 erases socket identity. Never discard an extra message.
%% A deferred stop also owes its closer one matching callback after abort.
%% Even a matching reply and callback must not reuse a known handle.
closed_waiter(S, R, Reply, Mail, OtherRefs) ->
    Abort = {'$socket', {'$socket', S}, abort, {R, closed}},
    case {Reply, Mail} of
        {ok, [Abort]} -> {ok, [Abort]};
        {{ok, Ref}, [Abort, {'$socket', {'$socket', S}, close, Ref}]}
          when is_reference(Ref), Ref =/= R, Ref =/= S ->
            case lists:member(Ref, OtherRefs) of
                true -> error({bad_stop, S, R, Reply, Mail});
                false -> {ok, [Abort]}
            end;
        _ -> error({bad_stop, S, R, Reply, Mail})
    end.

%% The same process owns both ends. Peer EOF can make the read ready
%% before its own socket stops. Exactly one notification is due.
owner_event(S, R, [{'$socket', {'$socket', S}, select, R}]) -> {reader_released, R};
owner_event(S, R, [{'$socket', {'$socket', S}, abort, {R, closed}}]) -> {reader_released, R};
owner_event(S, R, Mail) -> error({bad_owner_event, S, R, Mail}).

%% A completed selection cannot be retracted. Only select_sent owes mail.
cancel_event(_, R, ok, []) -> {cancelled, R};
cancel_event(S, R, select_sent, [{'$socket', {'$socket', S}, select, R}]) -> {cancelled, R};
cancel_event(S, R, Reply, Mail) -> error({bad_cancel, S, R, Reply, Mail}).

%% Readiness may follow both cancellations after a quiet interval.
%% Wait for the four messages in arrival order, then check for extras.
%% A short list still fails accept_events/5.
accept_mail(0) -> fl();
accept_mail(Left) ->
    receive Message -> [Message | accept_mail(Left - 1)]
    after 1000 -> []
    end.

%% Both cancellations precede connect. The listener and the client are
%% distinct sources of readiness. Keep the listener's order and require
%% the client's one selection, with the right handle on each socket.
accept_events(L, C, R1, R4, Mail) ->
    First = {'$socket', {'$socket', L}, abort, {R1, cancelled}},
    Next = {'$socket', {'$socket', L}, abort, {R4, cancelled}},
    Listen = {'$socket', {'$socket', L}, select, zero},
    Connect = {'$socket', {'$socket', C}, select, R1},
    case Mail of
        [First, Next, Listen, Connect] -> {[First, Next, Listen], [Connect]};
        [First, Next, Connect, Listen] -> {[First, Next, Listen], [Connect]};
        _ -> error({bad_accept_events, L, C, R1, R4, Mail})
    end.

several() -> [
    {recv_same, fun() -> {C, A} = pair(), R1 = r(), R2 = r(),
        ?S(prim_socket:recv(A, 0, [], R1)), ?S(st(A)), ?S(prim_socket:recv(A, 0, [], R1)), ?S(prim_socket:recv(A, 0, [], R2)), ?S(st(A)), ?S(prim_socket:recv(A, 0, [], zero)), ?S(st(A)),
        ?S(send(C, <<"abc">>, [], R1)), ?S(fl()), ?S(st(A)), ?S(prim_socket:recv(A, 0, [], R1)), ?S(st(A)), ?S([prim_socket:cancel(A, recv, R1), prim_socket:cancel(A, recv, R2), prim_socket:cancel(A, foo, R1), prim_socket:cancel(A, send, R1)]) end},
    {recv_two, fun() -> {C, A} = pair(), P = new(), Q = new(), R1 = r(), R2 = r(), R3 = r(), R4 = r(),
        ?S(on(P, fun() -> prim_socket:recv(A, 0, [], R1) end)), ?S(on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end)), ?S(st(A)), ?S(on(Q, fun() -> prim_socket:recv(A, 0, [], R3) end)), ?S(on(Q, fun() -> prim_socket:recv(A, 0, [], zero) end)),
        ?S(prim_socket:recv(A, 0, [], zero)), ?S(prim_socket:recvfrom(A, 0, [], R4)), ?S(st(A)), ?S(send(C, <<"abc">>, [], R1)), ?S(fl(P)), ?S(fl(Q)), ?S(fl()),
        ?S(on(Q, fun() -> prim_socket:recv(A, 0, [], R3) end)), ?S(prim_socket:recv(A, 0, [], R4)),
        ?S(on(P, fun() -> prim_socket:recv(A, 0, [], R1) end)), ?S(st(A)), ?S(fl(P)), ?S(fl(Q)), ?S(fl()), ?S(on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end)), ?S(fl(Q)), ?S(st(A)),
        ?S(send(C, <<"abc">>, [], R1)), ?S(fl(P)), ?S(fl(Q)), ?S(fl()), ?S(st(A)), ?S(on(Q, fun() -> prim_socket:recv(A, 3, [], R2) end)), ?S(fl()), ?S(st(A)) end},
    {cancel_queued, fun() -> {C, A} = pair(), P = new(), Q = new(), R1 = r(), R2 = r(), R3 = r(),
        on(P, fun() -> prim_socket:recv(A, 0, [], R1) end), on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end), ?S(prim_socket:recv(A, 0, [], R3)), ?S(st(A)), ?S(prim_socket:cancel(A, recv, R2)), ?S(prim_socket:cancel(A, recv, R1)), ?S(on(Q, fun() -> prim_socket:cancel(A, recv, R2) end)), ?S(on(Q, fun() -> prim_socket:cancel(A, recv, R2) end)),
        ?S(st(A)), ?S([prim_socket:cancel(A, Op, R3) || Op <- [accept, connect, send, sendto, sendmsg, sendv, sendfile, recvmsg, recvfrom]]), ?S(st(A)), ?S(on(P, fun() -> prim_socket:cancel(A, recv, R3) end)), ?S(on(P, fun() -> prim_socket:cancel(A, recv, R1) end)), ?S(st(A)), ?S(fl()),
        ?S(send(C, <<"abc">>, [], R1)), ?S(fl(P)), ?S(fl(Q)), ?S(fl()), ?S(st(A)), ?S(prim_socket:cancel(A, recv, R3)), ?S(st(A)) end},
    {reader_dies, fun() -> {C, A} = pair(), P = new(), Q = new(), R1 = r(), R2 = r(), R3 = r(),
        on(P, fun() -> prim_socket:recv(A, 0, [], R1) end), on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end), ?S(prim_socket:recv(A, 0, [], R3)), P ! stop, ?S(fl()), ?S(st(A)), Q ! stop, ?S(fl()), ?S(st(A)), send(C, <<"abc">>, [], R1), ?S(fl()), ?S(st(A)) end},
    {close_with_readers, fun() -> {_, A} = pair(), P = new(), Q = new(), W = new(), R1 = r(), R2 = r(), R3 = r(),
        on(P, fun() -> prim_socket:recv(A, 0, [], R1) end), on(Q, fun() -> prim_socket:recvmsg(A, 0, 0, [], R2) end), ?S(on(W, fun() -> send(A, binary:copy(<<0>>, 5000000), [], R3) =/= ok end)), ?S(st(A)), Reply = on(Q, fun() -> prim_socket:close(A) end),
        State = st(A), PMail = fl(P), QMail = fl(Q), WMail = fl(W), Mine = fl(),
        trace_closes(close_with_readers, {A, R2, Reply, QMail}),
        {X, Aborts} = closed_waiter(A, R2, Reply, QMail, [R1, R3]),
        noted(X), noted(State), noted(PMail), noted(Aborts), noted(WMail), noted(Mine),
        ?S(prim_socket:close(A)), ?S(prim_socket:recv(A, 0, [], R1)), ?S(send(A, <<"a">>, [], R1)), ?S(prim_socket:cancel(A, recv, R1)), ?S(prim_socket:getopt(A, {socket, type})), ?S(prim_socket:setopt(A, {socket, keepalive}, true)), ?S(prim_socket:sockname(A)), ?S(prim_socket:shutdown(A, read)), ?S([prim_socket:getopt(A, {otp, O}) || O <- [meta, fd, domain, rcvbuf, controlling_process]]), ?S([prim_socket:setopt(A, {otp, O}, V) || {O, V} <- [{meta, 1}, {rcvbuf, 5}, {iow, true}]]),
        ?S(prim_socket:finalize_close(A)), ?S(on(Q, fun() -> prim_socket:finalize_close(A) end)), ?S(prim_socket:finalize_close(A)), ?S(st(A)), ?S({X, prim_socket:close(A)}), ?S(prim_socket:info(A)) end},
    {close_plain, fun() -> {_, A} = pair(), ?S(prim_socket:finalize_close(A)), ?S(prim_socket:close(A)), ?S(st(A)), ?S(fl()), ?S(prim_socket:finalize_close(A)), ?S(st(A)) end},
    {close_own_reader, fun() -> {_, A} = pair(), R = r(), select = prim_socket:recv(A, 0, [], R),
        Reply = prim_socket:close(A), Mail = fl(),
        trace_closes(close_own_reader, {A, R, Reply, Mail}),
        {Ready, Aborts} = closed_waiter(A, R, Reply, Mail, []),
        noted(Ready), noted(Aborts), ?S(prim_socket:finalize_close(A)) end},
    {owner_dies, fun() -> P = new(), A = on(P, fun() -> {C, A} = pair(), put(c, C), A end), R = r(), ?S(prim_socket:recv(A, 0, [], R)), ?S(st(A)), P ! stop,
        Mail = fl(), State = st(A),
        trace_closes(owner_dies, {A, R, Mail, State}),
        noted(owner_event(A, R, Mail)), noted(State), ?S(prim_socket:recv(A, 0, [], R)), ?S(prim_socket:close(A)), ?S(prim_socket:finalize_close(A)) end},
    {new_owner, fun() -> {_, A} = pair(), P = new(), ?S(prim_socket:setopt(A, {otp, controlling_process}, P)), ?S(prim_socket:setopt(A, {otp, controlling_process}, self())), ?S(prim_socket:getopt(A, {otp, controlling_process}) =:= {ok, P}), ?S(on(P, fun() -> prim_socket:setopt(A, {otp, controlling_process}, P) end)),
        %% Allow socket cleanup to run after the owner exits, even if stop was queued.
        M = monitor(process, P), P ! stop,
        receive {'DOWN', M, process, P, Reason} -> normal = Reason end,
        z(20), ?S(st(A)), {_, B} = pair(), D = spawn(fun() -> ok end), z(5), ?S(prim_socket:setopt(B, {otp, controlling_process}, D)), ?S(st(B)) end},
    {zero_with_queue, fun() -> {_, A} = pair(), P = new(), Q = new(), [R1, R2] = [r(), r()], on(P, fun() -> prim_socket:recv(A, 0, [], R1) end), on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end), ?S(on(P, fun() -> prim_socket:recv(A, 0, [], zero) end)), ?S(st(A)), ?S(on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end)), ?S(fl(P)), ?S(cn(A)) end},
    {cancel_sent, fun() -> {C, A} = pair(), P = new(), [R1, R2, R3] = [r(), r(), r()], ?S(prim_socket:recv(A, 0, [], R1)), on(P, fun() -> prim_socket:recv(A, 0, [], R2) end), send(C, <<"abc">>, [], R1), z(20), ?S(prim_socket:cancel(A, recv, R3)), ?S(prim_socket:cancel(A, recv, R1)), ?S(fl()), ?S(st(A)), ?S(fl(P)), ?S(on(P, fun() -> prim_socket:cancel(A, recv, R3) end)), ?S(on(P, fun() -> prim_socket:cancel(A, recv, R2) end)), ?S(cn(A)) end},
    {queued_wrong_ref, fun() -> {_, A} = pair(), P = new(), [R1, R2, R3] = [r(), r(), r()], ?S(prim_socket:recv(A, 0, [], R1)), on(P, fun() -> prim_socket:recv(A, 0, [], R2) end), ?S(on(P, fun() -> prim_socket:cancel(A, recv, R3) end)), ?S(st(A)), ?S(prim_socket:cancel(A, recv, R2)), ?S(on(P, fun() -> prim_socket:cancel(A, recv, R2) end)) end},
    {close_sent, fun() -> {C, A} = pair(), P = new(), [R1, R2] = [r(), r()], ?S(prim_socket:recv(A, 0, [], R1)), on(P, fun() -> prim_socket:recv(A, 0, [], R2) end), send(C, <<"abc">>, [], R1), z(20), ?S(prim_socket:close(A)), ?S(fl()), ?S(fl(P)), ?S(prim_socket:finalize_close(A)), ?S(cn(A)) end},
    {connect, fun() -> {L, N} = listener(), P = new(), [R1, R2] = [r(), r()], {ok, C} = prim_socket:open(inet, stream, tcp, #{}), ?S(prim_socket:connect(C)), ?S(st(C)), ?S(prim_socket:connect(C, R1, N)), ?S(st(C)), ?S(on(P, fun() -> prim_socket:connect(C, R2, N) end)), ?S(on(P, fun() -> prim_socket:connect(C) end)), ?S(prim_socket:connect(C, R2, N)), ?S(st(C)), ?S(fl()), ?S(element(1, prim_socket:sockname(C))), ?S(element(1, prim_socket:peername(C))), ?S(send(C, <<"a">>, [], R1)), ?S(prim_socket:recv(C, 0, [], R1)), ?S(prim_socket:connect(C)), ?S(st(C)), ?S(prim_socket:connect(C)), ?S(prim_socket:connect(C, R2, N)), ?S(st(C)), ?S(cn(C)), prim_socket:close(L) end},
    {connect_cancel, fun() -> {_, N} = listener(), [R1] = [r()], {ok, C} = prim_socket:open(inet, stream, tcp, #{}), ?S(prim_socket:connect(C, R1, N)), Reply = prim_socket:cancel(C, connect, R1),
        State = st(C), Mail = fl(),
        trace_closes(connect_cancel, {C, R1, Reply, Mail}),
        noted(cancel_event(C, R1, Reply, Mail)), noted(State), ?S(prim_socket:cancel(C, connect, R1)), ?S(prim_socket:connect(C)), ?S(prim_socket:connect(C, R1, N)), ?S(st(C)) end},
    {refused, fun() -> {L, N} = listener(), ok = prim_socket:close(L), prim_socket:finalize_close(L), [R1] = [r()], {ok, C} = prim_socket:open(inet, stream, tcp, #{}), ?S(prim_socket:connect(C, R1, N)), ?S(fl()), ?S(prim_socket:connect(C)), ?S(st(C)), ?S(prim_socket:connect(C)), ?S(prim_socket:connect(C, R1, N)), ?S(st(C)) end},
    {accept, fun() -> {L, N} = listener(), P = new(), Q = new(), [R1, R2, R3, R4] = [r(), r(), r(), r()], ?S(cn(L)), ?S(prim_socket:accept(L, R1)), ?S(st(L)), ?S(on(P, fun() -> prim_socket:accept(L, R2) end)), ?S(on(Q, fun() -> prim_socket:accept(L, R3) end)), ?S(st(L)), ?S(on(Q, fun() -> prim_socket:accept(L, R3) end)), ?S(prim_socket:accept(L, R4)), ?S(catch prim_socket:accept(L, zero)), ?S(on(P, fun() -> prim_socket:accept(L, zero) end)),
        {ok, C} = prim_socket:open(inet, stream, tcp, #{}), ?S(prim_socket:connect(C, R1, N)),
        Events = accept_mail(4), trace_closes(accept_events, {L, C, R1, R4, Events}),
        noted(accept_events(L, C, R1, R4, Events)),
        ?S(fl(P)), ?S(fl(Q)), ?S(on(P, fun() -> prim_socket:accept(L, R2) end)), ?S(begin {ok, A} = prim_socket:accept(L, R4), st(A) end), ?S(fl(P)), ?S(st(L)), ?S(on(P, fun() -> prim_socket:accept(L, R2) end)), ?S(on(P, fun() -> prim_socket:cancel(L, accept, R2) end)), ?S(on(Q, fun() -> prim_socket:cancel(L, accept, R3) end)), ?S(st(L)), ?S(prim_socket:cancel(L, accept, R3)), ?S(cn(L)), ?S(prim_socket:accept(L, R1)), ?S(prim_socket:cancel(L, recv, R1)), on(P, fun() -> prim_socket:accept(L, R2) end),
        Reply = prim_socket:close(L), Mail = fl(), PMail = fl(P),
        trace_closes(accept, {L, R1, Reply, Mail}),
        {Ready, Aborts} = closed_waiter(L, R1, Reply, Mail, [R2, R3, R4, C]),
        noted(Ready), noted(Aborts), noted(PMail) end},
    {accept_not_listening, fun() -> {ok, C} = prim_socket:open(inet, stream, tcp, #{}), ?S(prim_socket:accept(C, r())), ?S(prim_socket:accept(C, foo)), ?S(prim_socket:recv(C, 0, [], r())), ?S(send(C, <<"a">>, [], r())), ?S(prim_socket:recv(C, 0, [], foo)), ?S(send(C, <<"a">>, [], foo)), ?S(prim_socket:listen(C, 5)), ?S(prim_socket:listen(C, -5)), ?S(prim_socket:listen(C, foo)), ?S(st(C)), ?S(cn(C)) end},
    {writers, fun() -> {C, A} = pair(), P = new(), Q = new(), [R1, R2, R3, R4] = [r(), r(), r(), r()], B = binary:copy(<<0>>, 8000000), ok = prim_socket:setopt(A, {socket, sndbuf}, 10000), ok = prim_socket:setopt(C, {socket, rcvbuf}, 10000), ?S(element(1, send(A, B, [], R1))), z(20), F = fl(), ?S(st(A)), ?S(on(P, fun() -> send(A, <<"p">>, [], R2) end)), ?S(on(Q, fun() -> sendv(A, [<<"q">>], R3) end)), ?S(on(Q, fun() -> sendto(A, <<"q">>, #{family => inet, addr => loopback}, [], R3) end)), ?S(st(A)), ?S(on(Q, fun() -> prim_socket:cancel(A, send, R3) end)), ?S(st(A)), ?S(maps:without([write_byte, write_pkg_max, write_tries, write_waits], cn(A))), ?S(prim_socket:close(A)), ?S({F == [], length(fl())}), ?S(fl(P)), ?S(fl(Q)), R4 end},
    {counters, fun() -> {C, A} = pair(), ?S(send(A, <<"hello">>, [], r())), ?S(cn(A)), ?S(send(A, <<>>, [], r())), ?S(cn(A)), ?S(sendv(A, [<<"ab">>, <<"cd">>], r())), ?S(cn(A)), ?S(sendv(A, [], r())), ?S(cn(A)), ?S(sendmsg(A, #{iov => [<<"xyz">>]}, [], r(), [<<"xyz">>])), ?S(cn(A)), z(10),
        ?S(prim_socket:recv(C, 2, [], r())), ?S(cn(C)), ?S(prim_socket:recv(C, 0, [], zero)), ?S(cn(C)), ?S(prim_socket:recv(C, 0, [], zero)), ?S(cn(C)), ?S(prim_socket:recv(C, 0, [], r())), ?S(cn(C)), ?S(send(A, <<"hello">>, [], r())), z(10), ?S(prim_socket:recvmsg(C, 0, 0, [], r())), ?S(cn(C)), ?S(prim_socket:recvmsg(C, 0, 0, [], zero)), ?S(cn(C)), ?S(prim_socket:recvmsg(C, 0, 0, [], r())), ?S(cn(C)), ?S(send(A, <<"hello">>, [], r())), z(10), ?S(prim_socket:recvfrom(C, 3, [], r())), ?S(cn(C)), ?S(prim_socket:shutdown(A, write)), z(10), ?S(prim_socket:recvfrom(C, 3, [], r())), ?S(prim_socket:recvfrom(C, 3, [], r())), ?S(cn(C)), ?S(prim_socket:recv(C, 0, [], r())), ?S(cn(C)), ?S(prim_socket:recvmsg(C, 0, 0, [], r())), ?S(cn(C)), ?S(send(A, <<"a">>, [], r())), ?S(cn(A)), ?S(st(A)), ?S(st(C)) end}
].

%% ---- everything else

%% I6, I7. Both writers used R on C. Check their entire mailboxes before
%% plain/1 hides socket identity. Only a deferred close owes a callback.
bigfile_close(C, A, H, R, Reply, Mine, Queued) ->
    Abort = {'$socket', {'$socket', C}, abort, {R, closed}},
    case {Reply, Mine, Queued} of
        {ok, [Abort], [Abort]} -> {ok, [Abort], Queued};
        {{ok, Ref}, [Abort, {'$socket', {'$socket', C}, close, Ref}], [Abort]}
          when is_reference(Ref), Ref =/= R, Ref =/= C, Ref =/= A, Ref =/= H ->
            {ok, [Abort], Queued};
        _ -> error({bad_bigfile_close, C, A, H, R, Reply, Mine, Queued})
    end.

-ifdef(TEST).
bigfile_close_controls() ->
    C = make_ref(), A = make_ref(), H = make_ref(), R = make_ref(), Ref = make_ref(),
    Abort = {'$socket', {'$socket', C}, abort, {R, closed}},
    Ack = {'$socket', {'$socket', C}, close, Ref},
    Check = fun(X, M, Q) -> bigfile_close(C, A, H, R, X, M, Q) end,
    Valid = {ok, [Abort], [Abort]},
    Valid = Check(ok, [Abort], [Abort]),
    Valid = Check({ok, Ref}, [Abort, Ack], [Abort]),
    Bad = fun(X, M, Q) ->
        {error, {bad_bigfile_close, C, A, H, R, X, M, Q}, []} = t(fun() -> Check(X, M, Q) end)
    end,
    Bad(ok, [Abort, Ack], [Abort]),
    Bad({error, closed}, [Abort], [Abort]),
    [Bad({ok, Alias}, [Abort, setelement(4, Ack, Alias)], [Abort]) || Alias <- [R, C, A, H, bad]],
    [Bad({ok, Ref}, M, [Abort]) || M <- [[Abort], [Ack, Abort], [extra, Abort, Ack],
        [Abort, Ack, extra], [Abort, setelement(2, Ack, {'$socket', A})],
        [Abort, setelement(4, Ack, make_ref())]]],
    [begin
        Bad(ok, M, [Abort]), Bad(ok, [Abort], M),
        Bad({ok, Ref}, M ++ [Ack], [Abort]), Bad({ok, Ref}, [Abort, Ack], M)
    end || M <- [[], [Abort, Abort], [Abort, extra], [Ack], [Abort, Ack],
                 [setelement(2, Abort, {'$socket', A})], [setelement(4, Abort, {Ref, closed})],
                 [setelement(4, Abort, {R, cancelled})]]],
    ok.
-endif.

%% The process monitor and the socket's connector monitor are independent.
%% Share the original ten milliseconds between exit and socket cleanup.
stop_connector(P, C) ->
    M = monitor(process, P),
    Deadline = erlang:monotonic_time(millisecond) + 10,
    P ! stop,
    receive
        {'DOWN', M, process, P, normal} -> connector_state(C, Deadline);
        {'DOWN', M, process, P, Why} -> error({connector_exit, Why})
    after max(0, Deadline - erlang:monotonic_time(millisecond)) ->
        demonitor(M, [flush]),
        error({missing_connector_exit, st(C)})
    end.

%% Wait only on the outstanding connect. Report every other state as is,
%% including the actual state at expiry. Never repeat the connect call.
connector_state(C, Deadline) ->
    case st(C) of
        #{wstates := [connecting, selected], rstates := [], num_readers := 0,
          num_writers := 0, num_acceptors := 0} = State ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true -> z(1), connector_state(C, Deadline);
                false -> State
            end;
        State -> State
    end.

rest() -> [
    {names, fun() -> [?S({A, t(fun() -> bound_name(D, A) end)}) || {D, A} <- [{inet, #{family => inet, addr => any, port => 0}}, {inet, #{family => inet}}, {inet, #{family => inet, addr => {127, 0, 0, 1}}}, {inet, #{family => inet, addr => broadcast}}, {inet, #{family => inet, addr => foo}}, {inet, #{family => inet, addr => {1, 2, 3}}}, {inet, #{family => inet, addr => {127, 0, 0, 256}}}, {inet, #{family => inet, addr => {127, 0, 0, 1}, port => 65536}}, {inet, #{family => inet, addr => {127, 0, 0, 1}, port => -1}}, {inet, #{family => inet, port => foo}},
        {inet6, #{family => inet6}}, {inet6, #{family => inet6, addr => loopback}}, {inet6, #{family => inet6, addr => {0, 0, 0, 0, 0, 0, 0, 1}, scope_id => 0, flowinfo => 0}}, {inet6, #{family => inet6, addr => loopback, scope_id => 1}}, {inet6, #{family => inet6, addr => loopback, flowinfo => 5}}, {inet6, #{family => inet6, addr => loopback, scope_id => foo}}, {inet6, #{family => inet6, addr => {0, 0, 0, 0, 0, 0, 0, 65536}}}, {inet6, #{family => inet6, addr => {127, 0, 0, 1}}}, {inet, #{family => inet6, addr => any}}, {inet6, #{family => inet, addr => loopback}}, {inet, #{family => local, path => "nosuchdir/x"}}, {local, #{family => local, path => "nosuchdir/x"}}, {local, #{family => local, path => ""}}, {local, #{family => local, path => lists:duplicate(103, $a)}}, {local, #{family => local, path => lists:duplicate(104, $a)}}, {local, #{family => local, path => "/" ++ lists:duplicate(200, $a)}}, {inet, #{family => unspec}}, {inet, #{family => unspec, addr => <<1, 2, 3>>}}, {inet, #{family => 2, addr => <<0, 0, 127, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0, 0>>}}, {inet, #{family => 2, addr => <<0, 0, 127, 0, 0, 1>>}}, {inet, #{family => 99, addr => <<0, 0, 127, 0, 0, 1>>}}, {inet, #{family => 2, addr => binary:copy(<<0>>, 300)}}, {inet, #{family => foo}}, {inet, #{family => foo, addr => any}}, {inet, #{family => 70000, addr => <<>>}}]] end},
    {local, fun() -> F1 = path(), F2 = path(), file:delete(F2), {S1, N1} = bound(local, dgram, default, #{family => local, path => F1}), S2 = sock(local, dgram, default), ?S({N1, prim_socket:sockname(S2), prim_socket:peername(S2)}), ?S(sendto(S2, <<"hi">>, N1, [], r())), ?S(prim_socket:recvfrom(S1, 0, [], r())), ok = prim_socket:bind(S2, #{family => local, path => F2}), ?S(sendto(S2, <<"hi">>, N1, [], r())), ?S(prim_socket:recvfrom(S1, 0, [], r())), ?S(sendmsg(S2, #{addr => N1, iov => [<<"a">>, <<"b">>]}, [], r(), [<<"a">>, <<"b">>])), ?S(prim_socket:recvmsg(S1, 0, 0, [], r())), ?S(prim_socket:connect(S2, r(), N1)), ?S(prim_socket:peername(S2)), ?S(send(S2, <<"x">>, [], r())), ?S(st(S2)), ?S(prim_socket:connect(S2, r(), #{family => unspec})), ?S(prim_socket:peername(S2)), ?S(st(S2)), file:delete(F1), file:delete(F2) end},
    {locals, fun() -> F1 = path(), {L, N} = bound(local, stream, default, #{family => local, path => F1}), ok = prim_socket:listen(L, 3), S = sock(local, stream, default), ?S(prim_socket:connect(S, r(), N)), {ok, A} = prim_socket:accept(L, r()), ?S([st(S), st(A)]), ?S([prim_socket:sockname(S), prim_socket:peername(S), prim_socket:sockname(A), prim_socket:peername(A)]), ?S(send(S, <<"abc">>, [], r())), ?S(prim_socket:recvfrom(A, 0, [], r())), ?S(send(A, <<"abc">>, [], r())), ?S(prim_socket:recvmsg(S, 0, 0, [], r())), file:delete(F1) end},
    %% The short recvmsg without input flags tests truncation. With input
    %% trunc, Linux reports the whole datagram length, so give it all five bytes.
    {udp, fun() -> {A, NA} = u4(), {B, NB} = u4(), ?S({maps:get(port, NA) > 0}), ?S(sendto(A, <<"hello">>, NB, [], r())), ?S(prim_socket:recvmsg(B, 0, 0, [], r())), sendto(A, <<"hello">>, NB, [], r()), ?S(prim_socket:recvmsg(B, 2, 0, [], r())), sendto(A, <<"hello">>, NB, [], r()), ?S(prim_socket:recvfrom(B, 2, [], r())), sendto(A, <<"hello">>, NB, [], r()), ?S(prim_socket:recv(B, 2, [], r())), sendto(A, <<"hello">>, NB, [], r()), ?S(prim_socket:recvfrom(B, 2, [peek], r())), ?S(prim_socket:recvmsg(B, 5, 0, [trunc], r())), ?S(prim_socket:recv(B, 0, [], r())),
        ?S(sendto(A, <<>>, NB, [], r())), ?S(prim_socket:recvmsg(B, 0, 0, [], r())), sendto(A, <<>>, NB, [], r()), ?S(prim_socket:recvfrom(B, 0, [], r())), sendto(A, <<>>, NB, [], r()), ?S(prim_socket:recv(B, 0, [], r())), sendto(A, <<>>, NB, [], r()), ?S(prim_socket:recv(B, 5, [], r())), ?S(cn(B)),
        ?S(send(A, <<"a">>, [], r())), ?S(sendto(A, binary:copy(<<0>>, 70000), NB, [], r())), ?S(sendto(A, <<"a">>, #{family => inet6, addr => loopback, port => 5}, [], r())), ?S(sendto(A, <<"a">>, #{family => inet, addr => foo, port => 5}, [], r())), ?S(sendto(A, foo, NB, [], r())), ?S(sendto(A, <<"a">>, NB, [foo], r())), ?S(sendto(A, <<"a">>, NB, [4], r())), ?S(prim_socket:connect(A, r(), NB)), ?S(st(A)), ?S(send(A, <<"a">>, [], r())), ?S(sendto(A, <<"a">>, NB, [], r())), ?S(cn(A)), ?S(prim_socket:connect(A, r(), NB)), ?S(prim_socket:connect(A, r(), #{family => unspec})), ?S(prim_socket:peername(A)), ?S(st(A)) end},
    {msg, fun() -> {A, _} = u4(), {B, NB} = u4(), S = fun(M) -> sendmsg(A, M, [], r(), maps:get(iov, M, [])) end, ?S(S(#{addr => NB, iov => [<<"a">>, <<>>, <<"b">>]})), ?S(S(#{iov => [<<"a">>]})), ?S(S(#{addr => NB})), ?S(S(#{addr => NB, iov => []})), ?S(S(#{addr => NB, iov => [foo]})), ?S(S(#{addr => NB, iov => [<<"a">>, "b"]})), ?S(S(#{addr => NB, iov => [<<"a">> | <<"b">>]})), ?S(S(#{addr => NB, iov => foo})), ?S(S(#{addr => NB, iov => [<<"a">>], foo => bar, flags => [x]})), ?S(S(#{addr => foo, iov => [<<"a">>]})), ?S(S(#{addr => #{family => inet, addr => foo}, iov => [<<"a">>]})),
        C = fun(X) -> S(#{addr => NB, iov => [<<"a">>], ctrl => X}) end, ?S(C([])), ?S(C(foo)), [?S({X, C([X])}) || X <- [#{level => ip, type => tos, data => <<1>>}, #{level => ip, type => tos, value => mincost}, #{level => ip, type => tos, value => 5}, #{level => ip, type => ttl, value => 5}, #{level => ip, type => ttl, data => <<5:32/native>>}, #{level => ip, type => foo, data => <<5:32/native>>}, #{level => ip, type => 3, data => <<5:32/native>>}, #{level => ip, type => 3, value => 5}, #{level => socket, type => rights, data => <<5:32/native>>}, #{level => socket, type => timestamp, value => 5}, #{level => socket, type => 1, data => <<>>}, #{level => foo, type => 1, data => <<>>}, #{level => 0, type => 1, data => <<>>}, #{level => ip}, #{level => ip, type => tos}, #{type => tos, data => <<1>>}, foo, #{level => ip, type => pktinfo, data => <<0:96>>}, #{level => ip, type => recvif, value => 5}]], B end},
    {ctrl, fun() -> {A, NA} = u4(), {B, NB} = u4(), [ok = prim_socket:setopt(B, O, true) || O <- [{ip, recvtos}, {ip, recvttl}, {ip, recvif}, {ip, recvdstaddr}, {ip, pktinfo}, {socket, timestamp}]], [begin sendto(A, <<"hello">>, NB, [], r()), ?S({Z, ctrl(prim_socket:recvmsg(B, 0, Z, [], r()))}) end || Z <- [0, 1, 12, 16, 20, 40, 60, 80, 100, 200, 300]], ok = prim_socket:setopt(A, {ip, tos}, mincost), ok = prim_socket:setopt(A, {ip, ttl}, 7), sendto(A, <<"hello">>, NB, [], r()), ?S(ctrl(prim_socket:recvmsg(B, 0, 0, [], r()))), NA end},
    {ctrl6, fun() -> {A, _} = u6(), {B, NB} = u6(), [ok = prim_socket:setopt(B, O, true) || O <- [{ipv6, recvtclass}, {socket, timestamp}]], sendto(A, <<"hello">>, NB, [], r()), ?S(ctrl(prim_socket:recvmsg(B, 0, 0, [], r()))), ok = prim_socket:setopt(A, {ipv6, tclass}, 5), sendto(A, <<"hello">>, NB, [], r()), ?S(ctrl(prim_socket:recvmsg(B, 0, 0, [], r()))), ?S(sendmsg(A, #{addr => NB, iov => [<<"a">>], ctrl => [#{level => ipv6, type => tclass, value => 7}]}, [], r(), [<<"a">>])), ?S(ctrl(prim_socket:recvmsg(B, 0, 0, [], r()))), ?S(sendmsg(A, #{addr => NB, iov => [<<"a">>], ctrl => [#{level => ipv6, type => hoplimit, value => 7}]}, [], r(), [<<"a">>])) end},
    {rights, fun() -> F1 = path(), {L, N} = bound(local, stream, default, #{family => local, path => F1}), ok = prim_socket:listen(L, 3), S = sock(local, stream, default), prim_socket:connect(S, r(), N), {ok, A} = prim_socket:accept(L, r()), {ok, FD} = prim_socket:getopt(L, {otp, fd}), file:delete(F1), ?S(sendmsg(S, #{iov => [<<"x">>], ctrl => [#{level => socket, type => rights, data => <<FD:32/native>>}]}, [], r(), [<<"x">>])), ?S(case prim_socket:recvmsg(A, 0, 0, [], r()) of {ok, #{ctrl := [#{data := <<F:32/native>>} = C]} = M} -> {F =/= FD, M#{ctrl := [C#{data := x}]}}; X -> X end) end},
    {oob, fun() -> {C, A} = pair(), ?S(send(C, <<"abc">>, [oob], r())), z(10), ?S(prim_socket:ioctl(A, atmark)), ?S(prim_socket:ioctl(A, nread)), ?S(prim_socket:recvmsg(A, 0, 0, [], r())), ?S(prim_socket:ioctl(A, atmark)), ?S(prim_socket:recvmsg(A, 0, 0, [oob], r())), ?S(prim_socket:recv(A, 0, [oob], r())) end},
    {open, fun() -> [?S({X, t(fun() -> {D, T, P} = X, case prim_socket:open(D, T, P, #{}) of {ok, S} -> inf(S); E -> E end end)}) || X <- [{inet, stream, 0}, {inet, stream, 17}, {inet, dgram, 0}, {inet, dgram, 6}, {inet, raw, 1}, {inet, raw, 0}, {inet, seqpacket, 0}, {inet, rdm, 0}, {inet, foo, 0}, {foo, stream, 0}, {unspec, stream, 0}, {2, 1, 0}, {2, 1, 6}, {30, 2, 17}, {1, 1, 0}, {99, 1, 0}, {2, 99, 0}, {inet, stream, 5000}, {inet, stream, -1}, {inet, stream, 1 bsl 40}, {inet, stream, sctp}, {inet, stream, nosuch}, {inet, stream, 'TCP'}, {inet, stream, default}, {inet, stream, {raw, 6}}, {inet, stream, "x"}, {local, seqpacket, 0}, {local, dgram, 5}, {inet6, stream, tcp}, {17, 3, 0}, {inet, dgram, icmp}, {inet6, dgram, 'ipv6-icmp'}]],
        [?S({O, t(fun() -> case prim_socket:open(inet, stream, tcp, O) of {ok, S} -> [element(2, prim_socket:getopt(S, {otp, X})) || X <- [debug, use_registry]]; E -> E end end)}) || O <- [#{debug => foo}, #{use_registry => false}, #{use_registry => 5}, #{netns => "x"}, #{foo => bar}]] end},
    {fd, fun() -> S = sock(inet, stream, tcp), {ok, F} = prim_socket:getopt(S, {otp, fd}), O = fun(X) -> case prim_socket:open(F, X) of {ok, N} -> {inf(N), element(2, prim_socket:getopt(N, {otp, fd})) =:= F, prim_socket:close(N), prim_socket:finalize_close(N)}; E -> E end end,
        ?S(O(#{})), ?S(O(#{domain => inet, dup => true})), ?S(O(#{domain => inet, type => stream, protocol => tcp})), ?S(O(#{domain => inet6})), ?S(O(#{domain => foo})), ?S(O(#{domain => inet, type => foo})), ?S(O(#{domain => inet, type => dgram})), ?S(O(#{domain => inet, protocol => udp})), ?S(O(#{domain => inet, protocol => 5})), ?S(prim_socket:open(-1, #{domain => inet})), ?S(prim_socket:open(9999, #{domain => inet})), ?S(prim_socket:open(foo, #{})), ?S(prim_socket:open(1 bsl 40, #{})), {C, A} = pair(), {ok, FA} = prim_socket:getopt(A, {otp, fd}), ?S(begin {ok, X} = prim_socket:open(FA, #{domain => inet, dup => false}), {inf(X), element(2, prim_socket:getopt(X, {otp, fd})) =:= FA} end), {ok, L} = prim_socket:open(inet, stream, tcp, #{}), ok = prim_socket:bind(L, lo()), ok = prim_socket:listen(L, 3), {ok, FL} = prim_socket:getopt(L, {otp, fd}), ?S(begin {ok, X} = prim_socket:open(FL, #{domain => inet}), inf(X) end), {ok, U} = prim_socket:open(local, dgram, 0, #{}), {ok, FU} = prim_socket:getopt(U, {otp, fd}), ?S(begin {ok, X} = prim_socket:open(FU, #{domain => local}), {inf(X), prim_socket:info(X)} end), C end},
    {native, fun() -> S = sock(inet, stream, tcp), [?S({O, Sp, prim_socket:getopt_native(S, O, Sp)}) || O <- [{socket, 4}, {socket, 128}, {ip, 3}, {0, 3}, {socket, type}, {socket, nosuch}, {foo, 5}, {65535, 4}, {6, 1}, {socket, 9999}], Sp <- [integer, boolean, 4, 0, 1, 8, <<1, 2>>, <<1, 0, 0, 0, 0, 0, 0, 0>>, foo]],
        [?S({O, V, prim_socket:setopt_native(S, O, V), t(fun() -> prim_socket:getopt_native(S, {socket, 4}, integer) end)}) || O <- [{socket, 4}, {socket, reuseaddr}, {ip, 3}, {foo, 3}, {socket, 9999}], V <- [1, 0, true, false, <<1, 0, 0, 0>>, <<1>>, <<>>, foo, 1 bsl 40, "ab"]] end},
    {tos, fun() -> S = sock(inet, dgram, udp), [?S({V, prim_socket:setopt(S, {ip, tos}, V), prim_socket:getopt(S, {ip, tos})}) || V <- [lowdelay, throughput, reliability, mincost, default, 255, 256, le, cs0, cs1, cs2, cs3, cs4, cs5, cs6, cs7, af11, af12, af13, af21, af22, af23, af31, af32, af33, af41, af42, af43, ef, va, 'voice-admit', lowcost, #{tos => default, precedence => 1}, #{tos => mincost}, #{precedence => routine}, #{tos => default, precedence => priority}, #{tos => default, precedence => immediate}, #{tos => default, precedence => flash}, #{tos => default, precedence => 'flash-override'}, #{tos => default, precedence => 'flash_override'}, #{tos => default, precedence => flashoverride}, #{tos => default, precedence => 'critic-ecp'}, #{tos => default, precedence => critic_ecp}, #{tos => default, precedence => 'internetwork-control'}, #{tos => default, precedence => internetcontrol}, #{tos => default, precedence => 'network-control'}, #{tos => default, precedence => netcontrol}, #{tos => default, precedence => 8}, #{tos => 7, precedence => 7}, #{tos => 16, precedence => 7}, #{dscp => cs1}, #{dscp => 5}, #{native => 77}, #{tos => foo, precedence => 1}, #{tos => 3, precedence => 1, foo => 1}]] end},
    {tosall, fun() -> S = sock(inet, dgram, udp), ?S([{N, begin ok = prim_socket:setopt(S, {ip, tos}, N), {ok, X} = prim_socket:getopt(S, {ip, tos}), X end} || N <- lists:seq(0, 255)]) end},
    %% Flags that there are not make the BEAM itself crash now and then.
    {ioctl, fun() -> S = sock(inet, dgram, udp), {ok, #{} = _} = {ok, #{}}, ?S(case prim_socket:ioctl(S, gifconf) of {ok, L} -> [X || X = #{name := "lo0"} <- L]; X -> X end), [?S({R, prim_socket:ioctl(S, R, "lo0")}) || R <- [gifaddr, gifbrdaddr, gifdstaddr, gifflags, gifmtu, gifnetmask, gifhwaddr, gifindex, giftxqlen, gifmap, gifname, atmark, nread, sifmtu]], [?S({R, prim_socket:ioctl(S, R, "nosuch")}) || R <- [gifaddr, gifflags]], [?S({V, t(fun() -> prim_socket:ioctl(S, gifflags, V) end)}) || V <- [foo, 5, <<"lo0">>, "", lists:duplicate(20, $a), [0], [300]]], ?S([prim_socket:ioctl(S, R) || R <- [nread, atmark, gifaddr, foo, 12345, nwrite, nspace]]), [?S({A, B, C, t(fun() -> prim_socket:ioctl(S, A, B, C) end)}) || {A, B, C} <- [{sifflags, "lo0", #{up => true}}, {sifflags, "lo0", #{}}, {sifflags, "lo0", foo}, {sifmtu, "lo0", 1500}, {sifmtu, "lo0", foo}, {sifaddr, "lo0", #{family => inet, addr => {127, 0, 0, 1}, port => 0}}, {sifaddr, "lo0", foo}, {sifbrdaddr, "lo0", #{family => inet, addr => {127, 0, 0, 1}, port => 0}}, {sifdstaddr, "lo0", #{family => inet, addr => {127, 0, 0, 1}, port => 0}}, {gifaddr, "lo0", 1}, {siftxqlen, "lo0", 1}]], ?S([t(fun() -> prim_socket:ioctl(S, 5, on) end), t(fun() -> prim_socket:ioctl(S, 5) end)]), prim_socket:close(S), ?S([prim_socket:ioctl(S, nread), prim_socket:ioctl(S, gifconf), prim_socket:ioctl(S, gifmtu, "lo0")]) end},
    {select_read, fun() -> {C, A} = pair(), ?S(prim_socket:setopt(A, {otp, select_read}, true)), send(C, <<"hello">>, [], r()), z(10), [R1, R2, R3] = [r(), r(), r()], ?S(prim_socket:recv(A, 3, [], R1)), ?S(st(A)), ?S(fl()), ?S(prim_socket:recv(A, 0, [], R2)), ?S(st(A)), ?S(fl()), ?S(prim_socket:recv(A, 0, [], zero)), send(C, <<"hello">>, [], r()), z(10), ?S(fl()), ?S(prim_socket:recvmsg(A, 0, 0, [], R3)), ?S(st(A)), send(C, <<"hello">>, [], r()), z(10), ?S(fl()), ?S(prim_socket:recv(A, 2, [], zero)), ?S(prim_socket:recvfrom(A, 0, [], R1)), ?S(st(A)), ?S(prim_socket:cancel(A, recvfrom, R1)), ?S(st(A)) end},
    {partial, fun() -> {C, A} = pair(), R1 = r(), send(C, <<"hello">>, [], r()), z(10), ?S(prim_socket:recv(A, 10, [], R1)), ?S(st(A)), ?S(prim_socket:recv(A, 10, [], zero)), send(C, <<"hello">>, [], r()), z(10), ?S(prim_socket:recv(A, 10, [], zero)), ?S(fl()), ok = prim_socket:setopt(A, {otp, rcvbuf}, 4), send(C, <<"hello">>, [], r()), z(10), ?S(prim_socket:recv(A, 0, [], R1)), ?S(prim_socket:recv(A, 0, [], R1)), send(C, <<"hell">>, [], r()), z(10), ?S(prim_socket:recv(A, 0, [], R1)), ?S(prim_socket:recv(A, 0, [], R1)), send(C, <<"hello hello">>, [], r()), z(10), ?S(prim_socket:recv(A, 6, [], R1)), ?S(prim_socket:recvmsg(A, 0, 0, [], R1)), send(C, <<"hello hello">>, [], r()), z(10), ?S(cn(A)), ok = prim_socket:setopt(A, {otp, rcvbuf}, {3, 4}), [?S(prim_socket:recv(A, 0, [], zero)) || _ <- lists:seq(1, 6)], ?S(cn(A)), send(C, <<"hello hello">>, [], r()), prim_socket:shutdown(C, write), z(10), ?S(prim_socket:recv(A, 100, [], R1)), ?S(prim_socket:recv(A, 100, [], R1)) end},
    {shut, fun() -> {C, A} = pair(), P = new(), Q = new(), [R1, R2, R3] = [r(), r(), r()], on(P, fun() -> prim_socket:recv(A, 0, [], R1) end), on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end), prim_socket:recv(A, 0, [], R3), ?S(prim_socket:shutdown(A, read)), ?S(fl(P)), ?S(fl(Q)), ?S(on(P, fun() -> prim_socket:recv(A, 0, [], R1) end)), ?S(fl(P)), ?S(fl(Q)), ?S(fl()), ?S(st(A)), ?S(on(Q, fun() -> prim_socket:recv(A, 0, [], R2) end)), ?S(prim_socket:shutdown(A, read_write)), ?S(prim_socket:shutdown(A, write)), ?S(prim_socket:shutdown(A, 5)), ?S(prim_socket:shutdown(A, foo)), ?S(send(C, <<"x">>, [], R1)), U = sock(inet, stream, tcp), ?S(prim_socket:shutdown(U, read)) end},
    {peerclosed, fun() -> {C, A} = pair(), P = new(), [R1, R2] = [r(), r()], on(P, fun() -> prim_socket:recv(A, 0, [], R1) end), prim_socket:recv(A, 0, [], R2), prim_socket:close(C), prim_socket:finalize_close(C), ?S(fl(P)), ?S(fl()), ?S(on(P, fun() -> prim_socket:recvmsg(A, 0, 0, [], R1) end)), ?S(fl()), ?S(prim_socket:recv(A, 0, [], R2)), ?S(cn(A)) end},
    {reset, fun() -> {C, A} = pair(), P = new(), [R1, R2] = [r(), r()], on(P, fun() -> prim_socket:recv(A, 0, [], R1) end), prim_socket:recv(A, 0, [], R2), ok = prim_socket:setopt(C, {socket, linger}, #{onoff => true, linger => 0}), prim_socket:close(C), ?S(prim_socket:finalize_close(C)), ?S(fl(P)), ?S(on(P, fun() -> prim_socket:recv(A, 0, [], R1) end)), ?S(fl()), ?S(prim_socket:recv(A, 0, [], R2)), ?S(send(A, <<"a">>, [], R2)), ?S(cn(A)) end},
    {tos_s7, fun() -> S = sock(inet, dgram, udp), ?S([{N, begin ok = prim_socket:setopt(S, {ip, tos}, N), {ok, X} = prim_socket:getopt(S, {ip, tos}), case X of #{dscp := D} -> D; _ -> X end end} || N <- lists:seq(0, 255), case catch maps:is_key(dscp, element(2, prim_socket:getopt(S, {ip, tos}))) of true -> N rem 4 =:= 0; _ -> true end]) end},
    %% What comes in parts is counted from the last answer that was all, whoever got that and by which function.
    {part_after_part, fun() -> {C, A} = pair(), ok = prim_socket:setopt(A, {otp, rcvbuf}, {3, 4}), send(C, binary:copy(<<"abcdefg">>, 20), [], r()), z(20),
        [?S({X, prim_socket:F(A, N, [], zero), cn(A)}) || {X, F, N} <- [{1, recv, 0}, {2, recv, 0}, {3, recvfrom, 0}, {4, recv, 0}, {5, recv, 3}, {6, recv, 0}, {7, recv, 0}, {8, recv, 0}, {9, recv, 0}, {10, recv, 7}, {11, recv, 0}, {12, recv, 100}, {13, recv, 0}]],
        send(C, <<"abcdefghi">>, [], r()), z(20), [?S({X, prim_socket:recvmsg(A, N, 0, [], zero), cn(A)}) || {X, N} <- [{1, 5}, {2, 0}]], [?S({X, prim_socket:recv(A, 0, [], zero), cn(A)}) || X <- [3, 4]] end},
    {partial_counts, fun() -> {C, A} = pair(), R1 = r(), S = fun(X) -> send(C, X, [], make_ref()), z(10) end, Q = fun(F) -> ?S({F(), cn(A)}) end,
        S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 10, [], R1) end), S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 10, [], zero) end), S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 5, [], R1) end), S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), ok = prim_socket:setopt(A, {otp, rcvbuf}, 5), S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 10, [], R1) end), Q(fun() -> prim_socket:recv(A, 10, [], R1) end), S(<<"hello hello!">>), Q(fun() -> prim_socket:recv(A, 12, [], R1) end), Q(fun() -> prim_socket:recv(A, 12, [], R1) end),
        ok = prim_socket:setopt(A, {otp, rcvbuf}, {2, 5}), S(<<"hello hello!">>), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), Q(fun() -> prim_socket:recv(A, 0, [], R1) end), S(<<"hello">>), Q(fun() -> prim_socket:recv(A, 0, [], zero) end), S(<<"hel">>), Q(fun() -> prim_socket:recv(A, 0, [], zero) end),
        S(<<"hello">>), prim_socket:shutdown(C, write), z(10), Q(fun() -> prim_socket:recv(A, 0, [], zero) end), Q(fun() -> prim_socket:recv(A, 0, [], zero) end) end},
    {write_counts, fun() -> {C, A} = pair(), R1 = r(), B = binary:copy(<<0>>, 3000000), prim_socket:setopt(A, {socket, sndbuf}, 4096), prim_socket:setopt(C, {socket, rcvbuf}, 4096), X = send(A, B, [], R1), Y = case X of {select, RB, _} -> byte_size(RB); {ok, RB} -> byte_size(RB); _ -> X end, z(30), F = fl(), CN = cn(A), ?S({element(1, X), is_integer(Y), maps:get(write_byte, CN) =:= byte_size(B) - Y, maps:get(write_pkg_max, CN) =:= maps:get(write_byte, CN), maps:without([write_byte, write_pkg_max], CN), length(F)}),
        X2 = send(A, B, [], R1), ?S({case X2 of {T, _} -> T; {T, _, _} -> T end, maps:without([write_byte, write_pkg_max], cn(A))}), ?S(begin V = sendv(A, [B, B], R1), {element(1, V), tuple_size(V)} end) end},
    {connect_again, fun() -> N = #{family => inet, addr => {127, 0, 0, 2}, port => 9}, C = sock(inet, stream, tcp), P = new(), [R1, R2] = [r(), r()], ?S(prim_socket:connect(C, R1, N)), ?S(prim_socket:connect(C, R2, N)), ?S(st(C)), ?S(prim_socket:connect(C)), ?S(on(P, fun() -> prim_socket:connect(C, R2, N) end)), ?S(prim_socket:cancel(C, connect, R2)), ?S(prim_socket:cancel(C, connect, R1)), ?S(st(C)), ?S(send(C, <<"a">>, [], R1)), ?S(prim_socket:recv(C, 0, [], R1)), ?S(fl()), ?S(prim_socket:connect(sock(inet, stream, tcp), foo, N)) end},
    {connector_dies, fun() -> N = #{family => inet, addr => {127, 0, 0, 2}, port => 9}, C = sock(inet, stream, tcp), P = new(), R1 = r(), ?S(on(P, fun() -> prim_socket:connect(C, R1, N) end)), ?S(st(C)), ?S(stop_connector(P, C)), ?S(prim_socket:connect(C, R1, N)) end},
    {cmsg, fun() -> {A, _} = u4(), {_, NB} = u4(), C = fun(X) -> case sendmsg(A, #{addr => NB, iov => [<<"a">>], ctrl => [X]}, [], r(), [<<"a">>]) of {error, {invalid, {msg, ctrl, _}}} -> bad_ctrl; Y -> Y end end, [?S({X, C(X)}) || Lv <- [ip, ipv6, socket, tcp, udp, 0, 41, 77], Ty <- [tos, recvtos, ttl, recvttl, pktinfo, origdstaddr, recvdstaddr, recvif, hoplimit, tclass, timestamp, timestampns, credentials, rights, foo, -1, 1 bsl 40], X <- [#{level => Lv, type => Ty, value => V} || V <- [5, lowdelay, true]] ++ [#{level => Lv, type => Ty, data => <<5:32/native>>}]] end},
    {many, fun() -> {S1, N1} = u4(), {S2, N2} = u4(), ?S(prim_socket:bind(S1, N1)), ?S(prim_socket:bind(S2, N1)), ?S(st(S2)), S3 = sock(inet, stream, tcp), ?S(prim_socket:listen(S3, 1)), ?S(element(1, prim_socket:sockname(S3))), ?S(st(S3)), ?S(prim_socket:listen(S1, 3)), ?S([t(fun() -> prim_socket:F(foo) end) || F <- [close, sockname, peername, finalize_close, connect]]), ?S(prim_socket:listen(foo, 1)), ?S(prim_socket:recv(foo, 0, [], zero)), ?S(prim_socket:recv(S1, foo, [], zero)), ?S(prim_socket:recv(S1, -1, [], zero)), ?S(prim_socket:recv(S1, 1 bsl 70, [], zero)), ?S(prim_socket:recvmsg(S1, 5, foo, [], zero)), ?S(prim_socket:info(foo)), ?S(prim_socket:nif_info(make_ref())), N2 end},
    {sendfile, fun() -> F = path(), ok = file:write_file(F, <<"hello world">>), {ok, D} = file:open(F, [read, raw, binary]), {file_descriptor, prim_file, #{handle := H}} = D, {C, A} = pair(), R1 = r(), ?S(prim_socket:sendfile(C, H, 0, 0, R1)), z(10), ?S(prim_socket:recv(A, 0, [], zero)), ?S(prim_socket:sendfile(C, H, 6, 0, R1)), ?S(prim_socket:sendfile(C, 0, 5, R1)), z(10), ?S(prim_socket:recv(A, 0, [], zero)), ?S(prim_socket:sendfile(C, H, 2, 3, R1)), z(10), ?S(prim_socket:recv(A, 0, [], zero)), ?S(prim_socket:sendfile(C, H, 50, 3, R1)), ?S(prim_socket:sendfile(C, H, 6, 300, R1)), ?S(prim_socket:sendfile(C, H, -1, 3, R1)), ?S(prim_socket:sendfile(C, H, 0, -3, R1)), ?S(prim_socket:sendfile(C, foo, 0, 0, R1)), ?S(prim_socket:sendfile(C, make_ref(), 0, 0, R1)), ?S(prim_socket:sendfile(C, 0, 0, R1)), ?S(maps:without([], prim_socket:info(C))), ?S(prim_socket:sendfile_deferred_close(C)), {U, _} = u4(), ?S(prim_socket:sendfile(U, H, 0, 0, R1)), ok = file:close(D), ?S(prim_socket:sendfile(C, H, 0, 0, R1)), ?S(fl()), prim_socket:close(C), ?S(prim_socket:sendfile(C, H, 0, 0, R1)), file:delete(F) end},
    {bigfile, fun() ->
        F = path(), ok = file:write_file(F, binary:copy(<<"0123456789">>, 300000)),
        {ok, D} = file:open(F, [read, raw, binary]), {file_descriptor, prim_file, #{handle := H}} = D,
        {C, A} = pair(), R1 = r(),
        prim_socket:setopt(C, {socket, sndbuf}, 4096), prim_socket:setopt(A, {socket, rcvbuf}, 4096),
        X = prim_socket:sendfile(C, H, 0, 0, R1),
        ?S({element(1, X), is_integer(element(2, X)), 0 < element(2, X) andalso element(2, X) < 3000000}),
        ?S(st(C)), P = new(),
        ?S(on(P, fun() -> send(C, <<"a">>, [], R1) end)),
        ?S(on(P, fun() -> prim_socket:sendfile(C, H, 0, 0, R1) end)),
        Reply = t(fun() -> prim_socket:close(C) end), Mine = fl(), Queued = fl(P),
        trace_closes(bigfile, {C, A, H, R1, Reply, Mine, Queued}),
        {Ready, Aborts, Writer} = bigfile_close(C, A, H, R1, Reply, Mine, Queued),
        noted(Ready), noted(length(Aborts)), noted(Writer), file:delete(F) end},
    {acc_counts, fun() -> {L, N} = listener(), R = r(), P = new(), A = fun() -> ?S({case t(fun() -> prim_socket:accept(L, R) end) of {ok, _} -> ok; X -> X end, acn(L)}) end, Co = fun() -> C = sock(inet, stream, tcp), prim_socket:connect(C, make_ref(), N), z(10), C end, A(), A(), Co(), A(), A(), A(), Co(), A(), Co(), A(), A(), ?S(on(P, fun() -> prim_socket:accept(L, R) end)), ?S(acn(L)), ?S(prim_socket:cancel(L, accept, R)), ?S(acn(L)), ?S(on(P, fun() -> prim_socket:accept(L, R) end)), ?S(acn(L)) end},
    {inherit, fun() -> {L, N} = listener(#{use_registry => false}), [ok = prim_socket:setopt(L, {otp, O}, V) || {O, V} <- [{rcvbuf, 77}, {rcvctrlbuf, 78}, {sndctrlbuf, 79}, {meta, hello}, {select_read, true}, {iow, true}]], C = sock(inet, stream, tcp), prim_socket:connect(C, r(), N), z(10), {ok, A} = prim_socket:accept(L, r()), ?S([prim_socket:getopt(A, {otp, O}) || O <- [rcvbuf, rcvctrlbuf, sndctrlbuf, meta, select_read, iow, use_registry, debug, domain]]) end},
    {newer, fun() -> {S, N} = u4(), [?S({F, t(fun() -> apply(prim_socket, F, As) end)}) || {F, As} <- [{bind, [S, [N], add]}, {bind, [S, [N], foo]}, {connect, [S, r(), [N]]}, {peeloff, [S, 1]}, {sendmmsg, [S, [#{addr => N, iov => [<<"a">>]}], [], r()]}, {sendmmsg, [S, [], [], r()]}, {recvmmsg, [S, 2, 0, 0, [], zero]}, {recvmmsg, [S, 0, 0, 0, [], zero]}, {socknames, [S, 1]}, {peernames, [S, 1]}, {getopt, [S, {socket, type}, 5]}, {getopt, [S, {ip, tos}, foo]}]] end},
    {mmsg, fun() -> {A, _} = u4(), {B, NB} = u4(), case erlang:function_exported(prim_socket, sendmmsg, 4) of true -> ?S(prim_socket:sendmmsg(A, [#{addr => NB, iov => [<<"a">>]}, #{addr => NB, iov => [<<"b">>, <<"c">>]}], [], r())), z(10), ?S(prim_socket:recvmmsg(B, 5, 0, 0, [], zero)), ?S(prim_socket:recvmmsg(B, 5, 0, 0, [], zero)), ?S(prim_socket:sendmmsg(A, [#{addr => NB, iov => [foo]}], [], r())), ?S({cn(A), cn(B)}); false -> no end end},
    {sendv, fun() -> {C, A} = pair(), R = r(), [?S({X, t(fun() -> sendv(A, X, R) end)}) || X <- [foo, [foo], [<<"a">>, foo], ["a"], [<<"a">> | <<"b">>], [<<>>], [<<>>, <<"a">>]]], L = [<<X>> || X <- lists:seq(0, 255)], M = L ++ L ++ L ++ L ++ [<<"tail">>], ?S(sendv(A, M, R)), z(10), ?S(byte_size(element(2, prim_socket:recv(C, 0, [], zero)))), ?S(sendmsg(A, #{iov => M}, [], R, M)), z(10), ?S(byte_size(element(2, prim_socket:recv(C, 0, [], zero)))), ?S(cn(A)), {U, NU} = u4(), ?S(sendmsg(U, #{iov => M, addr => NU}, [], R, M)), ?S(sendv(A, [<<"a">>], foo)), ?S(sendmsg(A, #{iov => [<<"a">>]}, [], foo, [<<"a">>])), ?S(sendto(U, <<"a">>, NU, [], foo)), ?S(sendmsg(A, #{}, [], R, [<<"a">>])) end},
    {flags, fun() -> {A, _} = u4(), {B, NB} = u4(), ok = prim_socket:setopt(B, {socket, timestamp}, true), sendto(A, <<"hello">>, NB, [], r()), z(10), ?S(prim_socket:recvmsg(B, 2, 5, [], r())), sendto(A, <<"hello">>, NB, [], r()), z(10), ?S(prim_socket:recvmsg(B, 2, 5, [peek], r())), ?S(prim_socket:recvmsg(B, 2, 5, [128], r())) end},
    {acc_max, fun() -> {C, A} = pair(), S = fun(X) -> send(C, X, [], make_ref()), z(10) end, ok = prim_socket:setopt(A, {otp, rcvbuf}, {5, 5}), R = fun() -> ?S({prim_socket:recv(A, 0, [], zero), cn(A)}) end, S(<<"hello">>), R(), R(), S(<<"hello!!">>), R(), R(), S(<<"hello">>), R(), S(<<"hey">>), ?S({prim_socket:recv(A, 3, [], zero), cn(A)}), S(<<"a">>), R(), S(<<"hello">>), R(), S(<<"hey">>), ?S({prim_socket:recvfrom(A, 3, [], zero), cn(A)}), S(<<"a">>), R() end},
    {wcounts, fun() -> {C, A} = pair(), R1 = r(), B = binary:copy(<<0>>, 100000), prim_socket:setopt(A, {socket, sndbuf}, 4096), prim_socket:setopt(C, {socket, rcvbuf}, 4096), W = fun W(I, T, Mx) -> X = send(A, B, [], R1), Y = case X of {select, RB, _} -> 100000 - byte_size(RB); {select, _} -> 0; ok -> 100000 end, T1 = T + Y, M1 = max(Mx, Y), CN = cn(A), ?S({element(1, X), Y > 0, Y < 100000, maps:get(write_byte, CN, 0) - T1, maps:get(write_pkg_max, CN, 0) - M1, maps:without([write_byte, write_pkg_max], CN)}), if I > 1 -> prim_socket:recv(C, 0, [], zero), z(5), W(I - 1, T1, M1); true -> ok end end, W(8, 0, 0) end},
    {sfcounts, fun() -> F = path(), ok = file:write_file(F, <<"hello world">>), {ok, D} = file:open(F, [read, raw, binary]), {file_descriptor, prim_file, #{handle := H}} = D, {C, _} = pair(), R1 = r(), K = fun(X0) -> X = case X0 of _ when is_function(X0) -> t(X0); _ -> X0 end, ?S({X, maps:filter(fun(N, _) -> lists:prefix("sendfile", atom_to_list(N)) end, maps:get(counters, prim_socket:info(C)))}) end, K(x), K(fun() -> prim_socket:sendfile(C, H, 0, 0, R1) end), K(fun() -> prim_socket:sendfile(C, H, 0, 5, R1) end), K(fun() -> prim_socket:sendfile(C, make_ref(), 0, 5, R1) end), K(fun() -> prim_socket:sendfile(C, 0, 5, R1) end), K(fun() -> prim_socket:sendfile(C, H, -1, 5, R1) end), K(fun() -> prim_socket:sendfile(C, H, 20, 5, R1) end), K(fun() -> prim_socket:sendfile_deferred_close(C) end), file:delete(F) end},
    {sfcont, fun() -> F = path(), ok = file:write_file(F, binary:copy(<<"0123456789">>, 300000)), {ok, D} = file:open(F, [read, raw, binary]), {file_descriptor, prim_file, #{handle := H}} = D, {C, A} = pair(), R1 = r(), prim_socket:setopt(C, {socket, sndbuf}, 4096), {select, N} = prim_socket:sendfile(C, H, 0, 0, R1), ok = file:close(D), Dr = fun Dr() -> case prim_socket:recv(A, 0, [], zero) of timeout -> ok; {_, _} -> Dr() end end, Dr(), z(10), ?S(fl() =/= []), Go = fun Go(At, I) -> case prim_socket:sendfile(C, At, 0, R1) of {select, M} -> Dr(), z(5), Go(At + M, I); select -> Dr(), z(5), Go(At, I); {ok, M} -> {ok, At + M}; X -> X end end, ?S(Go(N, 0)), ?S(prim_socket:sendfile(C, 0, 0, R1)), ?S(st(C)), file:delete(F) end},
    {setopts, fun() -> {S, _} = u4(), [?S({O, V, prim_socket:setopt(S, O, V)}) || {O, V} <- [{{ip, add_membership}, #{multiaddr => {224, 0, 0, 251}, interface => {127, 0, 0, 1}, foo => 1}}, {{ip, add_membership}, #{multiaddr => {224, 0, 0, 251}}}, {{ip, add_membership}, #{multiaddr => any, interface => any}}, {{ip, multicast_if}, loopback}, {{ip, multicast_if}, broadcast}, {{ip, multicast_if}, {1, 2, 3}}, {{ip, block_source}, #{multiaddr => {224, 0, 0, 251}, interface => {127, 0, 0, 1}, sourceaddr => any}}, {{socket, linger}, #{onoff => true, linger => foo}}, {{socket, linger}, #{onoff => true, linger => -1}}, {{socket, linger}, #{onoff => 1, linger => 1}}, {{socket, linger}, #{onoff => true, linger => 1, x => 1}}, {{socket, linger}, abort}, {{socket, bindtodevice}, "en0"}, {{socket, bindtodevice}, lists:duplicate(30, $a)}, {{otp, rcvbuf}, {0, 5}}, {{otp, rcvbuf}, {5, 0}}, {{otp, rcvbuf}, {5, 5, 5}}, {{otp, rcvbuf}, {1 bsl 40, 5}}, {{otp, rcvbuf}, {foo, 5}}, {{otp, rcvbuf}, 1 bsl 80}]] end},
    {net_names, fun() -> A4 = #{family => inet, addr => loopback, port => 80}, A6 = #{family => inet6, addr => loopback, port => 80}, [?S({F, prim_net:getnameinfo(A, F)}) || A <- [A4, A6], F <- [undefined, [], [numerichost], [numericserv], [numerichost, numericserv], [namereqd, numerichost], [dgram, numerichost], [nofqdn], [idn], [foo], foo, [numerichost | foo]]],
        [?S(prim_net:getnameinfo(A, [])) || A <- [#{family => local, path => "/tmp/x"}, #{family => inet, addr => foo}, #{family => foo}, #{addr => loopback, port => 1}]] end},
    {net_addresses, fun() -> [?S({H, S, prim_net:getaddrinfo(H, S)}) || {H, S} <- [{"localhost", undefined}, {"localhost", "http"}, {undefined, "http"}, {undefined, "80"}, {"127.0.0.1", "80"}, {"::1", undefined}, {"localhost", "nosuchservice"}, {"", undefined}, {[300], undefined}, {undefined, undefined}, {foo, "80"}, {"127.0.0.1", "99999"}]] end},
    %% The system hides hardware addresses from some programs. For a point-to-point interface OTP shows a destination that is not there.
    {net_interfaces, fun() -> {ok, L} = prim_net:getifaddrs(#{}), [?S(case maps:remove(dstaddr, X) of #{addr := #{family := link} = A} = Y -> Y#{addr := maps:remove(data, A)}; Y -> Y end) || X <- L], ?S(element(1, prim_net:getifaddrs(#{netns => "x"}))), ?S(prim_net:getifaddrs(foo)),
        [?S({N, prim_net:if_name2index(N)}) || N <- ["lo0", "nosuch", "", [300]]], [?S({N, prim_net:if_index2name(N)}) || N <- [1, 2, 0, 1000, -1, 1 bsl 40]], ?S(prim_net:if_names()) end},
    {net_services, fun() -> [?S({N, P, prim_net:getservbyname(N, P)}) || {N, P} <- [{"http", "tcp"}, {"http", "any"}, {"domain", "udp"}, {"nosuch", "tcp"}, {"http", "foo"}, {"", ""}, {[300], "tcp"}]], [?S({N, P, prim_net:getservbyport(N, P)}) || {N, P} <- [{80, "tcp"}, {80, "any"}, {53, "udp"}, {1, "foo"}, {65000, "tcp"}, {-1, "tcp"}, {70000, "tcp"}, {1 bsl 40, "tcp"}]] end},
    %% The order of the keys in this map depends on which atoms were loaded first.
    {net_others, fun() -> ?S(lists:sort(maps:to_list(prim_net:info()))), ?S(prim_net:gethostname()), ?S(prim_net:get_adapters_addresses(#{})), ?S(prim_net:get_interface_info(#{})), ?S(prim_net:get_if_entry(#{index => 1})), ?S(prim_net:get_ip_address_table(#{})), ?S(prim_net:debug(false)), ?S(prim_net:debug(foo)), ?S(prim_net:nif_command(#{})), ?S(prim_net:nif_command(#{command => foo, data => true})) end},
    %% The number of a network card is shown to old programs only.
    {interfaces, fun() -> S = sock(inet, dgram, udp), {ok, L} = prim_socket:ioctl(S, gifconf), [?S(case X of #{addr := #{family := link} = A} -> X#{addr := maps:remove(data, A)}; _ -> X end) || X <- L] end},
    {wrong_addresses, fun() -> {S, _} = u4(), To = fun(A) -> ?S({A, sendto(S, <<"a">>, A, [], r())}) end, [To(#{family => inet, addr => loopback, port => P}) || P <- [0, -1, 65536, 1 bsl 31, 1 bsl 32, 1 bsl 64, 1.0]], [To(#{family => inet6, addr => loopback, port => 5, flowinfo => P}) || P <- [0, -1, 1 bsl 31, 1 bsl 32]],
        [To(#{family => P, addr => <<1, 2, 3>>}) || P <- [0, -1, 2, 30, 1 bsl 31, 1 bsl 32]], To(#{family => 2}), To(#{family => 2, addr => foo}), [To(#{family => 2, addr => <<0:(8 * Z)>>}) || Z <- [14, 26, 27, 126, 127, 253, 254, 255, 256]] end},
    %% Every option there is, with values of every kind, also as bytes.
    {options, fun() -> [begin S = sock(D, T, default), [?S({O, prim_socket:getopt(S, O), [{V, prim_socket:setopt(S, O, V), prim_socket:getopt(S, O)} || O =/= {otp, fd}, V <- values(O)]}) || O <- every_option()] end || {D, T} <- [{inet, stream}, {inet, dgram}, {inet6, dgram}, {local, stream}]] end}
].

every_option() -> [{L, O} || {L, Os} <- [{L, Os} || {L, _, Os} <- prim_socket:nif_supports(options)], O <- [case X of {N, _} -> N; N -> N end || X <- Os]] ++ [{otp, O} || O <- [iow, rcvbuf, rcvctrlbuf, sndctrlbuf, fd, meta, use_registry, select_read, domain, foo]] ++ [{foo, bar}, foo, {tcp, 5}, {ip, foo}, {1000, 5}].
%% Debugging prints on OTP, and what is wrong in a way of its own for each kind is in other cases.
values({otp, debug}) -> [];
values({socket, debug}) -> [foo];
values(_) -> [true, false, 0, 1, -1, 5, 256, 100000, 1 bsl 31, 1 bsl 64, foo, "en", <<1:32/native>>, default, #{}, {1, 2}, [], abort, any, #{onoff => true, linger => 3}, #{multiaddr => {224, 0, 0, 251}, interface => any}].

%% ---- random steps

%% Two connected sockets and three processes that read from them, one of which is this one. Each has its turn at a socket after those that
%% came before it, and is only told to try again when that is so. What has come is asked of the system, and who will be told is known
%% from what has been answered, so nobody has to guess how long to wait.
steps_of(R) ->
    [erase(K) || {K, _} <- get(), K =:= k orelse is_tuple(K)],
    {Kind, S1} = pick([{inet, tcp}, {inet, tcp}, {inet6, tcp}, {local, default}, {inet, udp}, {inet6, udp}], R * 7919 + 1),
    {A, B} = Both = connected(Kind),
    Who = [me, new(), new()],
    State = #{A => {[], false}, B => {[], false}},
    {Lines, {Last, _}} = lists:mapfoldl(fun(I, {StateI, SI}) ->
        {S, SJ} = pick([A, B], SI),
        {W, SK} = pick(Who, SJ),
        {What, SL} = pick([send, send, send, send, recv, recv, recv, recv, recv, recvfrom, recvmsg, recvmsg, cancel, cancel_wrong, room, option, more], SK),
        put(said, []),
        {Next, SM} = one_step(What, S, if S =:= A -> B; true -> A end, W, StateI, SL),
        {{lists:concat(["bare_sockets:", What]), steps:number(R, I), lists:reverse(erase(said))}, {Next, SM}}
    end, {State, S1}, lists:seq(1, 96)),
    put(said, []),
    Routes = [begin
        Route = round_close(S),
        %% The other side is closed for whoever still waits there, and may have waited here as well. Nobody can ask whether one who has given up
        %% is still to be told that, so there is time for it.
        case maps:get(A, Last) of
            {[W | _], false} when S =:= B, element(2, Kind) =/= udp ->
                Mail = [hears(W, A) | case W of me -> fl(); _ -> fl(W) end],
                noted(checked_mail(Mail, Both));
            _ -> z(if S =:= B -> 50; true -> 10 end)
        end,
        Route
    end || S <- [B, A]],
    noted(checked_mail(fl(), Both)),
    [begin noted(checked_mail(fl(P), Both)), P ! stop end || P <- tl(Who)],
    trace_closes(R, Routes),
    [{"bare_sockets:pair", steps:number(R, 0), Kind} | Lines] ++ [{"bare_sockets:last", steps:number(R, 97), lists:reverse(erase(said))} || is_tuple(Both)].

%% A successful stop is either synchronous or completed by one specific
%% callback (socket:close/1). Only compare readiness to finalize once the
%% protocol has been checked. Keep the actual reply and callback for replay.
round_close(S) ->
    Reply = prim_socket:close(S),
    {Ready, Ack} = close_ready(S, Reply, 5000),
    case noted(Ready) of
        ok -> ok;
        Failure -> error({close_failed, S, Failure})
    end,
    case noted(prim_socket:finalize_close(S)) of
        ok -> ok;
        Error -> error({finalize_close, S, Reply, Ack, Error})
    end,
    #{owner := undefined} = prim_socket:info(S),
    State = noted(st(S)),
    #{num_readers := 0, num_writers := 0, num_acceptors := 0, rstates := R, wstates := W} = State,
    true = lists:member(closed, R) andalso lists:member(closed, W),
    {S, Reply, Ack}.

close_ready(_, ok, _) -> {ok, none};
close_ready(S, {ok, Ref}, Timeout) when is_reference(Ref) ->
    receive
        {'$socket', {'$socket', S}, close, Ref} = Ack -> {ok, Ack}
    after Timeout ->
        error({missing_close, S, Ref, process_info(self(), messages)})
    end;
close_ready(_, {error, _} = Error, _) -> {Error, none};
close_ready(S, Other, _) -> error({unexpected_close, S, Other}).

%% Check every teardown drain, including the intermediate peer notification.
%% The selective receive above must be the only consumer of a close callback.
checked_mail(Messages, {A, B}) when is_list(Messages) ->
    [error({unexpected_close_message, M, Messages}) ||
        {'$socket', {'$socket', S}, close, _} = M <- Messages, S =:= A orelse S =:= B],
    Messages;
checked_mail(Other, _) -> error({mailbox, Other}).

%% Optional sidecar in the engine's private working directory. Never add
%% timing-dependent data to the comparator's stdout or number new references.
trace_closes(R, Routes) ->
    case os:getenv("BARE_SOCKET_CLOSE_TRACE") of
        "1" ->
            File = lists:concat(["close-", R, "-", erlang:unique_integer([positive]), ".trace"]),
            ok = file:write_file(File, io_lib:format("~0p~n", [{R, Routes}]), [exclusive]);
        _ -> ok
    end.

connected({local, default}) -> F = path(), X = pair(local, default, #{family => local, path => F}), file:delete(F), X;
connected({Family, tcp}) -> pair(Family, tcp, #{family => Family, addr => loopback, port => 0});
connected({Family, udp}) -> At = #{family => Family, addr => loopback, port => 0}, {A, NA} = bound(Family, dgram, udp, At), {B, NB} = bound(Family, dgram, udp, At), ok = socket:connect({'$socket', A}, NB), ok = socket:connect({'$socket', B}, NA), {A, B}.
by(me, F) -> F();
by(P, F) -> on(P, F).
%% Those who have this reference as their last one: each keeps its own.
reference(W, S) -> case get({last, W, S}) of undefined -> new_reference(W, S); R -> R end.
new_reference(W, S) -> R = r(), put({last, W, S}, R), R.
there(S) -> {ok, N} = prim_socket:ioctl(S, nread), N.
%% Linux nread sees only the head datagram. With one connected peer and no
%% reads between these samples, each new datagram charges receive memory.
%% Sample afresh before every send: charges can outlive individual reads.
arrival(S, Had) ->
    case Had > 0 andalso os:type() =:= {unix, linux} andalso maps:get(type, prim_socket:info(S)) =:= dgram of
        true -> Used = receive_memory(S), fun() -> receive_memory(S) > Used end;
        false -> fun() -> there(S) > Had end
    end.
receive_memory(S) ->
    %% Linux SO_MEMINFO, first word (SK_MEMINFO_RMEM_ALLOC).
    {ok, <<Used:32/native>>} = prim_socket:getopt_native(S, {socket, 55}, 4),
    Used.
until_more(_, 0) -> late;
until_more(Arrived, Left) -> case Arrived() of true -> ok; false -> z(1), until_more(Arrived, Left - 1) end.

one_step(send, S, To, W, State, S0) ->
    {N, S1} = pick([1, 2, 5, 5, 20, 300, 5000], S0), {Letter, S2} = random(26, S1), {How, S3} = random(3, S2),
    D = binary:copy(<<($a + Letter)>>, N), Had = there(To), Half = [binary:part(D, 0, N div 2), <<>>, binary:part(D, N div 2, N - N div 2)],
    %% Nobody waits for room here.
    case Had > 3000 of
        true -> ?S(too_much), {State, S3};
        false ->
            Arrived = arrival(To, Had),
            ?S(by(W, fun() -> case How of 0 -> prim_socket:send(S, D, [], make_ref()); 1 -> prim_socket:sendv(S, Half, make_ref()); 2 -> prim_socket:sendmsg(S, #{iov => Half}, [], make_ref(), Half) end end)),
            %% Somebody may be told who has given up long ago. The moment is for that.
            ok = until_more(Arrived, 5000), z(2), {tell(To, State), S3}
    end;
one_step(What, S, _, W, State, S0) when What =:= recv; What =:= recvfrom; What =:= recvmsg ->
    {N, S1} = pick([0, 0, 0, 1, 5, 20, 400], S0), {Flags, S2} = pick([[], [], [], [peek]], S1), {Which, S3} = pick([zero, zero, new, new, last], S2),
    R = case Which of zero -> zero; new -> new_reference(W, S); last -> reference(W, S) end,
    X = ?S(by(W, fun() -> case What of recvmsg -> prim_socket:recvmsg(S, N, 0, Flags, R); _ -> prim_socket:What(S, N, Flags, R) end end)),
    {tell(S, State#{S := after_reading(S, W, R, X, maps:get(S, State))}), S3};
one_step(cancel, S, _, W, State, S0) ->
    X = ?S(by(W, fun() -> prim_socket:cancel(S, recv, reference(W, S)) end)),
    {Queue, Told} = maps:get(S, State),
    {tell(S, State#{S := if X =:= ok; X =:= select_sent -> {lists:delete(W, Queue), Told andalso hd(Queue) =/= W}; true -> {Queue, Told} end}), S0};
one_step(cancel_wrong, S, _, W, State, S0) -> {Op, S1} = pick([recv, send, accept, connect, foo], S0), ?S(by(W, fun() -> prim_socket:cancel(S, Op, make_ref()) end)), {State, S1};
one_step(room, S, _, _, State, S0) -> {V, S1} = pick([default, 5, {2, 5}, {3, 10}, 10000], S0), ?S(prim_socket:setopt(S, {otp, rcvbuf}, V)), {State, S1};
one_step(option, S, _, _, State, S0) -> {{O, V}, S1} = pick([{select_read, true}, {select_read, false}, {select_read, false}, {meta, x}, {iow, true}], S0), ?S(prim_socket:setopt(S, {otp, O}, V)), {State, S1};
one_step(more, S, _, _, State, S0) -> ?S({st(S), cn(S)}), {State, S0}.

%% Who waits, the first one in front, and whether that one has been told since it asked.
after_reading(S, W, R, X, {Queue, Told}) ->
    First = Queue =/= [] andalso hd(Queue) =:= W,
    Waits = X =:= select orelse is_tuple(X) andalso (element(1, X) =:= select orelse element(1, X) =:= select_read),
    %% A rejected retry can change the last reference without joining the queue.
    case Waits of true -> put({waiting, W, S}, R); false -> ok end,
    if Waits, First -> {Queue, false};
        Waits -> {Queue ++ [W], Told andalso Queue =/= []};
        %% Whoever has not got everything yet has its turn from then on, without anything to be told.
        is_tuple(X), element(1, X) =:= more, Queue =:= [] -> {[W], true};
        is_tuple(X), element(1, X) =:= more; X =:= {error, {invalid, state}}; not First -> {Queue, Told};
        true -> {tl(Queue), false}
    end.
%% It may have waited at the other socket as well.
hears(me, S) -> told(S);
hears(P, S) -> asked(P, {hear, x, S}).
tell(S, State) ->
    case maps:get(S, State) of
        {[W | _] = Queue, false} ->
            case there(S) > 0 of
                true ->
                    Heard = ?S(hears(W, S)),
                    ok = ready_reader(W, S, get({waiting, W, S}), Heard),
                    State#{S := {Queue, true}};
                false -> State
            end;
        _ -> State
    end.

%% A zero-timeout retry can leave an older select for this socket in the
%% mailbox. Keep reporting the first message in order, but do not let it
%% stand in for the current reader before another read or close. Observe
%% the current select without consuming it or reordering the final drain.
ready_reader(_, S, R, {'$socket', {'$socket', S}, select, R}) -> ok;
ready_reader(W, S, R, {'$socket', {'$socket', S}, select, _}) when is_reference(R) ->
    by(W, fun() -> await_select({'$socket', {'$socket', S}, select, R}, erlang:monotonic_time(millisecond) + 5000) end);
ready_reader(_, S, R, Other) -> error({unexpected_reader_event, S, R, Other}).

await_select(Event, Deadline) ->
    {messages, Mail} = process_info(self(), messages),
    case lists:member(Event, Mail) of
        true -> ok;
        false ->
            case erlang:monotonic_time(millisecond) < Deadline of
                true -> z(1), await_select(Event, Deadline);
                false -> error({missing_reader_event, Event, Mail})
            end
    end.

-ifdef(TEST).
%% I6, I7. Run close_controls/0 in an empty process. A zero timeout here
%% inspects already queued synthetic messages only.
close_controls() ->
    A = make_ref(), B = make_ref(), Ref = make_ref(),
    Ack = {'$socket', {'$socket', B}, close, Ref},
    WrongRef = setelement(4, Ack, make_ref()),
    WrongSocket = setelement(2, Ack, {'$socket', A}),
    Other = {'$socket', {'$socket', B}, abort, {Ref, closed}},
    Earlier = [WrongRef, WrongSocket, Other],
    [self() ! M || M <- Earlier],
    {ok, none} = close_ready(B, ok, 0),
    {{error, closed}, none} = close_ready(B, {error, closed}, 0),
    {error, {unexpected_close, B, {ok, bad}}, []} = t(fun() -> close_ready(B, {ok, bad}, 0) end),
    {error, {missing_close, B, Ref, {messages, Earlier}}, []} = t(fun() -> close_ready(B, {ok, Ref}, 0) end),
    self() ! Ack, self() ! Ack,
    {ok, Ack} = close_ready(B, {ok, Ref}, 0),
    Left = Earlier ++ [Ack],
    {messages, Left} = process_info(self(), messages),
    [receive M -> ok after 0 -> error({lost, M}) end || M <- Earlier],
    {messages, [Ack]} = process_info(self(), messages),
    {error, {unexpected_close_message, Ack, [Ack]}, []} = t(fun() -> checked_mail([Ack], {A, B}) end),
    receive Ack -> ok after 0 -> error(lost_duplicate) end,
    lifecycle_controls(A, B, Ref, Ack, WrongRef, WrongSocket).

lifecycle_controls(A, B, Ref, Ack, WrongRef, WrongSocket) ->
    R = make_ref(), Abort = {'$socket', {'$socket', B}, abort, {R, closed}},
    Select = {'$socket', {'$socket', B}, select, R},
    R2 = make_ref(), R3 = make_ref(), R4 = make_ref(),
    OtherRefs = [R2, R3, R4, A],
    {ok, [Abort]} = closed_waiter(B, R, ok, [Abort], OtherRefs),
    {ok, [Abort]} = closed_waiter(B, R, {ok, Ref}, [Abort, Ack], OtherRefs),
    [begin
         M = [Abort, setelement(4, Ack, Used)],
         {error, {bad_stop, B, R, {ok, Used}, M}, []} =
             t(fun() -> closed_waiter(B, R, {ok, Used}, M, OtherRefs) end)
     end || Used <- [R, R2, R3, R4, A, B]],
    [{error, {bad_stop, B, R, Reply, Mail}, []} =
         t(fun() -> closed_waiter(B, R, Reply, Mail, OtherRefs) end)
     || {Reply, Mail} <- [{ok, []}, {ok, [Abort, Ack]}, {{ok, Ref}, [Abort]},
                          {{ok, Ref}, [Abort, Ack, Ack]}, {{ok, Ref}, [Ack, Abort]},
                          {{ok, Ref}, [Abort, WrongRef]}, {{ok, Ref}, [Abort, WrongSocket]},
                          {{ok, bad}, [Abort, setelement(4, Ack, bad)]}]],
    First = {'$socket', {'$socket', A}, abort, {R, cancelled}},
    Next = {'$socket', {'$socket', A}, abort, {Ref, cancelled}},
    Listen = {'$socket', {'$socket', A}, select, zero},
    Both = {[First, Next, Listen], [Select]},
    Both = accept_events(A, B, R, Ref, [First, Next, Listen, Select]),
    Both = accept_events(A, B, R, Ref, [First, Next, Select, Listen]),
    [{error, {bad_accept_events, A, B, R, Ref, Messages}, []} =
         t(fun() -> accept_events(A, B, R, Ref, Messages) end)
     || Messages <- [[Next, First, Listen, Select], [First, Listen, Next, Select],
                     [First, Next, Select], [First, Next, Listen, Listen],
                     [First, Next, Listen, setelement(2, Select, {'$socket', A})]]],
    {reader_released, R} = owner_event(B, R, [Abort]),
    {reader_released, R} = owner_event(B, R, [Select]),
    {cancelled, R} = cancel_event(B, R, ok, []),
    {cancelled, R} = cancel_event(B, R, select_sent, [Select]),
    {error, {bad_cancel, B, R, ok, [Select]}, []} = t(fun() -> cancel_event(B, R, ok, [Select]) end),
    [begin
         {error, {bad_owner_event, B, R, Mail}, []} = t(fun() -> owner_event(B, R, Mail) end),
         {error, {bad_cancel, B, R, select_sent, Mail}, []} = t(fun() -> cancel_event(B, R, select_sent, Mail) end)
     end || Mail <- [[], [Abort, Select], [Select, Select], [setelement(4, Select, Ref)],
                      [setelement(2, Select, {'$socket', A})]]],
    ok.
-endif.
