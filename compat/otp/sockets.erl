%% Sockets: `gen_tcp`, `gen_udp` and `inet`. compare.py runs this in a booted system of OTP and of the VM, which has the drivers `tcp_inet` and
%% `udp_inet` written anew. steps.erl says how. The first rounds have what is not random: every option with many values, everything
%% that can be done with a socket in every state it can be in, every kind of packet cut in every way.
%% All is between sockets of this computer.
-module(sockets).
-export([again/0, attempt/1, cases/0, one_round/1, sockets/0, steps_of/1]).
-import(steps, [pick/2, random/2]).

sockets() -> rounds:run(?MODULE, 500).
again() -> rounds:again(?MODULE).
one_round(R) -> rounds:one(?MODULE, R).
cases() -> [options(), states(), cut_packets(), others(), ends()].
attempt(Do) -> say(try Do() catch C:X:T -> {C, X, [setelement(4, E, []) || E <- lists:takewhile(fun(E) -> element(1, E) =/= ?MODULE end, T)]} end).
%% Without what is different every time: the numbers of ports that the system has chosen are remembered here.
say(X) ->
    Ports = case get(ports) of undefined -> []; Some -> Some end,
    plain(X, Ports).
plain([H | T], P) -> [plain(H, P) | plain(T, P)];
plain(T, P) when is_tuple(T) -> list_to_tuple([plain(E, P) || E <- tuple_to_list(T)]);
plain(X, _) when is_pid(X); is_reference(X); is_port(X); is_function(X) -> opaque;
plain(X, P) when is_integer(X), X > 1024, X < 65536 -> case lists:keyfind(X, 2, P) of {Name, _} -> Name; false -> X end;
%% The name of a file that `file/0` has made.
plain(<<"sockets", _/binary>>, _) -> file;
plain(B, _) when byte_size(B) > 200 -> {long, byte_size(B), erlang:phash2(B)};
plain(X, _) -> X.
%% The port of a socket, which has a name from now on.
port(Name, S) -> {ok, N} = inet:port(S), named(Name, N).
named(Name, N) -> put(ports, [{Name, N} | case get(ports) of undefined -> []; Some -> Some end]), N.

%% What messages come until none has come for a while.
heard() -> heard(50).
heard(Ms) -> receive X -> [without_port(X) | heard(Ms)] after Ms -> [] end.
%% Wait for the replies, then include any extra messages too. one_case bounds the wait.
replies(0) -> heard(20);
replies(N) -> receive X -> [without_port(X) | replies(N - 1)] end.

%% Keep the order, including any other socket's messages before the expected one.
through(Event) ->
    receive
        Event -> [Event | heard(20)];
        X -> [without_port(X) | through(Event)]
    end.

%% Start the next step's timeout only when this one's answer is complete.
step(Progress, Reply) -> Progress(), Reply.

%% Only the first of a reply's numbers is always the same.
without_port({inet_async, _, _, What}) -> {inet_async, What};
without_port(X) -> X.

-define(HERE, {127, 0, 0, 1}).
pair(Options) -> pair(Options, Options).
pair(Mine, Theirs) ->
    {ok, L} = gen_tcp:listen(0, [{ip, ?HERE} | Theirs]),
    {ok, C} = gen_tcp:connect(?HERE, port(listening, L), Mine),
    {ok, A} = gen_tcp:accept(L),
    port(connecting, C),
    gen_tcp:close(L),
    {C, A}.

%% ---- options

kinds() -> [{tcp, inet, stream}, {tcp, inet6, stream}, {tcp, local, stream}, {udp, inet, dgram}, {udp, inet6, dgram}, {udp, local, dgram}].
options() -> [{lists:concat(["option_", P, "_", F, "_", O]), fun() -> [set(K, O, V) || V <- values()] end} || {P, F, _} = K <- kinds(), O <- names(), not (F =:= inet6 andalso lists:member(O, [multicast_ttl, multicast_loop]))].
names() -> [reuseaddr, reuseport, reuseport_lb, exclusiveaddruse, keepalive, dontroute, linger, broadcast, sndbuf, recbuf, priority, tos, tclass, recvtos, recvtclass, ttl, recvttl, nodelay, nopush, pktoptions,
    multicast_if, multicast_ttl, multicast_loop, add_membership, drop_membership, ipv6_v6only, buffer, header, active, packet, mode, deliver, exit_on_close, high_watermark, low_watermark, high_msgq_watermark,
    low_msgq_watermark, send_timeout, send_timeout_close, delay_send, packet_size, read_packets, netns, show_econnreset, line_delimiter, bind_to_device, read_ahead, non_block_send, keepcnt, keepidle,
    keepintvl, user_timeout, raw, binary, list, none].
