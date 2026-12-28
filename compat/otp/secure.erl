%% TLS, DTLS and HTTP with OTP's own `ssl` and `inets`, between two systems. secure.py starts a server and a client, on the BEAM and on
%% this project's VM in all four ways, and what the client and the server say has to be the same.
-module(secure).
-export([make/0, server/0, client/0]).
-compile(nowarn_deprecated_catch).
-include_lib("inets/include/httpd.hrl").

say(What, X) -> io:format("~s ~0p~n", [What, X]).

%% ---- certificates, made once and by the BEAM

make() ->
    [Name, Kind] = init:get_plain_arguments(),
    Key = case Kind of "ec" -> {namedCurve, secp256r1}; "rsa" -> {rsa, 2048, 65537} end, O = [{digest, sha256}, {key, Key}],
    Chain = #{root => O, intermediates => [O], peer => O},
    Made = [public_key:pkix_test_data(#{server_chain => Chain, client_chain => Chain}) || _ <- [1, 2]],
    ok = file:write_file(Name, term_to_binary(Made)).

certificates() -> {ok, B} = file:read_file("certificates"), binary_to_term(B).

%% ---- what is tried, in the same order on both sides

%% Name, options of the server, options of the client, what both do then.
cases() ->
    [#{server_config := S, client_config := C}, #{client_config := Other}] = certificates(),
    Both = fun(More) -> {More ++ S, More ++ C} end,
    [{lists:concat([V, " ", Name]), [{versions, [V]} | So], [{versions, [V]} | Co], Do} || V <- ['tlsv1.2', 'tlsv1.3'], {Name, {So, Co}, Do} <- [
        {echo, Both([]), fun echo/2},
        {both_known, {[{verify, verify_peer}, {fail_if_no_peer_cert, true} | S], C}, fun echo/2},
        {client_unknown, {[{verify, verify_peer}, {fail_if_no_peer_cert, true} | S], [{verify, verify_none}, {server_name_indication, disable}]}, fun refused/2},
        {server_unknown, {S, Other}, fun echo/2},
        {other_name, {S, lists:keydelete(server_name_indication, 1, C) ++ [{server_name_indication, "somebody.else"}]}, fun echo/2},
        {protocols, {[{alpn_preferred_protocols, [<<"h2">>, <<"http/1.1">>]} | S], [{alpn_advertised_protocols, [<<"http/1.1">>, <<"x">>]} | C]}, fun echo/2},
        {no_protocol, {[{alpn_preferred_protocols, [<<"h2">>]} | S], [{alpn_advertised_protocols, [<<"x">>]} | C]}, fun echo/2},
        {packets, Both([{packet, 4}]), fun packets/2},
        {lines, Both([{packet, line}]), fun lines/2},
        {active, Both([]), fun active/2},
        {counted, Both([]), fun counted/2},
        {much, Both([]), fun much/2},
        {half_closed, Both([]), fun half_closed/2},
        {new_keys, Both([]), fun new_keys/2},
        {upgraded, Both([]), fun echo/2}]] ++
    [{"no version in common", [{versions, ['tlsv1.3']} | S], [{versions, ['tlsv1.2']} | C], fun echo/2},
     {"dtls", [{protocol, dtls}, {versions, ['dtlsv1.2']} | S], [{protocol, dtls}, {versions, ['dtlsv1.2']} | C], fun datagrams/2}].

server() ->
    {ok, _} = application:ensure_all_started(ssl),
    [begin
        Address = {ip, {127, 0, 0, 1}}, Usual = [Address, binary, {active, false}, {reuseaddr, true}],
        case lists:suffix("upgraded", Name) of
            true ->
                {ok, L} = gen_tcp:listen(0, Usual), {ok, N} = inet:port(L), tell(I, N),
                {ok, T} = gen_tcp:accept(L, 30000), {ok, <<"please">>} = gen_tcp:recv(T, 6, 30000), ok = gen_tcp:send(T, "yes"),
                served(Name, ssl:handshake(T, So, 30000), Do);
            false ->
                {ok, L} = ssl:listen(0, Usual ++ So), {ok, {_, N}} = ssl:sockname(L), tell(I, N),
                {ok, H} = ssl:transport_accept(L, 30000),
                served(Name, ssl:handshake(H, 30000), Do), ssl:close(L)
        end
    end || {I, {Name, So, _, Do}} <- lists:enumerate(cases())],
    http_server().
served(Name, {ok, S}, Do) -> say(Name, catch Do(server, S)), ssl:close(S);
served(Name, {error, Why}, _) -> say(Name, short(Why)).

client() ->
    {ok, _} = application:ensure_all_started(ssl),
    [begin
        N = told(I), Usual = [binary, {active, false}],
        Made = case lists:suffix("upgraded", Name) of
            true -> {ok, T} = gen_tcp:connect({127, 0, 0, 1}, N, Usual), ok = gen_tcp:send(T, "please"), {ok, <<"yes">>} = gen_tcp:recv(T, 3, 30000), ssl:connect(T, named(Co), 30000);
            false -> ssl:connect({127, 0, 0, 1}, N, Usual ++ named(Co), 30000)
        end,
        case Made of
            {ok, S} ->
                {ok, Known} = ssl:connection_information(S, [protocol, selected_cipher_suite, session_resumption]),
                say(Name, {Known, ssl:negotiated_protocol(S), catch Do(client, S)}), ssl:close(S);
            {error, Why} -> say(Name, short(Why))
        end
    end || {I, {Name, _, Co, Do}} <- lists:enumerate(cases())],
    http_client().

%% The certificates are for the name of this computer at the time they were made.
named(Co) -> case lists:keymember(server_name_indication, 1, Co) of true -> Co; false -> [{server_name_indication, disable} | Co] end.
%% Without the lines of the program.
short({tls_alert, {What, Text}}) -> {alert, What, re:replace(Text, " at [a-z_0-9]+\\.erl:[0-9]+", "", [{return, binary}])};
short(Why) -> Why.

%% The number of the port, in a file.
tell(I, N) -> F = lists:concat([port, I]), ok = file:write_file(F ++ ".new", integer_to_list(N)), ok = file:rename(F ++ ".new", F).
told(I) -> told(lists:concat([port, I]), 600).
told(_, 0) -> exit(nobody_there);
told(F, K) -> case file:read_file(F) of {ok, B} -> binary_to_integer(B); _ -> receive after 50 -> told(F, K - 1) end end.

%% ---- what they do

bytes(N) -> << <<(I * 7 + I bsr 8)>> || <<I:32>> <= << <<I:32>> || I <- lists:seq(1, N)>> >>.

echo(server, S) -> back(S, 0);
%% The compiler may do what comes after `++` first, so what has an order is said one after the other.
echo(client, S) -> X = [begin D = bytes(N), ok = ssl:send(S, D), ssl:recv(S, N, 30000) =:= {ok, D} end || N <- [1, 100, 16384, 16385, 200000]], {X, ssl:recv(S, 0, 20)}.
back(S, N) -> case ssl:recv(S, 0, 30000) of {ok, D} -> ok = ssl:send(S, D), back(S, N + byte_size(D)); Why -> {N, Why} end.

%% With TLS 1.3 a client is done before the server has looked at what it sent, and hears later that it was not enough.
refused(server, S) -> back(S, 0);
refused(client, S) -> {error, Why} = ssl:recv(S, 0, 30000), short(Why).

packets(server, S) -> [begin {ok, D} = ssl:recv(S, 0, 30000), ok = ssl:send(S, D), byte_size(D) end || _ <- [1, 2, 3, 4]];
packets(client, S) -> [ok = ssl:send(S, bytes(N)) || N <- [0, 1, 1000, 100000]], [begin {ok, D} = ssl:recv(S, 0, 30000), D =:= bytes(N) end || N <- [0, 1, 1000, 100000]].

lines(server, S) -> X = [ssl:recv(S, 0, 30000) || _ <- [1, 2, 3]], {X, ssl:send(S, "good\nbye\n")};
lines(client, S) -> X = [ssl:send(S, Y) || Y <- ["one\ntw", "o\n", "three\n"]], {X, [ssl:recv(S, 0, 30000) || _ <- [1, 2]]}.

active(server, S) -> ok = ssl:setopts(S, [{active, true}]), X = heard(S, 1101, <<>>), ok = ssl:send(S, X), {X =:= <<(bytes(1000))/binary, (bytes(101))/binary>>, receive {ssl_closed, _} -> closed after 30000 -> late end};
active(client, S) -> ok = ssl:send(S, bytes(1000)), ok = ssl:send(S, bytes(101)), {ok, X} = ssl:recv(S, 1101, 30000), ok = ssl:setopts(S, [{active, once}]), {byte_size(X), ssl:getopts(S, [active])}.
heard(_, 0, Had) -> Had;
heard(S, N, Had) -> receive {ssl, _, D} -> heard(S, N - byte_size(D), <<Had/binary, D/binary>>) after 30000 -> {late, N} end.

counted(server, S) -> [begin ok = ssl:send(S, <<I>>), {ok, <<I>>} = ssl:recv(S, 1, 30000) end || I <- [1, 2, 3]], sent;
%% The socket in a message need not be the same term as the one that `connect` has returned.
counted(client, S) -> ok = ssl:setopts(S, [{active, 2}]), X = [receive {ssl, _, <<I>>} -> ok = ssl:send(S, <<I>>) after 30000 -> late end || I <- [1, 2]], [X, receive {ssl_passive, _} -> passive after 30000 -> late end, ssl:recv(S, 1, 30000), ssl:send(S, <<3>>)].

much(server, S) -> {ok, D} = ssl:recv(S, 5000000, 60000), ok = ssl:send(S, crypto:hash(sha256, D)), byte_size(D);
much(client, S) -> D = binary:copy(bytes(1000), 5000), ok = ssl:send(S, D), ssl:recv(S, 32, 60000) =:= {ok, crypto:hash(sha256, D)}.

half_closed(server, S) -> [ssl:recv(S, 5, 30000), ssl:recv(S, 1, 30000), ssl:recv(S, 1, 30000)];
%% Whoever closes a connection after the other side has done so hears that nobody is there, but not if both do it at once: so only that it ends.
half_closed(client, S) -> [ssl:send(S, "first"), case ssl:shutdown(S, read_write) of {error, enotconn} -> ok; X -> X end].

new_keys(server, S) -> back(S, 0);
new_keys(client, S) -> {ok, [{protocol, V}]} = ssl:connection_information(S, [protocol]), [ssl:send(S, "a"), ssl:recv(S, 1, 30000), case V of 'tlsv1.3' -> ssl:update_keys(S, read_write); _ -> ssl:renegotiate(S) end, ssl:send(S, "b"), ssl:recv(S, 1, 30000)].

-define(DTLS_ACK, <<$A>>).

%% Only the confirmed fixture waits for the peer before the ordinary close.
datagrams(Role, S) ->
    try confirmed_datagrams(Role, S)
    catch _:_ -> dtls_failure(exchange_failed, failed)
    end.

confirmed_datagrams(server, S) ->
    Sizes = [begin {ok, D} = ssl:recv(S, 0, 30000), ok = ssl:send(S, D), byte_size(D) end || _ <- [1, 2, 3]],
    case ssl:recv(S, 0, 30000) of
        {ok, ?DTLS_ACK} -> Sizes;
        {ok, _} -> dtls_failure(wrong_ack, Sizes);
        {error, closed} -> dtls_failure(ack_closed, Sizes);
        {error, timeout} -> dtls_failure(ack_timeout, Sizes);
        _ -> dtls_failure(ack_error, Sizes)
    end;
confirmed_datagrams(client, S) ->
    Checks = [begin ok = ssl:send(S, bytes(N)), ssl:recv(S, 0, 30000) =:= {ok, bytes(N)} end || N <- [1, 100, 1000]],
    case Checks of
        [true, true, true] ->
            case ssl:send(S, ?DTLS_ACK) of
                ok -> Checks;
                _ -> dtls_failure(ack_send_failed, Checks)
            end;
        _ -> dtls_failure(echo_mismatch, Checks)
    end.

%% The oracle checks line counts even when the stock pair fails identically.
dtls_failure(Reason, Result) ->
    say("dtls", Reason),
    Result.

%% ---- HTTP, with and without TLS

http_server() ->
    {ok, _} = application:ensure_all_started(inets), [#{server_config := S} | _] = certificates(),
    ok = filelib:ensure_dir("www/x"), ok = file:write_file("www/index.html", "<p>hello</p>"), ok = file:write_file("www/large.bin", bytes(300000)),
    [begin
        {ok, P} = inets:start(httpd, [{port, 0}, {bind_address, {127, 0, 0, 1}}, {server_name, "here"}, {server_root, "."}, {document_root, "www"}, {directory_index, ["index.html"]}, {mime_types, [{"html", "text/html"}, {"bin", "application/octet-stream"}]} | More]),
        [{port, N}] = httpd:info(P, [port]), tell(Name, N)
    end || {Name, More} <- [{http, []}, {https, [{socket_type, {ssl, S}}]}]],
    0 = told(done), say("http", served).

http_client() ->
    {ok, _} = application:ensure_all_started(inets), [#{client_config := C} | _] = certificates(),
    [begin
        N = told(Kind), Url = fun(On) -> lists:concat([Kind, "://127.0.0.1:", N, On]) end, O = case Kind of https -> [{ssl, named(C)}]; http -> [] end,
        say(lists:concat([Kind, " ", What]), answer(httpc:request(Method, case Method of post -> {Url(Path), Head, "text/plain", "some words"}; _ -> {Url(Path), Head} end, O ++ [{timeout, 30000}], [{body_format, binary}])))
    end || Kind <- [http, https], {What, Method, Path, Head} <- [{index, get, "/", []}, {head, head, "/index.html", []}, {large, get, "/large.bin", []}, {part, get, "/large.bin", [{"range", "bytes=100-199"}]}, {missing, get, "/nothing", []}, {not_allowed, post, "/index.html", []}]],
    tell(done, 0).
answer({ok, {{Version, Code, Why}, Head, Body}}) -> {Version, Code, Why, [{K, V} || {K, V} <- lists:sort(Head), lists:member(K, ["content-type", "content-length", "content-range", "server"])], byte_size(Body), erlang:phash2(Body)};
answer(Other) -> Other.