values() -> [true, false, 0, 1, 5, -1, 300, 40000, 200000, 1 bsl 31, (1 bsl 31) - 1, 1 bsl 40, infinity, {true, 3}, {false, 0}, {127, 0, 0, 1}, {0, 0, 0, 0}, {{224, 1, 2, 3}, {127, 0, 0, 1}},
    {{224, 1, 2, 3}, {0, 0, 0, 0}}, {0, 0, 0, 0, 0, 0, 0, 1}, {{65282, 0, 0, 0, 0, 0, 0, 5}, 1}, once, -5, http, line, 1.5, <<>>, raw, binary, list, term, port, <<"lo0">>, <<"nothing0">>, "lo0",
    {6, 1, <<1:32/native>>}, {65535, 8, <<0:32>>}, {65535, 16#9999, <<0:32>>}].
set({P, F, T}, O, V) ->
    {ok, S} = prim_inet:open(P, F, T),
    One = case {O, V} of {raw, {A, B, C}} -> {raw, A, B, C}; {binary, _} -> binary; {list, _} -> list; _ -> {O, V} end,
    Ask = case {O, V} of {raw, {A1, B1, _}} -> {raw, A1, B1, 4}; {binary, _} -> mode; {list, _} -> mode; _ -> O end,
    Set = attempt(fun() -> prim_inet:setopts(S, [One]) end),
    %% OTP makes up what it says there.
    Got = case O of multicast_if -> none; _ -> prim_inet:getopts(S, [Ask]) end,
    Said = {V, Set, Got, prim_inet:getopts(S, [buffer, active])},
    prim_inet:close(S),
    Said.

%% ---- everything in every state

%% Whether a file can still be sent to one who has closed depends on how soon that is noticed: OTP itself says one or the other.
states() -> [{lists:concat([State, "_", What]), fun() -> in_state(State, What) end} || State <- [closed, open, bound, listening, connected, with_data, over, over_with_data, over_and_known, no_reading, no_writing, neither, reset, udp, udp_connected, udp_closed], {What, _} <- acts(), What =/= sendfile orelse (State =/= over andalso State =/= over_with_data)].
in_state(State, What) ->
    {S, Peer} = state(State),
    before = put(heard, before),
    First = {heard(), attempt_to(What, S), heard()},
    Other = attempt(fun() -> case Peer of none -> none; _ -> [gen_tcp:recv(Peer, 0, 30), gen_tcp:send(Peer, "more"), wait(20)] end end),
    {First, Other, attempt(fun() -> prim_inet:getopts(S, [active]) end), prim_inet:getstatus(S), attempt(fun() -> rest(S) end), heard()}.
%% All that can still be read. How much of it comes at once is not certain.
rest(S) -> case gen_tcp:recv(S, 0, 30) of {ok, X} -> case rest(S) of [Y | Why] when is_list(Y) -> [X ++ Y | Why]; [Y | Why] when is_binary(Y) -> [<<X/binary, Y/binary>> | Why]; Why -> [X, Why] end; Why -> Why end.
attempt_to(What, S) -> {_, F} = lists:keyfind(What, 1, acts()), attempt(fun() -> F(S) end).

state(State) -> put(heard, before), state_of(State).
state_of(closed) -> {ok, S} = gen_tcp:listen(0, []), gen_tcp:close(S), {S, none};
state_of(open) -> {ok, S} = prim_inet:open(tcp, inet, stream), {S, none};
state_of(bound) -> {ok, S} = prim_inet:open(tcp, inet, stream), {ok, N} = prim_inet:bind(S, ?HERE, 0), named(bound, N), {S, none};
state_of(listening) -> {ok, S} = gen_tcp:listen(0, [{ip, ?HERE}, {active, false}]), port(listening, S), {S, none};
state_of(connected) -> pair([{active, false}]);
state_of(with_data) -> {_, P} = Pair = pair([{active, false}]), gen_tcp:send(P, "some data"), wait(20), Pair;
state_of(over) -> {S, P} = pair([{active, false}]), gen_tcp:close(P), wait(20), {S, none};
state_of(over_with_data) -> {S, P} = pair([{active, false}]), gen_tcp:send(P, "some data"), gen_tcp:close(P), wait(20), {S, none};
state_of(over_and_known) -> {S, P} = pair([{active, false}]), gen_tcp:close(P), {error, closed} = gen_tcp:recv(S, 0), {S, none};
state_of(no_reading) -> {S, _} = Pair = pair([{active, false}]), ok = gen_tcp:shutdown(S, read), Pair;
state_of(no_writing) -> {S, _} = Pair = pair([{active, false}]), ok = gen_tcp:shutdown(S, write), Pair;
state_of(neither) -> {S, _} = Pair = pair([{active, false}]), ok = gen_tcp:shutdown(S, read_write), Pair;
state_of(reset) -> {S, P} = pair([{active, false}]), inet:setopts(P, [{linger, {true, 0}}]), gen_tcp:close(P), wait(20), {S, none};
state_of(udp) -> {ok, S} = gen_udp:open(0, [{ip, ?HERE}, {active, false}]), port(udp, S), {S, none};
state_of(udp_connected) -> {ok, S} = gen_udp:open(0, [{ip, ?HERE}, {active, false}]), {ok, P} = gen_udp:open(0, [{ip, ?HERE}, {active, false}]), port(udp, S), ok = gen_udp:connect(S, ?HERE, port(udp_peer, P)), {S, none};
state_of(udp_closed) -> {ok, S} = gen_udp:open(0, []), gen_udp:close(S), {S, none}.
until_written(S) -> case erlang:port_info(S, queue_size) of {queue_size, N} when N > 0 -> wait(1), until_written(S); _ -> ok end.
until_closed(S, N) -> case prim_inet:getstatus(S) of {ok, [_ | _]} when N > 0 -> wait(5), until_closed(S, N - 1); _ -> ok end.
wait(Ms) -> receive after Ms -> ok end.

twice(A, B) -> [A, B, replies(length([ok || {ok, _} <- [A, B]]))].

acts() -> [
    {recv, fun(S) -> gen_tcp:recv(S, 0, 30) end}, {recv_some, fun(S) -> [gen_tcp:recv(S, 4, 30), gen_tcp:recv(S, 100, 30), gen_tcp:recv(S, 1 bsl 27, 30)] end}, {recv_now, fun(S) -> gen_tcp:recv(S, 0, 0) end},
    {recv_twice, fun(S) -> twice(prim_inet:async_recv(S, 0, 20), prim_inet:async_recv(S, 0, 10)) end},
    {send, fun(S) -> [gen_tcp:send(S, "out"), wait(20), gen_tcp:send(S, ""), gen_tcp:send(S, [<<"o">>, "u" | <<"t">>])] end}, {send_bad, fun(S) -> gen_tcp:send(S, [a]) end},
    {accept, fun(S) -> gen_tcp:accept(S, 20) end}, {accept_twice, fun(S) -> twice(prim_inet:async_accept(S, 20), prim_inet:async_accept(S, 10)) end},
    {listen, fun(S) -> prim_inet:listen(S, 5) end}, {bind, fun(S) -> case prim_inet:bind(S, ?HERE, 0) of {ok, N} -> named(new, N), ok; E -> E end end}, {bind_any, fun(S) -> case prim_inet:bind(S, any, 0) of {ok, _} -> ok; E -> E end end},
    {bind_v6, fun(S) -> prim_inet:bind(S, {0, 0, 0, 0, 0, 0, 0, 1}, 0) end},
    {connect, fun(S) -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), {prim_inet:connect(S, ?HERE, port(target, L), 100), prim_inet:peername(S)} end},
    {connect_nobody, fun(S) -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), N = port(target, L), gen_tcp:close(L), prim_inet:connect(S, ?HERE, N, 100) end},
    {connect_v6, fun(S) -> prim_inet:connect(S, {0, 0, 0, 0, 0, 0, 0, 1}, 9, 100) end},
    {shutdown_read, fun(S) -> [gen_tcp:shutdown(S, read), gen_tcp:recv(S, 0, 20), gen_tcp:send(S, "x")] end}, {shutdown_write, fun(S) -> [gen_tcp:shutdown(S, write), gen_tcp:recv(S, 0, 20), gen_tcp:send(S, "x")] end},
    {shutdown_both, fun(S) -> [gen_tcp:shutdown(S, read_write), gen_tcp:recv(S, 0, 20), gen_tcp:send(S, "x")] end}, {shutdown_other, fun(S) -> gen_tcp:shutdown(S, other) end},
    {names, fun(S) -> [inet:sockname(S), inet:peername(S), inet:port(S), prim_inet:socknames(S), prim_inet:peernames(S)] end},
    {set_names, fun(S) -> [prim_inet:setsockname(S, {{1, 2, 3, 4}, 5}), inet:sockname(S), prim_inet:setpeername(S, {{1, 2, 3, 4}, 6}), inet:peername(S), prim_inet:setsockname(S, undefined), prim_inet:setpeername(S, undefined), inet:sockname(S), inet:peername(S)] end},
    {statistics, fun(S) -> [inet:getstat(S), inet:getstat(S, [other]), inet:getstat(S, [])] end}, {status, fun(S) -> [prim_inet:getstatus(S), prim_inet:gettype(S), prim_inet:getprotocol(S), element(1, prim_inet:getfd(S)), inet_db:lookup_socket(S), prim_inet:getindex(S)] end},
    {active, fun(S) -> {inet:setopts(S, [{active, true}]), heard(), inet:getopts(S, [active])} end}, {once, fun(S) -> {inet:setopts(S, [{active, once}]), heard(), inet:getopts(S, [active]), inet:setopts(S, [{active, once}]), heard()} end},
    {counted, fun(S) -> [inet:setopts(S, [{active, 3}]), wait(30), inet:setopts(S, [{active, -1}]), inet:getopts(S, [active]), inet:setopts(S, [{active, -2}]), inet:getopts(S, [active]), heard()] end},
    {counted_wrongly, fun(S) -> [inet:setopts(S, [{active, 32767}]), wait(30), inet:setopts(S, [{active, 1}]), inet:getopts(S, [active]), inet:setopts(S, [{active, -32768}]), inet:getopts(S, [active]), inet:setopts(S, [{active, -32768}]), inet:setopts(S, [{active, 0}])] end},
    {options, fun(S) -> [inet:setopts(S, [binary, {packet, 2}, {header, 1}]), inet:getopts(S, [mode, packet, header, active, exit_on_close, nodelay, buffer, linger]), inet:setopts(S, [{active, false}, wrong]), inet:setopts(S, [{active, once}, {active, 'maybe'}]), inet:getopts(S, [wrong])] end},
    {unrecv, fun(S) -> [gen_tcp:unrecv(S, "back"), gen_tcp:unrecv(S, <<"put ">>), gen_tcp:recv(S, 0, 20)] end}, {subscribe, fun(S) -> prim_inet:subscribe(S, [subs_empty_out_q]) end}, {subscribe_wrong, fun(S) -> prim_inet:subscribe(S, [other]) end},
    {close, fun(S) -> [gen_tcp:close(S), gen_tcp:close(S), prim_inet:close(S), erlang:port_info(S)] end}, {port_close, fun(S) -> [port_close(S), heard()] end}, {port_close_twice, fun(S) -> port_close(S), port_close(S) end},
    {close_message, fun(S) -> S ! {self(), close}, heard() end}, {command, fun(S) -> S ! {self(), {command, "cmd"}}, heard() end}, {port_command, fun(S) -> [port_command(S, "abc"), port_command(S, <<0, 0, "abc">>), port_command(S, [<<0, 4, 131, 109>>, "abc"], [nosuspend])] end},
    {info, fun(S) -> [erlang:port_info(S, I) || I <- [name, connected, links, input, output, queue_size, os_pid, registered_name, parallelism]] end},
    {give_away, fun(S) -> Owner = self(), [gen_tcp:controlling_process(S, spawn(fun() -> M = monitor(process, Owner), receive {'DOWN', M, process, Owner, _} -> ok end end)), gen_tcp:controlling_process(S, self())] end},
    {give_to_nobody, fun(S) -> {P, M} = spawn_monitor(fun() -> ok end), receive {'DOWN', M, _, _, _} -> ok end, gen_tcp:controlling_process(S, P) end},
    {control, fun(S) -> [attempt(fun() -> erlang:port_control(S, C, D) end) || C <- [0, 1, 7, 42, 66, 16#03f1a300, 16#03f1a30a, 16#03f1a33d, 16#03f1a3ff], D <- [[], [0, 0, 0, 0]]] end},
    {udp_recv, fun(S) -> [gen_udp:recv(S, 0, 20), gen_udp:recv(S, 2, 20)] end}, {udp_send, fun(S) -> [gen_udp:send(S, ?HERE, 9, "out"), gen_udp:send(S, "out"), gen_udp:send(S, {?HERE, 9}, "out"), gen_udp:send(S, {0, 0, 0, 0, 0, 0, 0, 1}, 9, "out")] end},
    {udp_connect, fun(S) -> [gen_udp:connect(S, ?HERE, 9), inet:peername(S)] end}, {sendfile, fun(S) -> F = file(), {ok, D} = file:open(F, [read, raw, binary]), X = file:sendfile(D, S, 0, 0, []), file:close(D), X end}
].
file() -> F = "sockets" ++ integer_to_list(erlang:unique_integer([positive])), ok = file:write_file(F, "what is in the file"), F.

%% ---- packets, whole and in pieces

cut_packets() ->
    [{lists:concat(["packets_", name(Packet), "_", Mode, "_", I]), fun(Progress) -> packets(Packet, Mode, Options, Data, Progress) end}
        || {Packet, Data} <- [
            {{packet, raw}, ["some data"]}, {{packet, 1}, [[3, "abc", 0, 5, "hello", 200, "end"]]}, {{packet, 2}, [[0, 3, "abc", 0, 0, 0, 5, "hello", 1, 0, "end"], [200, 200, "end"]]},
            {{packet, 4}, [[<<3:32>>, "abc", <<0:32>>, <<5:32>>, "hello", <<200:32>>, "end"], [<<16#ffffffff:32>>, "abc"], [<<16#4000001:32>>, "abc"], [<<16#7fffffff:32>>]]},
            {{packet, line}, ["one\ntwo\r\n\nand a rather long line that does not fit in the buffer when it is a small one\nlast\nend"]}, {{line_delimiter, $,}, ["one,two\n,,end"]},
            {{packet, asn1}, [[16#30, 3, "abc", 16#31, 16#81, 4, "abcd", 16#30, 0, 16#1f, 16#81, 1, 2, "xy", 16#30, 16#80, "a"]]}, {{packet, sunrm}, [[<<1:1, 3:31>>, "abc", <<0:1, 2:31>>, "de", <<1:1, 0:31>>, "x"]]},
            {{packet, cdr}, [["GIOP", 1, 0, 0, 0, <<4:32>>, "abcd", "GIOP", 1, 0, 1, 0, <<3:32/little>>, "xyz"], ["GIOX", 1, 0, 0, 0, <<4:32>>]]}, {{packet, fcgi}, [[1, 5, <<1:16, 3:16>>, 2, 0, "abcpp", 1, 6, <<1:16, 0:16>>, 0, 0], [2, 0, 0, 0, 0, 0, 0, 0]]},
            {{packet, tpkt}, [[3, 0, <<8:16>>, "abcd", 3, 0, <<4:16>>], [3, 0, <<3:16>>, "x"], [2, 0, <<8:16>>, "abcd"]]}, {{packet, ssl_tls}, [[22, 3, 1, <<4:16>>, "abcd", 23, 3, 3, <<2:16>>, "xy", 21, 9]]},
            {{packet, http}, ["GET /a/b?c HTTP/1.1\r\nHost: here\r\nX-Other:  some  thing \r\n\r\nbody\r\n", "HTTP/1.0 200 OK fine\r\nContent-Length: 3\r\n more\r\n\r\nabc", "nonsense\r\nmore\r\n", "GET * HTTP/1.1\n\nPOST http://some.where:80/x HTTP/1.1\r\n\r\n",
                "GET / HTTP/1.1\r\nno colon\r\nHost: here\r\n\r\nnonsense\r\nGET / HTTP/1.0\r\n\r\n"]},
            {{packet, http_bin}, ["GET /a/b?c HTTP/1.1\r\nHost: here\r\nX-Other:  some  thing \r\n\r\nbody\r\n", "HTTP/1.0 200 OK fine\r\nContent-Length: 3\r\n more\r\n\r\nabc"]}, {{packet, httph}, ["Host: here\r\nX-Other:  some  thing \r\n\r\nbody\r\n"]}, {{packet, httph_bin}, ["Host: here\r\nX: 1\r\n\r\n"]}],
           Mode <- [passive, active, once, counted], {I, Options} <- lists:enumerate([[], [binary], [binary, {buffer, 10}, {header, 2}], [{packet_size, 4}, binary, {deliver, term}, {buffer, 5}], [{buffer, 20}, {packet_size, 400}] ++ [{deliver, port} || Mode =/= passive]]),
           %% The head of such a packet has 12 bytes, and OTP wants room for it.
           Packet =/= {packet, cdr} orelse I < 3].
name({packet, N}) -> N;
name({N, _}) -> N.
packets(Packet, Mode, Options, All, Progress) ->
    [{Cut, begin
        {S, P} = pair(Options ++ [Packet, {active, false}] ++ [{packet, line} || element(1, Packet) =:= line_delimiter], [binary, {active, false}, {nodelay, true}]),
        Here = self(),
        Sender = spawn(fun() -> receive go -> [begin gen_tcp:send(P, Piece), wait(2) end || Piece <- pieces(iolist_to_binary(Data), Cut)], Here ! all_sent, receive close -> gen_tcp:close(P) end end end),
        ok = gen_tcp:controlling_process(P, Sender),
        Sender ! go,
        X = received(Mode, S, 40, Sender), flush(), gen_tcp:close(S), step(Progress, X)
    end} || Data <- All, Cut <- case Packet of {packet, raw} -> [whole]; _ -> [whole, 1, 4] end].
flush() -> receive _ -> flush() after 0 -> ok end.
pieces(B, whole) -> [B];
pieces(B, N) when byte_size(B) > N -> <<A:N/binary, More/binary>> = B, [A | pieces(More, N)];
pieces(B, _) -> [B].
%% All that comes until the other side has closed, which it does once all is sent and nothing has come for a while.
received(_, _, 0, _) -> endless;
received(passive, S, N, Sender) ->
    case gen_tcp:recv(S, 0, 100) of
        {error, timeout} -> close_when_sent(Sender), received(passive, S, N - 1, Sender);
        {error, Why} when Why =/= closed -> [Why, gen_tcp:recv(S, 0, 50), gen_tcp:recv(S, 0, 50)];
        {error, Why} -> [Why];
        {ok, X} -> [X | received(passive, S, N - 1, Sender)]
    end;
received(Mode, S, N, Sender) ->
    case inet:setopts(S, [{active, case Mode of active -> true; once -> once; counted -> 2 end}]) of
        ok -> messages(Mode, S, N, Sender);
        %% It has been closed in the meantime.
        _ -> heard() -- [all_sent]
    end.
messages(_, _, 0, _) -> endless;
messages(Mode, S, N, Sender) ->
    receive
        {tcp_closed, S} = X -> [X];
        {tcp_error, S, _} = X -> [X | messages(Mode, S, N - 1, Sender)];
        {tcp_passive, S} = X -> [X | received(Mode, S, N, Sender)];
        X when Mode =:= once, X =/= all_sent -> [X | received(Mode, S, N - 1, Sender)];
        X when X =/= all_sent -> [X | messages(Mode, S, N - 1, Sender)]
    after 100 -> close_when_sent(Sender), messages(Mode, S, N - 1, Sender)
    end.
close_when_sent(Sender) -> receive all_sent -> Sender ! close after 0 -> ok end.

%% ---- what takes several to do

others() -> [
    {udp_modes, fun(Progress) -> [step(Progress, udp_messages(Options, Way)) || Options <- [[], [binary], [binary, {header, 3}], [{header, 3}], [binary, {deliver, port}], [{buffer, 4}], [binary, {buffer, 4}, {recbuf, 5000}], [{read_packets, 1}], [{recbuf, 9000}, {buffer, 3}]], Way <- [passive, active, once, counted]] end},
    {udp_extra, fun() -> [udp_extra(inet, ?HERE, Options, Way) || Options <- [[{recvtos, true}], [{recvttl, true}], [{recvtos, true}, {recvttl, true}, {tos, 16}, {ttl, 7}]], Way <- [passive, active]] end},
    {udp_extra_v6, fun() -> [udp_extra(inet6, {0, 0, 0, 0, 0, 0, 0, 1}, Options, Way) || Options <- [[{recvtclass, true}], [{recvtclass, true}, {tclass, 32}]], Way <- [passive, active]] end},
    {udp_send_extra, fun() ->
        {S, R} = udp_pair(inet, ?HERE, [binary, {recvtos, true}, {recvttl, true}]), {ok, N} = inet:port(R),
        [[gen_udp:send(S, ?HERE, N, Extra, "x"), gen_udp:recv(R, 0, 100)] || Extra <- [[], [{tos, 8}], [{ttl, 9}], [{tos, 1}, {ttl, 3}], [{tclass, 1}], [{other, 1}], [{tos, a}]]] end},
    {udp_v6, fun() -> {S, R} = udp_pair(inet6, {0, 0, 0, 0, 0, 0, 0, 1}, [binary]), {ok, N} = inet:port(R), [gen_udp:send(S, "::1", N, "a"), gen_udp:send(S, {0, 0, 0, 0, 0, 0, 0, 1}, N, "bc"), gen_udp:recv(R, 0, 100), gen_udp:recv(R, 0, 100), inet:sockname(R), gen_udp:send(S, ?HERE, N, "x")] end},
    {udp_local, fun() ->
        A = file(), B = file(), file:delete(A), file:delete(B),
        {ok, S} = gen_udp:open(0, [local, {ip, {local, A}}, {active, false}]), {ok, _} = gen_udp:open(0, [local, {ifaddr, {local, B}}, {active, true}]),
        [{ok, {local, A}} = inet:sockname(S), gen_udp:send(S, {local, B}, 0, "one"), [setelement(3, X, from) || X <- heard()], element(1, gen_udp:open(0, [local, {ip, {local, A}}])), gen_udp:send(S, {local, "nothing"}, 0, "one"), gen_udp:connect(S, {local, B}, 0), gen_udp:send(S, "two"), [setelement(3, X, from) || X <- heard()]] end},
    %% The port is one that the system gives to nobody: one that has just been closed can be that of another case already.
    %% How often the same error is told depends on the time.
    {udp_refused, fun() -> [begin
        {ok, S} = gen_udp:open(0, [{ip, ?HERE}, {active, false}]), N = 9,
        inet:setopts(S, [{active, Active}]),
        [gen_udp:connect(S, ?HERE, N), gen_udp:send(S, "x"), wait(30), [gen_udp:recv(S, 0, 50) || Active =:= false], lists:usort(heard(200)), gen_udp:send(S, "y"), lists:usort(heard(200)), gen_udp:send(S, "z")] end || Active <- [false, true, once]] end},
    {udp_sizes, fun() -> {S, R} = udp_pair(inet, ?HERE, [binary, {recbuf, 200000}]), {ok, N} = inet:port(R), [[gen_udp:send(S, ?HERE, N, binary:copy(<<"x">>, Size)), gen_udp:recv(R, 0, 50)] || Size <- [0, 1, 8000, 9216, 9217, 65507, 65508, 70000]] end},
    {udp_receive_size, fun() -> {S, R} = udp_pair(inet, ?HERE, [binary, {buffer, 10}]), {ok, N} = inet:port(R), [[gen_udp:send(S, ?HERE, N, binary:copy(<<"x">>, 30)), gen_udp:recv(R, Size, 50)] || Size <- [0, 1, 10, 20, 100, -1, 1 bsl 32]] end},
    {udp_waiting, fun() -> {S, R} = udp_pair(inet, ?HERE, [binary]), {ok, N} = inet:port(R), Me = self(), P = spawn_link(fun() -> receive go -> Me ! {got, gen_udp:recv(R, 0, 1000)} end end), P ! go, wait(20), [gen_udp:recv(R, 0, 10), gen_udp:send(S, ?HERE, N, "x"), receive {got, X} -> X after 2000 -> late end, prim_inet:async_recvfrom(R, 0, 20), prim_inet:async_recvfrom(R, 0, 10), heard(60)] end},
    {udp_connected_only, fun() ->
        {S, R} = udp_pair(inet, ?HERE, [binary]), {ok, T} = gen_udp:open(0, [binary, {ip, ?HERE}, {active, false}]),
        port(third, T), {ok, N} = inet:port(R), {ok, M} = inet:port(S), [gen_udp:connect(R, ?HERE, M), gen_udp:send(T, ?HERE, N, "from another"), gen_udp:send(S, ?HERE, N, "from the one"), gen_udp:recv(R, 0, 50), gen_udp:recv(R, 0, 50), gen_udp:send(R, "back"), gen_udp:send(R, ?HERE, N, "to itself"), gen_udp:recv(S, 0, 50), gen_udp:recv(S, 0, 50), inet:getstat(R)] end},
    {udp_multicast, fun() ->
        Group = {239, 77, 1, 2}, {ok, R} = gen_udp:open(0, [binary, {active, false}, {reuseaddr, true}, {add_membership, {Group, ?HERE}}]), port(there, R), {ok, N} = inet:port(R),
        {ok, S} = gen_udp:open(0, [{multicast_if, ?HERE}, {multicast_ttl, 0}, {multicast_loop, true}]), port(here, S),
        [gen_udp:send(S, Group, N, "all"), gen_udp:recv(R, 0, 100), inet:setopts(R, [{drop_membership, {Group, ?HERE}}]), gen_udp:send(S, Group, N, "none"), gen_udp:recv(R, 0, 50)] end},
    {udp_in_use, fun() -> {ok, S} = gen_udp:open(0, [{ip, ?HERE}]), N = port(taken, S), [gen_udp:open(N, [{ip, ?HERE}]), gen_udp:open(N, [{ip, {1, 2, 3, 4}}])] end},
    {udp_owner, fun() ->
        {S, R} = udp_pair(inet, ?HERE, [{active, true}]), {ok, N} = inet:port(R), Me = self(),
        {P, Ref} = spawn_monitor(fun() -> Me ! {other, replies(2)} end),
        [gen_udp:send(S, ?HERE, N, "1"), until_received(R), gen_udp:controlling_process(R, P),
            gen_udp:send(S, ?HERE, N, "2"), replies_from(P, Ref), until_released(R), erlang:port_info(R)] end},

    {connect_ways, fun() ->
        {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), N = port(listening, L),
        [case gen_tcp:connect(Address, N, Options, 500) of {ok, S} -> {connected, inet:peername(S), gen_tcp:close(S)}; E -> E end || {Address, Options} <- [{?HERE, []}, {"127.0.0.1", []}, {{127, 0, 0, 1}, [binary, {ip, ?HERE}]}, {{127, 0, 0, 1}, [{ip, {1, 2, 3, 4}}]}, {localhost, []}, {"localhost", [inet]}, {<<"x">>, []}, {{1, 2, 3}, []}, {?HERE, [{port, 0}]}, {?HERE, [inet6]}, {?HERE, [other]}]] end},
    {connect_v6, fun() -> {ok, L} = gen_tcp:listen(0, [inet6, {ip, {0, 0, 0, 0, 0, 0, 0, 1}}]), N = port(listening, L), {ok, C} = gen_tcp:connect("::1", N, [inet6, binary]), port(connecting, C), {ok, A} = gen_tcp:accept(L, 100), [inet:sockname(L), inet:sockname(C), inet:peername(C), inet:sockname(A), inet:peername(A), gen_tcp:send(A, "six"), heard(), gen_tcp:connect({0, 0, 0, 0, 0, 0, 0, 1}, N, [inet])] end},
    {connect_both, fun() -> {ok, L} = gen_tcp:listen(0, [inet6, {ipv6_v6only, false}]), N = port(listening, L), {ok, C} = gen_tcp:connect(?HERE, N, []), port(connecting, C), {ok, A} = gen_tcp:accept(L, 100), [inet:peername(A), inet:sockname(A)] end},
    {connect_local, fun() -> F = file(), file:delete(F), {ok, L} = gen_tcp:listen(0, [local, {ip, {local, F}}, binary]), {ok, C} = gen_tcp:connect({local, F}, 0, [local, {packet, 2}, {active, false}]), {ok, A} = gen_tcp:accept(L, 100),
        {ok, {local, F}} = inet:sockname(L), [inet:sockname(C), element(1, inet:peername(C)), inet:peername(A), gen_tcp:send(C, "hello"), heard(), gen_tcp:send(A, <<0, 2, "ab">>), gen_tcp:recv(C, 0, 100), gen_tcp:connect({local, "nothing"}, 0, [local]), gen_tcp:listen(0, [local, {ip, {local, F}}]), gen_tcp:close(A), gen_tcp:recv(C, 0)] end},
    {connect_refused, fun() -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), {ok, N} = inet:port(L), gen_tcp:close(L), [gen_tcp:connect(?HERE, N, [], T) || T <- [infinity, 1000]] end},
    {connect_at_once, fun() -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), {ok, N} = inet:port(L), {ok, S} = prim_inet:open(tcp, inet, stream), [prim_inet:async_connect(S, ?HERE, N, 100), heard(), prim_inet:async_connect(S, ?HERE, N, 100), heard(), prim_inet:getstatus(S)] end},
    {connect_from, fun() -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), N = port(listening, L), {ok, C} = gen_tcp:connect(?HERE, N, [{ip, ?HERE}]), M = port(first, C), [gen_tcp:connect(?HERE, N, [{ip, ?HERE}, {port, M}]), gen_tcp:connect(?HERE, M, [{ip, ?HERE}])] end},
    {listen_ways, fun() -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), N = port(listening, L), [gen_tcp:listen(N, [{ip, ?HERE}]), element(1, gen_tcp:listen(N, [{ip, ?HERE}, {reuseaddr, true}])), gen_tcp:listen(0, [{ip, {1, 2, 3, 4}}]), gen_tcp:listen(0, [{backlog, 1}, {ip, any}, inet, {other, 1}]), attempt(fun() -> gen_tcp:listen(a, []) end), attempt(fun() -> gen_tcp:listen(70000, []) end), gen_tcp:listen(80, [{ip, {1, 2, 3, 4}}])] end},
    {accept_inherits, fun() -> [begin {C, A} = pair([], Options), [inet:getopts(A, [active, mode, packet, header, buffer, packet_size, exit_on_close, nodelay, keepalive, linger, send_timeout, send_timeout_close, delay_send, high_watermark, low_watermark, high_msgq_watermark, low_msgq_watermark, show_econnreset, priority, tos]), inet:getopts(C, [active, mode, packet, buffer]), erlang:port_info(A, name)] end
        || Options <- [[], [binary, {active, once}, {packet, 4}, {header, 2}, {buffer, 500}, {packet_size, 99}], [{exit_on_close, false}, {nodelay, true}, {keepalive, true}, {linger, {true, 2}}, {send_timeout, 77}, {send_timeout_close, true}], [{active, false}, {delay_send, true}, {high_watermark, 9}, {low_watermark, 3}, {high_msgq_watermark, 9000}, {low_msgq_watermark, 3000}, {show_econnreset, true}, {tos, 4}], [{active, 5}, {packet, line}, {recbuf, 20000}, {sndbuf, 30000}]]] end},
    {accept_several, fun() ->
        {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}, {active, false}]), {ok, N} = inet:port(L), Me = self(),
        Ps = [spawn(fun() -> {ok, A} = gen_tcp:accept(L), {ok, D} = gen_tcp:recv(A, 0), Me ! {D, erlang:port_info(A, connected) =:= {connected, self()}}, gen_tcp:recv(A, 0), Me ! {over, D} end) || _ <- lists:seq(1, 5)], wait(30),
        exit(hd(Ps), kill), wait(10), Cs = [begin {ok, C} = gen_tcp:connect(?HERE, N, []), gen_tcp:send(C, [$a + I]), C end || I <- lists:seq(1, 4)], X = lists:sort(replies(4)), [gen_tcp:close(C) || C <- Cs], [X, lists:sort(replies(4))] end},
    {accept_closed, fun() -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), Me = self(), [spawn(fun() -> Me ! {said, gen_tcp:accept(L, T)} end) || T <- [infinity, 1000]], wait(30), {gen_tcp:close(L), heard(), gen_tcp:accept(L)} end},
    {accept_timeouts, fun() ->
        {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), Me = self(),
        Times = [150, 50, 100, 0],
        [spawn(fun() -> Me ! {T, gen_tcp:accept(L, T)} end) || T <- Times],
        %% The four callers can be scheduled in any order. Keep every reply, keyed by its timeout.
        [receive {T, _} = Reply -> Reply end || T <- lists:sort(Times)] ++ heard(0) end},
    {accept_late, fun() -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}, {active, true}]), {ok, N} = inet:port(L), {ok, C} = gen_tcp:connect(?HERE, N, []), gen_tcp:send(C, "early"), gen_tcp:close(C), wait(20), {ok, _} = gen_tcp:accept(L, 0), heard() end},
    {accept_owner_gone, fun() -> {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), {ok, N} = inet:port(L), P = spawn(fun() -> gen_tcp:accept(L) end), wait(20), exit(P, kill), wait(20), {ok, C} = gen_tcp:connect(?HERE, N, [{active, false}]), {ok, A} = gen_tcp:accept(L, 200), gen_tcp:send(A, "to me"), gen_tcp:recv(C, 0, 100) end},

    {large, fun(Progress) -> [step(Progress, large(Options, Size, Progress)) || Options <- [[], [{packet, 4}], [{buffer, 100000}], [{active, true}], [{sndbuf, 5000}, {recbuf, 5000}], [{delay_send, true}], [{high_watermark, 100}, {low_watermark, 10}]], Size <- [100000, 3000000]] end},
    {large_receive, fun() -> {C, A} = pair([binary, {active, false}]), spawn_link(fun() -> gen_tcp:send(C, binary:copy(<<"0123456789">>, 100000)) end), [begin {ok, X} = gen_tcp:recv(A, N, 5000), {byte_size(X), erlang:phash2(X)} end || N <- [1, 10, 100000, 1, 899888]] end},
    {send_timeout, fun() -> [slow(Options) || Options <- [[{send_timeout, 50}], [{send_timeout, 50}, {send_timeout_close, true}]]] end},
    {send_busy_closed, fun() -> {C, A} = pair([binary, {active, false}]), Me = self(), P = spawn(fun() -> receive go -> Me ! {sent, fill(C)} end end), gen_tcp:controlling_process(C, P), P ! go, wait(50), gen_tcp:close(A), heard(100) end},
    {send_nosuspend, fun() -> {C, _} = pair([binary, {active, false}]), attempt(fun() -> fill_quickly(C, 5000) end), [port_command(C, <<0, 2, 131, 106, "x">>, [nosuspend]), erlang:port_info(C, queue_size) > {queue_size, 0}] end},
    {close_sends_all, fun() -> {C, A} = pair([binary, {active, false}]), D = binary:copy(<<"close">>, 100000), [gen_tcp:send(C, D) || _ <- lists:seq(1, 1)], P = spawn(fun() -> receive go -> gen_tcp:close(C) end end), gen_tcp:controlling_process(C, P), P ! go, rest_hash(A) end},
    {port_close_sends_all, fun() -> {C, A} = pair([binary, {active, false}, {high_watermark, 10000000}]), D = binary:copy(<<"close">>, 600000), gen_tcp:send(C, D), port_close(C), rest_hash(A) end},
    {exit_sends_all, fun() -> {C, A} = pair([binary, {active, false}, {high_watermark, 10000000}]), D = binary:copy(<<"exit">>, 600000), P = spawn(fun() -> receive go -> gen_tcp:send(C, D) end end), gen_tcp:controlling_process(C, P), P ! go, rest_hash(A) end},
    {shutdown_sends_all, fun() -> {C, A} = pair([binary, {active, false}, {high_watermark, 10000000}]), D = binary:copy(<<"shut">>, 600000), gen_tcp:send(C, D), X = gen_tcp:shutdown(C, write), [X, rest_hash(A), gen_tcp:send(A, "and back"), gen_tcp:recv(C, 0, 200), gen_tcp:send(C, "x")] end},
    %% The number of the option is that of macOS and of Linux, one after the other.
    {how_long_to_linger, fun() -> {Level, Linger} = case os:type() of {_, darwin} -> {16#ffff, 16#80}; _ -> {1, 13} end, {ok, S} = gen_tcp:listen(0, []),
        [[inet:setopts(S, [{linger, L}]), inet:getopts(S, [linger, {raw, Level, Linger, 8}])] || L <- [{true, 10}, {false, 7}, {true, 0}, {true, 400}, {true, 40000}, {true, -1}, {false, 0}]]
        ++ [inet:setopts(S, [{raw, Level, Linger, <<1:32/native, 250:32/native>>}]), inet:getopts(S, [linger])]
        ++ [inet:getopts(S, Before ++ [{raw, Level, Linger, Size}, mode]) || Before <- [[], [active, {raw, Level, Linger, 8}]], Size <- [0, 5, 100, 65496, 65497, 65522, 65523, 1000000, binary:copy(<<0>>, 65522), binary:copy(<<0>>, 65523)]] end},
    {linger, fun() -> {C, A} = pair([binary, {active, false}, {linger, {true, 0}}]), gen_tcp:send(C, "lost"), gen_tcp:close(C), wait(20), {_, _} = {gen_tcp:recv(A, 0, 100), gen_tcp:recv(A, 0, 100)} end},
    {empty_queue, fun() -> {C, A} = pair([binary, {active, false}, {high_watermark, 10000000}]), gen_tcp:send(C, binary:copy(<<"sub">>, 1000000)), X = prim_inet:subscribe(C, [subs_empty_out_q]), {element(1, X), heard(20), element(1, rest_hash(A, 200)), heard(), prim_inet:subscribe(C, [subs_empty_out_q])} end},

    {half_closed, fun(Progress) -> [step(Progress, begin
        {C, A} = pair(Options), Active = proplists:get_value(active, Options),
        [gen_tcp:shutdown(C, write), wait(20), case Active of false -> heard(); _ -> through({tcp_closed, A}) end,
            gen_tcp:send(A, "still"), case Active of false -> wait(20); _ -> until_received(C) end,
            gen_tcp:recv(C, 0, 50), gen_tcp:recv(A, 0, 50), gen_tcp:recv(A, 0, 50), inet:getopts(A, [active]), prim_inet:getstatus(A),
            gen_tcp:send(A, "more"), case Active of 2 -> until_received(C, 2); _ -> wait(20) end,
            gen_tcp:recv(C, 0, 50), inet:setopts(A, [{active, true}]),
            case Active of false -> through({tcp_closed, A}); true -> replies(2); once -> replies(1); 2 -> through({tcp_passive, C}) end,
            inet:setopts(A, [{active, false}]), gen_tcp:recv(A, 0, 50), gen_tcp:recv(A, 0, 50), inet:setopts(A, [{active, once}]),
            heard(), inet:getopts(A, [active]), gen_tcp:close(A), gen_tcp:recv(C, 0, 50)]
        %% In active mode the last recv returns einval. Collect this pair's EOF here
        %% before it can appear among the next pair's messages.
        ++ case Active of true -> [through({tcp_closed, C})]; _ -> [] end
    end)
        || Options <- [[{active, false}], [{active, false}, {exit_on_close, false}], [{active, true}, {exit_on_close, false}], [{active, once}, {exit_on_close, false}], [{active, 2}, {exit_on_close, false}]]] end},
    {reset, fun() -> [begin {C, A} = pair(Options), inet:setopts(C, [{linger, {true, 0}}]), gen_tcp:close(C), wait(20), [heard(), gen_tcp:recv(A, 0, 50), gen_tcp:recv(A, 0, 50), gen_tcp:send(A, "x"), gen_tcp:send(A, "x"), heard()] end || Active <- [true, false, once], Options <- [[{active, Active}, {show_econnreset, S}, {exit_on_close, E}] || S <- [true, false], E <- [true, false]]] end},
    {reset_send, fun() -> [begin {C, A} = pair([{active, Active}, {show_econnreset, Show}]), gen_tcp:send(A, "unread"), wait(10), gen_tcp:close(C), wait(20), heard(), [gen_tcp:send(A, "1"), wait(20), gen_tcp:send(A, "2"), gen_tcp:send(A, "3"), gen_tcp:recv(A, 0, 50), gen_tcp:recv(A, 0, 50), heard()] end || Active <- [false], Show <- [true, false]] end},
    %% Nobody waits for what is written later. The next one who sends or receives hears that it has failed.
    {fails_late, fun(Progress) -> [step(Progress, begin
        {C, A} = pair([{active, Active}, {delay_send, Delay}, {show_econnreset, Show}, {exit_on_close, Exit}]), inet:setopts(A, [{active, false}]), gen_tcp:send(C, "hello"), until_written(C), X = [gen_tcp:shutdown(C, write), gen_tcp:send(C, "hello")], until_closed(C, 200),
        {X, prim_inet:getstatus(C), [case W of send -> gen_tcp:send(C, "hello"); recv -> gen_tcp:recv(C, 0, 20); other -> gen_tcp:recv(A, 0, 1000) end || W <- Then], prim_inet:getstatus(C), heard()}
    end) || Active <- [false, true, once], Delay <- [true, false], Show <- [true, false], Exit <- [true, false], Then <- [[send, send, recv, recv], [recv, send, recv, send], [other, send]]] end},
    %% This side is to be closed when all is written, but somebody sends more.
    {shuts_later, fun(Progress) -> [step(Progress, begin
        {C, A} = pair([binary, {active, Active}, {delay_send, Delay}, {show_econnreset, Show}, {exit_on_close, false}, {sndbuf, 100000}, {recbuf, 100000}]), inet:setopts(A, [{active, false}]), gen_tcp:send(C, binary:copy(<<"m">>, 3000000)), {queue_size, Q} = erlang:port_info(C, queue_size),
        X = [Q > 0, gen_tcp:shutdown(C, How), prim_inet:getstatus(C)],
        %% After shutting down reads, let the active side see EOF before the next send.
        {Y, Early} = case {Active, Then} of
            {true, [read, send]} ->
                Read = gen_tcp:shutdown(C, read),
                Closed = receive {tcp_closed, C} = Message -> Message end,
                {[Read, gen_tcp:send(C, "hello")], [Closed]};
            _ ->
                {[case W of send -> gen_tcp:send(C, "hello"); recv -> gen_tcp:recv(C, 0, 20); _ -> gen_tcp:shutdown(C, W) end || W <- Then], []}
        end, {queue_size, Q1} = erlang:port_info(C, queue_size),
        Z = prim_inet:getstatus(C), {case rest_hash(A) of {3000000, _, _} = All -> All; {_, _, E} -> E end, X, Y, Q1 > 0, Z, prim_inet:getstatus(C), gen_tcp:send(C, "hello"), Early ++ heard()}
    end) || How <- [write, read_write], Active <- [false, true], Delay <- [true, false], Show <- [true, false], Then <- [[], [send, send, recv, recv], [recv, send, recv, send], [write, send, write], [read, send]]] end},
    {shuts_both, fun(Progress) -> [step(Progress, begin
        {C, A} = pair([binary, {active, false}, {exit_on_close, false}, {sndbuf, 100000}, {recbuf, 100000}]), gen_tcp:send(C, binary:copy(<<"m">>, 3000000)),
        X = [[gen_tcp:shutdown(C, H) || H <- How], gen_tcp:recv(C, 0, 20), gen_tcp:send(A, "to you"), wait(20), gen_tcp:recv(C, 0, 20), gen_tcp:recv(C, 0, 20)], Y = case rest_hash(A) of {3000000, _, _} = All -> All; {_, _, E} -> E end, inet:setopts(C, [{active, Active}]),
        %% Active readers get either the data or EOF now. Only the former still await EOF.
        First = gen_tcp:recv(C, 0, 20), Sent = gen_tcp:send(A, "and more"),
        Next = gen_tcp:recv(C, 0, 20), Last = gen_tcp:recv(C, 0, 20),
        Messages = case Active of true -> replies(1); false -> heard() end,
        More = Active andalso not lists:member({tcp_closed, C}, Messages),
        {X, Y, First, Sent, Next, Last, Messages, prim_inet:getstatus(C), gen_tcp:close(A),
            case More of true -> replies(1); false -> heard() end, gen_tcp:recv(C, 0, 20)}
    end) || How <- [[write], [read_write], [write, read_write], [read_write, write], [read_write, read], [read, write]], Active <- [false, true]] end},
    {shuts_before_a_file, fun() -> [begin
        {C, A} = pair([binary, {active, false}, {sndbuf, 100000}, {recbuf, 100000}]), F = file(), file:write_file(F, "from a file"), Me = self(), gen_tcp:send(C, binary:copy(<<"m">>, 3000000)), X = gen_tcp:shutdown(C, How),
        gen_tcp:controlling_process(A, spawn(fun() -> wait(50), Me ! {rest, rest_hash(A)} end)), Y = [file:sendfile(F, C), prim_inet:getstatus(C), gen_tcp:send(C, "hello")], {X, Y, receive {rest, Z} -> Z after 5000 -> none end}
    end || How <- [write, read_write]] end},
    %% But if somebody does wait, that one is told.
    {fails_waiting, fun() -> [begin
        {C, A} = pair([binary, {active, Active}, {show_econnreset, Show}, {exit_on_close, false}, {sndbuf, 100000}, {recbuf, 100000}]), All = binary:copy(<<"m">>, 3000000), Me = self(), inet:setopts(A, [{active, false}]), gen_tcp:send(C, All),
        gen_tcp:controlling_process(A, spawn(fun() -> wait(50), inet:setopts(A, [{linger, {true, 0}}]), gen_tcp:close(A), Me ! done end)), X = gen_tcp:send(C, All), receive done -> until_closed(C, 200) end,
        {X, [case W of send -> gen_tcp:send(C, "hello"); recv -> gen_tcp:recv(C, 0, 20) end || W <- Then], prim_inet:getstatus(C), heard()}
    end || Active <- [false, true], Show <- [true, false], Then <- [[send, send, recv, recv], [recv, send, recv, send]]] end},
    %% Who sends waits if there is too much with what others have left, and only until less than the lower mark is left, not until nothing is.
    {goes_on, fun(Progress) -> [step(Progress, begin
        {C, A} = pair([binary, {active, false}, {sndbuf, 100000}, {recbuf, 100000}, {low_watermark, 500000}, {high_watermark, 1000000}]), Me = self(),
        P = spawn(fun() -> [begin receive go -> ok end, X = gen_tcp:send(C, binary:copy(<<"m">>, N)), {queue_size, Q} = erlang:port_info(C, queue_size), Me ! {sent, X, [Q > Least || Least <- [1000000, 500000, 100000]]} end || N <- [First, Second]], receive stop -> ok end end),
        gen_tcp:controlling_process(C, P),
        X = [begin P ! go, until_sent(C, A, false) end || _ <- [First, Second]], P ! stop, X
    end) || First <- [3000000, 1500000, 1000], Second <- [10, 600000, 3000000]] end},
    %% It is closed, and still has something to write: one can ask about it, but not use it.
    {still_writes, fun(Progress) -> [step(Progress, begin
        {C, A} = pair([binary, {active, false}, {sndbuf, 100000}, {recbuf, 100000}]), Me = self(),
        P = spawn(fun() -> receive go -> ok end, gen_tcp:send(C, binary:copy(<<"m">>, 3000000)), Me ! sent, case How of normal -> ok; port_close -> port_close(C), receive x -> ok end; kill -> receive x -> ok end; _ -> exit(How) end end),
        gen_tcp:controlling_process(C, P), P ! go, receive sent -> wait(20) end, How =:= kill andalso exit(P, kill), wait(20),
        About = fun() -> [case erlang:port_info(C, I) of {_, P} -> owner; {_, X} when I =:= queue_size; I =:= output; I =:= id -> X > 0; X -> X end || I <- [name, links, connected, id, input, output, os_pid, monitors, monitored_by, parallelism, queue_size, registered_name]] end,
        M = monitor(port, C),
        X = [About(), lists:member(C, erlang:ports()), [attempt(F) || F <- [fun() -> gen_tcp:send(C, "x") end, fun() -> gen_tcp:recv(C, 0, 10) end, fun() -> inet:getopts(C, [active]) end, fun() -> inet:peername(C) =:= inet:sockname(A) end,
            fun() -> prim_inet:getstatus(C) end, fun() -> port_command(C, "x") end, fun() -> port_connect(C, self()) end, fun() -> port_control(C, 1, "") end, fun() -> register(still_writes, C) end, fun() -> erlang:port_call(C, 1, x) end,
            fun() -> erlang:port_set_data(C, x) end, fun() -> erlang:port_get_data(C) end, fun() -> gen_tcp:shutdown(C, write) end, fun() -> inet:setopts(C, [{active, true}]) end, fun() -> port_close(C) end]],
            receive {'DOWN', M, port, C, Y} -> Y after 0 -> none end, attempt(fun() -> link(C) end), heard(10), About()],
        {X, rest_hash(A), wait(20), About(), lists:member(C, erlang:ports())}
    end) || How <- [normal, kill, broken, port_close]] end},

    {drops_the_rest, fun() -> [begin
        {C, A} = pair([binary, {active, false}, {show_econnreset, true}, {sndbuf, 100000}, {recbuf, 100000}]), Me = self(),
        {P, M0} = spawn_monitor(fun() -> receive go -> ok end, gen_tcp:send(C, binary:copy(<<"m">>, 3000000)), inet:setopts(C, [{linger, {true, 0}}]), {queue_size, Q} = erlang:port_info(C, queue_size), Me ! {left, Q > 0}, receive on -> ok end,
            case How of close -> gen_tcp:close(C); port_close -> port_close(C); _ -> exit(How) end, Me ! {after_that, erlang:port_info(C, connected)} end),
        gen_tcp:controlling_process(C, P), M = monitor(port, C), P ! go, X = receive {left, L} -> L end, P ! on,
        {X, receive {'DOWN', M, port, C, Y} -> Y after 1000 -> still end, receive {'DOWN', M0, process, P, Z} -> Z after 1000 -> still end, receive {after_that, I} -> I after 0 -> none end, gen_tcp:recv(A, 3000000, 1000), erlang:port_info(C)}
    end || How <- [close, port_close, normal, broken]] end},

    {owner_ends, fun() -> [begin {C, A} = pair([{active, false}]), P = spawn(fun() -> receive go -> exit(Why) end end), gen_tcp:controlling_process(C, P), P ! go, [gen_tcp:recv(A, 0, 200), wait(10), erlang:port_info(C)] end || Why <- [normal, kill, other]] end},
    {owner_changes, fun() -> [begin
        {C, A} = pair([{active, Active}]), Me = self(), gen_tcp:send(A, "before"),
        %% Leave the first message in the old owner's mailbox for controlling_process to move.
        case Active of false -> ok; _ -> until_received(C) end,
        N = case Active of false -> 0; once -> 1; _ -> 2 end,
        P = spawn(fun() -> receive sent -> ok end, Messages = replies(N),
            Me ! {other, Messages, attempt(fun() -> inet:getopts(C, [active]) end)} end),
        X = gen_tcp:controlling_process(C, P), gen_tcp:send(A, "after"), P ! sent,
        {X, replies(case Active of false -> 1; _ -> 2 end)}
    end || Active <- [true, false, once, 3]] end},
    {link_broken, fun() -> {C, A} = pair([{active, false}]), unlink(C), P = spawn_link(fun() -> link(C), exit(broken) end), [heard(), gen_tcp:recv(A, 0, 50), is_pid(P)] end},
    %% More pieces than the system takes at once, of many sizes.
    {many_pieces, fun(Progress) -> [step(Progress, begin
        {C, A} = pair([binary, {active, false}, {packet, Packet}]),
        %% This row returns byte counts, never port numbers. They can coincide.
        erase(ports), D = [binary:copy(<<I>>, Size + I) || I <- lists:seq(1, N)], Size0 = iolist_size(D),
        [gen_tcp:send(C, D), case gen_tcp:recv(A, case Packet of raw -> Size0; _ -> 0 end, 2000) of {ok, X} -> {X =:= iolist_to_binary(D), byte_size(X)}; E -> E end] end) || Packet <- [raw, 2, 4], N <- [1, 16, 17, 40, 200], Size <- [0, 65, 100]] end},
    {many_requests, fun(Progress) -> {C, A} = pair([{active, false}]),
        [begin prim_inet:async_recv(C, 0, 0), case I rem 4096 of 0 -> Progress(); _ -> ok end end || I <- lists:seq(1, 65532)], flush(), [{gen_tcp:send(A, [$a + I]), prim_inet:async_recv(C, 0, 100), heard(10)} || I <- lists:seq(1, 6)] end},

    {files, fun() ->
        {C, A} = pair([binary, {active, false}]), F = file(), file:write_file(F, binary:copy(<<"0123456789">>, 50000)), {ok, D} = file:open(F, [read, raw, binary]), Me = self(),
        P = spawn(fun() -> Me ! {all, rest_hash(A, 400)} end), gen_tcp:controlling_process(A, P),
        X = [file:sendfile(D, C, Offset, N, Options) || {Offset, N, Options} <- [{0, 0, []}, {0, 5, []}, {5, 100000, []}, {499990, 100, []}, {600000, 5, []}, {0, 200000, [{chunk_size, 1000}]}, {-1, 5, []}, {0, 0, [{headers, ["h"]}]}]], Y = file:sendfile(F, C), [X, Y, inet:getstat(C, [send_oct]), gen_tcp:shutdown(C, write), heard(1000)] end},
    %% What somebody sends in the meantime comes after the file, and what was there before in front of it.
    {file_between_data, fun() ->
        {C, A} = pair([binary, {active, false}, {high_watermark, 100000000}]), F = file(), ok = file:write_file(F, binary:copy(<<"file">>, 1000000)), Me = self(),
        ok = gen_tcp:send(C, binary:copy(<<"before">>, 500000)),
        spawn(fun() ->
            wait(50),
            Me ! {others, gen_tcp:send(C, "after"), gen_tcp:send(C, binary:copy(<<"wards">>, 100000))},
            {ok, X} = gen_tcp:recv(A, 3000000, 5000), {ok, Y} = gen_tcp:recv(A, 4000000, 5000), {ok, Z} = gen_tcp:recv(A, 500005, 5000),
            Me ! {all, X =:= binary:copy(<<"before">>, 500000), Y =:= binary:copy(<<"file">>, 1000000), binary:part(Z, 0, 10), erlang:phash2(Z), gen_tcp:recv(A, 0, 20)}
        end),
        [file:sendfile(F, C), heard(2000)] end},
    {file_after_data, fun() -> {C, A} = pair([binary, {active, false}, {high_watermark, 10000000}]), F = file(), gen_tcp:send(C, binary:copy(<<"first">>, 400000)), Me = self(), P = spawn(fun() -> Me ! {all, rest_hash(A, 400)} end), gen_tcp:controlling_process(A, P), [file:sendfile(F, C), gen_tcp:send(C, "last"), gen_tcp:close(C), heard(1000)] end},

    {statistics, fun() -> {C, A} = pair([binary, {active, false}]), [begin gen_tcp:send(C, binary:copy(<<"x">>, N)), gen_tcp:recv(A, N, 100) end || N <- [1, 10, 100, 5, 50, 1000]], [inet:getstat(C, [send_cnt, send_max, send_avg, send_oct, send_pend]), inet:getstat(A, [recv_cnt, recv_max, recv_oct]), inet:getstat(C, [recv_cnt, recv_avg, recv_dvi]), erlang:port_info(A, input)] end},
    {statistics_packets, fun() -> {C, A} = pair([binary, {active, false}, {packet, 2}]), [begin gen_tcp:send(C, binary:copy(<<"x">>, N)), gen_tcp:recv(A, 0, 100) end || N <- [1, 10, 100, 5, 50, 1000]], [inet:getstat(C, [send_cnt, send_max, send_avg, send_oct]), inet:getstat(A), erlang:port_info(A, input)] end},
    {change_packets, fun() -> {C, A} = pair([binary, {active, false}, {packet, http}], [binary, {active, false}]), gen_tcp:send(A, "GET / HTTP/1.1\r\nContent-Length: 9\r\n\r\nbody body\r\n\0\0\0\3abcraw"), wait(20),
        [[gen_tcp:recv(C, 0, 100) || _ <- [1, 2, 3]], gen_tcp:recv(C, 9, 100), inet:setopts(C, [{packet, raw}]), gen_tcp:recv(C, 9, 100), inet:setopts(C, [{packet, line}]), gen_tcp:recv(C, 0, 100), inet:setopts(C, [{packet, 4}]), gen_tcp:recv(C, 0, 100), inet:setopts(C, [{packet, raw}, {active, once}]), heard()] end},
    %% OTP sends more than has a place in the head, with a wrong head.
    {packet_sizes, fun() -> [begin {C, A} = pair([binary, {active, false}, {packet, P}], [binary, {active, false}]), [{Size, gen_tcp:send(C, binary:copy(<<"x">>, Size)), case gen_tcp:recv(A, 0, 30) of {ok, X} -> binary:part(X, 0, min(6, byte_size(X))); E -> E end} || Size <- [0, 1, 255, 256, 65535, 65536], P =/= 1 orelse Size < 256, P =/= 2 orelse Size < 65536] end || P <- [1, 2, 4, line, http, asn1, raw]] end},
    {put_back, fun() -> {C, A} = pair([{active, false}, {packet, line}], []), gen_tcp:send(A, "one\ntwo"), wait(10), [gen_tcp:recv(C, 0, 50), gen_tcp:unrecv(C, "new\nal"), gen_tcp:unrecv(C, "newer\n"), gen_tcp:recv(C, 0, 50), gen_tcp:recv(C, 0, 50), gen_tcp:send(A, "\n"), gen_tcp:recv(C, 0, 50), inet:setopts(C, [{active, once}]), gen_tcp:unrecv(C, "now\nand\n"), heard(), inet:setopts(C, [{active, true}]), heard()] end},
    {recv_waits, fun() -> {C, A} = pair([binary, {active, false}]), Me = self(), spawn(fun() -> Me ! {got, gen_tcp:recv(C, 10, 2000)} end), wait(20), [begin gen_tcp:send(A, "abc"), wait(5) end || _ <- [1, 2, 3, 4]], X = replies(1), [X, gen_tcp:recv(C, 0, 50)] end},
    {recv_active, fun() -> {C, _} = pair([binary, {active, true}]), [gen_tcp:recv(C, 0, 20), gen_tcp:recv(C, 0), inet:setopts(C, [{active, once}]), gen_tcp:recv(C, 5, 20)] end},
    {recv_then_active, fun() -> {C, A} = pair([binary, {active, false}]), {ok, _} = prim_inet:async_recv(C, 0, 1000), [inet:setopts(C, [{active, true}]), gen_tcp:send(A, "to whom"), replies(1), gen_tcp:send(A, "and now"), replies(1)] end},
    {recv_closed, fun() -> {C, _} = pair([binary, {active, false}]), Me = self(), spawn(fun() -> Me ! {got, gen_tcp:recv(C, 0)} end), wait(20), [gen_tcp:close(C), replies(1)] end},
    {names_of_ports, fun() -> [inet:getservbyname(N, P) || {N, P} <- [{http, tcp}, {"https", tcp}, {ssh, tcp}, {domain, udp}, {nothing, tcp}, {http, other}]] ++ [inet:getservbyport(N, P) || {N, P} <- [{80, tcp}, {443, tcp}, {53, udp}, {1, other}, {50000, tcp}]] end},
    {names_of_hosts, fun() -> [inet:gethostname(), inet:getaddr("localhost", inet), inet:getaddr({1, 2, 3, 4}, inet), inet:getaddrs("127.0.0.1", inet), inet:getaddr("::1", inet6), inet:getaddr(localhost, inet), element(1, inet:gethostbyname("localhost")), inet:getaddr("not a name", inet)] end},
    {interfaces, fun() -> {ok, L} = inet:getifaddrs(), {ok, Names} = inet:getiflist(), [lists:usort([N || {N, _} <- L]) =:= lists:usort([N || {N, _} <- L] ++ Names), length(Names), [E || {"lo0", _} = E <- L], inet:ifget("lo0", [addr, netmask, flags, mtu, hwaddr, broadaddr, dstaddr]), inet:ifget("nothing", [addr, flags]), inet:ifget("lo0", [other])] end},
    %% Nothing changes, because there is none of that name.
    {names_of_interfaces, fun() -> [[inet:ifget(lists:duplicate(N, $x), [addr, mtu]) || N <- [0, 1, 15, 16, 40, 255, 256]], [attempt(fun() -> inet:ifget(X, [mtu]) end) || X <- [lo0, "lo0" ++ lists:duplicate(20, 0), ["lo", $0], [300], []]],
        [attempt(fun() -> inet:ifset("nothing0", O) end) || O <- [[], [{addr, {1, 2, 3, 4}}], [{addr, {1, 2, 3, 4, 5, 6, 7, 8}}], [{addr, any}], [{netmask, loopback}], [{broadaddr, {1, 2, 3, 4}}, {dstaddr, {1, 2, 3, 4}}], [{mtu, 1500}, {flags, [up]}], [{mtu, x}], [{flags, [down]}], [{hwaddr, "abc"}, {mtu, -1}], [{other, 1}]]],
        [inet:ifset(lists:duplicate(N, $x), [{mtu, 1500}]) || N <- [0, 1, 40, 256]]] end},
    %% An adopted descriptor is borrowed. Close its aliases before the original owner.
    {adopted, fun() ->
        {C, A} = pair([binary, {active, false}]), {ok, Fd} = inet:getfd(C), {ok, D} = gen_tcp:fdopen(Fd, [binary, {active, false}]),
        Same = inet:peername(D) =:= inet:peername(C), Sent = gen_tcp:send(D, "through the other"), Got = gen_tcp:recv(A, 0, 100),
        {ok, U} = gen_udp:open(0, [{fd, Fd}, {active, false}]),
        Answer = [Same, Sent, Got, [prim_inet:getstatus(U), inet:peername(U), prim_inet:ignorefd(U, true)],
            prim_inet:ignorefd(C, true), prim_inet:ignorefd(D, true), gen_tcp:close(D), prim_inet:getstatus(C), gen_tcp:recv(A, 0, 20)],
        ok = gen_udp:close(U), {ok, _} = inet:peername(C), Answer end},
    {adopted_connected, fun() ->
        {ok, B} = gen_udp:open(0, [{ip, ?HERE}, {active, false}]), {ok, N} = inet:port(B), {ok, U} = gen_udp:open(0, [{ip, ?HERE}, {active, false}]), ok = gen_udp:connect(U, ?HERE, N),
        {ok, Fd} = inet:getfd(U), {ok, T} = gen_tcp:fdopen(Fd, [{active, false}]),
        Answer = [prim_inet:getstatus(T), gen_tcp:send(T, "one"), prim_inet:ignorefd(T, true), prim_inet:ignorefd(U, true), gen_udp:recv(B, 1, 50) =/= none],
        ok = prim_inet:ignorefd(T, false), ok = gen_tcp:close(T), {ok, _} = inet:peername(U), Answer end},
    {adopted_listener, fun() ->
        {ok, L} = gen_tcp:listen(0, [{ip, ?HERE}]), {ok, Fd} = inet:getfd(L), {ok, N} = inet:port(L),
        {ok, M} = gen_tcp:listen(0, [{fd, Fd}, {active, false}]), X = prim_inet:ignorefd(L, true),
        {ok, C} = gen_tcp:connect(?HERE, N, []), {ok, A} = gen_tcp:accept(M),
        Answer = [X, gen_tcp:send(C, "x"), gen_tcp:recv(A, 0), inet:port(M) =:= {ok, N}],
        ok = gen_tcp:close(M), {ok, N} = inet:port(L), ok = gen_tcp:close(L), Answer end}
].

replies_from(P, Ref) ->
    receive {'DOWN', Ref, process, P, normal} -> heard(0) end.
until_released(R) ->
    case erlang:port_info(R) of undefined -> ok; _ -> wait(1), until_released(R) end.

until_received(S) -> until_received(S, 1).
until_received(S, N) ->
    {ok, [{recv_cnt, Count}]} = inet:getstat(S, [recv_cnt]),
    if Count >= N -> ok; true -> wait(1), until_received(S, N) end.

%% Only drain a busy sender. A late reply alone says nothing about back pressure.
until_sent(C, A, Waited) ->
    receive {sent, X, Left} -> {Waited, X, Left}
    after 0 ->
        {ok, Status} = prim_inet:getstatus(C),
        case lists:member(busy, Status) of
            true -> {ok, _} = gen_tcp:recv(A, 20000, 1000), until_sent(C, A, true);
            false -> wait(1), until_sent(C, A, Waited)
        end
    end.

udp_pair(Family, Address, Options) ->
    {ok, S} = gen_udp:open(0, [Family, {ip, Address}, {active, false}]), {ok, R} = gen_udp:open(0, [Family, {ip, Address}, {active, false} | Options]),
    port(sending, S), port(receiving, R),
    {S, R}.
udp_messages(Options, Way) ->
    {S, R} = udp_pair(inet, ?HERE, Options), {ok, N} = inet:port(R),
    Send = fun() -> [gen_udp:send(S, ?HERE, N, D) || D <- ["one", "", <<"three">>, ["fo", $u | <<"r">>], "x", binary:copy(<<"long">>, 100)]] end,
    Said = case Way of
        passive -> Send(), wait(10), [gen_udp:recv(R, 0, 50) || _ <- lists:seq(1, 7)];
        active -> inet:setopts(R, [{active, true}]), Send(), replies(6);
        once -> Send(), [{inet:setopts(R, [{active, once}]), replies(Count), inet:getopts(R, [active])} || Count <- [1, 1, 1, 1, 1, 1, 0]];
        %% Two datagrams and the passive message, then a final empty turn.
        counted -> Send(), [{inet:setopts(R, [{active, 2}]), replies(Count), inet:getopts(R, [active])} || Count <- [3, 3, 3, 0]]
    end,
    gen_udp:close(S), gen_udp:close(R),
    %% The address comes before the data there.
    {Options, Way, say(case Options of [binary, {deliver, port}] when Way =/= passive -> without_address(Said); _ -> Said end)}.
without_address([H | T]) -> [without_address(H) | without_address(T)];
without_address({S, {data, <<F, _:16, More/binary>>}}) -> {S, {data, <<F, More/binary>>}};
without_address(T) when is_tuple(T) -> list_to_tuple(without_address(tuple_to_list(T)));
without_address(X) -> X.
udp_extra(Family, Address, Options, Way) ->
    {S, R} = udp_pair(Family, Address, Options), {ok, N} = inet:port(R),
    inet:setopts(S, [O || {K, _} = O <- Options, lists:member(K, [tos, ttl, tclass])]),
    gen_udp:send(S, Address, N, "extra"),
    {Options, case Way of passive -> gen_udp:recv(R, 0, 100); active -> inet:setopts(R, [{active, true}]), heard() end}.

large(Options, Size, Progress) ->
    {C, A} = pair([binary, {active, false}] ++ Options, [binary, {active, false}] ++ Options),
    Data = binary:copy(<<"0123456789">>, Size div 10),
    Me = self(),
    P = spawn_link(fun() -> receive go -> Me ! {sent, gen_tcp:send(C, Data), gen_tcp:send(C, "end")} end end),
    gen_tcp:controlling_process(C, P),
    Active = proplists:get_value(active, Options, false),
    ok = inet:setopts(A, [{active, Active}]), P ! go,
    X = all_of(A, Active, byte_size(Data) + 3, [], Progress),
    {Options, X =:= <<Data/binary, "end">>, receive {sent, _, _} = Y -> Y end}.
all_of(_, _, 0, All, _) -> iolist_to_binary(lists:reverse(All));
all_of(A, Active, N, All, Progress) ->
    %% A large transfer may take many reads. Bound the gap between chunks,
    %% without abandoning a busy sender while it still needs us to read.
    %% In active mode the last bytes can already be in the mailbox when recv says closed.
    Next = case Active of
        true -> receive {tcp, A, D} -> {ok, D}; {tcp_closed, A} -> closed; {tcp_error, A, Reason} -> {error, Reason} end;
        false -> gen_tcp:recv(A, 0)
    end,
    case Next of
        {ok, B} when byte_size(B) > 0 ->
            Progress(), all_of(A, Active, N - byte_size(B), [B | All], Progress);
        Why -> {Why, N}
    end.
%% Sends until it does not go on.
fill(C) -> case gen_tcp:send(C, binary:copy(<<"fill">>, 25000)) of ok -> fill(C); Why -> Why end.
fill_quickly(_, 0) -> ok;
fill_quickly(C, N) -> true = port_command(C, [<<0, 2, 131, 106>>, binary:copy(<<"fill">>, 2500)], [nosuspend]), fill_quickly(C, N - 1).
slow(Options) ->
    {C, A} = pair([binary, {active, false} | Options]),
    X = fill(C), Y = prim_inet:getstatus(C),
    {Options, X, Y, [gen_tcp:send(C, "more") || {ok, []} =:= Y], gen_tcp:recv(C, 0, 10), gen_tcp:close(C), byte_size(element(2, gen_tcp:recv(A, 100, 100)))}.
rest_hash(A) -> rest_hash(A, 3000).
rest_hash(A, Ms) -> rest_hash(A, Ms, erlang:md5_init(), 0).
rest_hash(A, Ms, State, N) -> case gen_tcp:recv(A, 0, Ms) of {ok, D} -> rest_hash(A, Ms, erlang:md5_update(State, D), N + byte_size(D)); Why -> {N, erlang:phash2(erlang:md5_final(State)), Why} end.

%% The other side has gone or been cut off, and one goes on: who asks first hears why, and the next one something else.
ends() -> [{lists:concat(["end_", Steps, "_", Exits, "_", Active]), fun(Progress) ->
        [begin
            Reply = after_the_end(Exits, Active, Show, First, Second, Read, Steps),
            Progress(),
            Reply
        end || Show <- [false, true], First <- [shutdown, too_long], Second <- [reset, close], Read <- [0, 1]]
    end}
    || Steps <- ["srsr", "srrs", "ssrs", "sars", "sasr", "swbr", "wsbs", "Arssa", "Asrsa", "Aasrs", "Aswbs"], Exits <- [false, true], Active <- [true, false]].
after_the_end(Exits, Active, Show, First, Second, Read, Steps) ->
    {C, A} = pair([binary, {active, false}, {packet, 4}, {packet_size, 10}, {exit_on_close, Exits}, {show_econnreset, Show}], [binary, {active, false}]),
    process_flag(trap_exit, true),
    inet:setopts(C, [{active, Active}]),
    case First of shutdown -> gen_tcp:shutdown(A, write); too_long -> gen_tcp:send(A, <<11:32, "12345678901">>) end,
    X = case {Active, First} of
        {true, shutdown} -> replies(1);
        {true, too_long} -> replies(2);
        {false, _} -> heard(20)
    end,
    Second =:= reset andalso inet:setopts(A, [{linger, {true, 0}}]),
    gen_tcp:close(A), wait(20),
    Passive = hd(Steps) =/= $A andalso inet:setopts(C, [{active, false}]),
    [X, heard(0), Passive, [gen_tcp:recv(C, 0, 5) || _ <- lists:seq(1, Read)], gen_tcp:send(C, "x"), heard(20),
        [{case Step of
            $s -> gen_tcp:send(C, "x");
            $r -> gen_tcp:recv(C, 0, 5);
            $a -> inet:setopts(C, [{active, true}]);
            $w -> gen_tcp:shutdown(C, write);
            $b -> gen_tcp:shutdown(C, read_write)
        end, heard(10), prim_inet:getstatus(C)} || Step <- Steps, Step =/= $A]].

%% ---- random steps

%% Two connections at once, with the same kind of packets on both sides. What has been sent and not received yet is known, so nobody has to
%% guess how long to wait: `Due` has it for each of the four ends, as a list of packets, or the bytes if there are no packets.
steps_of(R) ->
    {Kind, S1} = pick([raw, raw, raw, 1, 2, 4, line, tpkt], R * 7919 + 1), {Family, S2} = pick([inet, inet, inet6, local], S1),
    {Mode, S3} = pick([binary, list], S2), {Header, S4} = pick([0, 0, 0, 1, 5], S3),
    %% A send can add 9000 bytes to 6000 still unread. Leave room in the TCP
    %% window for both and their headers, even when the driver reads 2000 at a time.
    Recbuf = case Family =:= local orelse Kind =:= 1 orelse Kind =:= line of true -> 4000; false -> 32768 end,
    {Buffer, S5} = pick([[], [], [{buffer, 100}], [{buffer, 2000}, {recbuf, Recbuf}]], S4),
    Options = [Mode, {header, Header}, {packet, Kind}, {active, false}] ++ Buffer,
    Ends = lists:append([joined(Family, Options) || _ <- [1, 2]]),
    None = case Kind of raw -> <<>>; _ -> [] end,
    {Lines, {Due, _}} = lists:mapfoldl(fun(I, {DueI, SI}) ->
        {W, SJ} = random(4, SI),
        {Wanted, SK} = pick([send, send, send, send, send, recv, recv, some, once, active, counted, back, mode, options, statistics, name], SJ),
        %% Nobody reads while something is sent, so no more is sent than there is certainly room for.
        What = case iolist_size(maps:get(W bxor 1, DueI)) > 6000 of true when Wanted =:= send -> name; _ -> Wanted end,
        {Said, Left, SL} = one_step(What, Kind, lists:nth(W + 1, Ends), maps:get(W, DueI), SK),
        %% What is sent comes at the other end.
        Next = case What of send -> maps:update_with(W bxor 1, fun(Had) -> followed(Had, Left) end, DueI); _ -> DueI#{W := Left} end,
        {{lists:concat(["sockets:", What]), steps:number(R, I), say(Said)}, {Next, SL}}
    end, {#{0 => None, 1 => None, 2 => None, 3 => None}, S5}, lists:seq(1, 96)),
    [C1, A1, C2, A2] = Ends,
    %% Who closes has read everything, or the other side would lose what it has not read yet, or would not.
    Last = [{gen_tcp:shutdown(C1, write), until_closed(A1, Kind, maps:get(1, Due)), gen_tcp:close(A1), until_closed(C1, Kind, maps:get(0, Due))}, {all_due(C2, Kind, maps:get(2, Due)), gen_tcp:close(C2), until_closed(A2, Kind, maps:get(3, Due))}],
    [{"sockets:pair", steps:number(R, 0), {Kind, Family, Options}} | Lines] ++ [{"sockets:last", steps:number(R, 97), say(Last)}].
joined(Family, Options) ->
    {Where, More} = case Family of inet -> {?HERE, []}; inet6 -> {{0, 0, 0, 0, 0, 0, 0, 1}, [inet6]}; local -> F = file(), file:delete(F), {{local, F}, [local]} end,
    {ok, L} = gen_tcp:listen(0, More ++ [{ip, Where} | Options]),
    {ok, N} = case Family of local -> {ok, 0}; _ -> inet:port(L) end,
    {ok, C} = gen_tcp:connect(Where, N, More ++ Options),
    {ok, A} = gen_tcp:accept(L),
    gen_tcp:close(L),
    [C, A].
packet_of(line, D) -> <<D/binary, "\n">>;
packet_of(tpkt, D) -> <<3, 0, (byte_size(D) + 4):16, D/binary>>;
packet_of(_, D) -> D.
followed(Had, New) when is_binary(Had) -> <<Had/binary, New/binary>>;
followed(Had, New) -> Had ++ [New].
bytes(X) -> iolist_to_binary(X).

%% What is said, and what is still due, or for `send` what comes at the other end.
one_step(send, Kind, S, _, S0) ->
    {N, S1} = pick([0, 1, 3, 20, 98, 99, 100, 101, 250, 2000, 9000], S0), {Letter, S2} = random(26, S1), {Way, S3} = random(3, S2),
    Size = case Kind of 1 -> min(N, 255); line -> min(N, 98); _ -> N end,
    Packet = packet_of(Kind, binary:copy(<<($a + Letter)>>, Size)),
    {gen_tcp:send(S, case Way of 0 -> Packet; 1 -> binary_to_list(Packet); 2 -> [[], binary:part(Packet, 0, byte_size(Packet) div 2), [binary:part(Packet, byte_size(Packet) div 2, (byte_size(Packet) + 1) div 2)]] end), Packet, S3};
one_step(What, _, S, Due, S0) when Due =:= <<>>, What =/= back; Due =:= [], What =/= back ->
    {case What of
        recv -> gen_tcp:recv(S, 0, 2);
        some -> gen_tcp:recv(S, 5, 2);
        once -> [inet:setopts(S, [{active, once}]), heard(1), inet:getopts(S, [active]), inet:setopts(S, [{active, false}])];
        active -> [inet:setopts(S, [{active, true}]), inet:getopts(S, [active]), heard(1), gen_tcp:recv(S, 0, 1), inet:setopts(S, [{active, false}])];
        counted -> [inet:setopts(S, [{active, 3}]), inet:setopts(S, [{active, -1}]), inet:getopts(S, [active]), inet:setopts(S, [{active, false}]), heard(1)];
        _ -> about(What, S)
    end, Due, S0};
one_step(recv, raw, S, Due, S0) -> {bytes_of(fun() -> gen_tcp:recv(S, 0, 5000) end, byte_size(Due)), <<>>, S0};
one_step(recv, _, S, [_ | More], S0) -> {gen_tcp:recv(S, 0, 5000), More, S0};
one_step(some, raw, S, Due, S0) -> {N, S1} = random(byte_size(Due), S0), <<_:(N + 1)/binary, More/binary>> = Due, {gen_tcp:recv(S, N + 1, 5000), More, S1};
one_step(some, _, S, Due, S0) -> {gen_tcp:recv(S, 5, 2), Due, S0};
one_step(once, raw, S, Due, S0) -> {bytes_of(fun() -> ok = inet:setopts(S, [{active, once}]), told(S) end, byte_size(Due)), <<>>, S0};
one_step(once, _, S, [_ | More], S0) -> {[inet:setopts(S, [{active, once}]), told(S), inet:getopts(S, [active])], More, S0};
one_step(active, raw, S, Due, S0) -> {[inet:setopts(S, [{active, true}]), bytes_of(fun() -> told(S) end, byte_size(Due)), inet:setopts(S, [{active, false}])], <<>>, S0};
one_step(active, _, S, Due, S0) -> {[inet:setopts(S, [{active, true}]), [told(S) || _ <- Due], inet:setopts(S, [{active, false}])], [], S0};
one_step(counted, raw, S, Due, S0) -> {bytes_of(fun() -> ok = inet:setopts(S, [{active, 1}]), X = told(S), receive {tcp_passive, S} -> X after 5000 -> late end end, byte_size(Due)), <<>>, S0};
one_step(counted, _, S, Due, S0) ->
    {N, S1} = pick([1, 2, 3, 5], S0), Set = inet:setopts(S, [{active, N}]),
    Said = [told(S) || _ <- lists:sublist(Due, N)],
    {[Set, Said, if length(Due) >= N -> receive {tcp_passive, S} -> passive after 5000 -> late end; true -> inet:getopts(S, [active]) end, inet:setopts(S, [{active, false}])], lists:nthtail(min(N, length(Due)), Due), S1};
%% Whole packets are put back, and never nothing: after `unrecv(S, "")` with nothing in the buffer the next thing OTP says is `emsgsize`,
%% and the connection is closed. Its buffer is then as long as what was put back, so part of a line is a line too.
one_step(back, raw, S, Due, S0) -> {N, S1} = pick([1, 10, 3000], S0), D = binary:copy(<<"-">>, N), {gen_tcp:unrecv(S, D), <<D/binary, Due/binary>>, S1};
one_step(back, Kind, S, Due, S0) ->
    {N, S1} = pick([0, 1, 10, 90], S0), D = packet_of(Kind, binary:copy(<<"-">>, N)),
    {gen_tcp:unrecv(S, case Kind of 1 -> [N, D]; 2 -> [<<N:16>>, D]; 4 -> [<<N:32>>, D]; _ -> D end), [D | Due], S1};
one_step(mode, _, S, Due, S0) -> {O, S1} = pick([binary, list, {header, 0}, {header, 2}, {mode, binary}, {nodelay, true}, {deliver, term}, {packet_size, 20000}], S0), {inet:setopts(S, [O]), Due, S1};
one_step(What, _, S, Due, S0) -> {about(What, S), Due, S0}.
about(options, S) -> inet:getopts(S, [active, packet, mode, header, buffer, nodelay, exit_on_close, packet_size]);
about(statistics, S) -> inet:getstat(S, [send_cnt, send_oct, send_max, send_avg]);
about(name, S) -> {prim_inet:getstatus(S), case inet:peername(S) of {ok, {_, N}} when is_integer(N) -> peer; X -> X end};
about(What, S) -> {What, prim_inet:getstatus(S)}.
told(S) -> receive {tcp, S, X} -> {ok, X} after 5000 -> late end.
%% So many bytes, in however many parts they come. Whether as a list or with a head is asked for whole packets.
bytes_of(Do, N) -> bytes_of(Do, N, <<>>).
bytes_of(_, 0, Had) -> Had;
bytes_of(Do, N, Had) -> case Do() of {ok, X} -> B = bytes(X), bytes_of(Do, N - byte_size(B), <<Had/binary, B/binary>>); Why -> {Why, N, Had} end.
all_due(S, raw, Due) -> bytes_of(fun() -> gen_tcp:recv(S, 0, 5000) end, byte_size(Due));
all_due(S, _, Due) -> [gen_tcp:recv(S, 0, 5000) || _ <- Due].
until_closed(S, Kind, Due) -> {all_due(S, Kind, Due), gen_tcp:recv(S, 0, 5000), gen_tcp:recv(S, 0, 1000)}.
