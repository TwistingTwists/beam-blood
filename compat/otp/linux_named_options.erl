%% Linux x86-64 loopback. Run with -noshell -s linux_named_options run on each
%% engine and diff stdout, including the full option inventory. I6/I7 for cork.
-module(linux_named_options).
-export([run/0]).

run() ->
    Options = lists:sort(prim_socket:supports(options)),
    out(inventory, Options),
    [out({supported, O}, {proplists:get_value(O, Options, absent),
                         prim_socket:is_supported(options, O)})
     || O <- [{socket, K} || K <- [domain, protocol, priority, passcred, timestampns]] ++
             [{tcp, K} || K <- [congestion, cork, keepidle, user_timeout]] ++ [{udp, cork}]],
    [identify(D, T) || D <- [inet, inet6, local], T <- [stream, dgram]],
    T = open(inet, stream),
    U = open(inet, dgram),
    L = open(local, dgram),
    Bool = [true, 1, 0, on, <<1>>, false],
    Int = [0, 1, 6, 7, -1, (1 bsl 31) - 1, 1 bsl 31, (1 bsl 32) - 1, 1 bsl 32, true, 1.0, "4"],
    [values(S, O, Vs) || {S, O, Vs} <-
        [{T, {socket, priority}, Int}, {L, {socket, passcred}, Bool}, {U, {socket, timestampns}, Bool},
         {T, {tcp, cork}, Bool}, {U, {udp, cork}, Bool}, {T, {tcp, keepidle}, Int ++ [7200, 32768]},
         {T, {tcp, user_timeout}, Int ++ [5000]}, {T, {tcp, congestion},
          ["reno", <<"cubic",0>>, "reno" ++ [0,1], <<"reno",0,1>>, "missing", [],
           [256], [<<"reno">>], ["reno"], [1|bad], reno, lists:duplicate(256, $x), lists:duplicate(257, $x)]}]],
    [out({wrong_socket, O}, change(S, O, V)) || {S, O, V} <-
        [{U, {socket, passcred}, true}, {T, {udp, cork}, true}, {U, {tcp, cork}, true},
         {U, {tcp, keepidle}, 30}, {U, {tcp, user_timeout}, 0}, {U, {tcp, congestion}, "reno"}]],
    [priority(D) || D <- [inet, inet6]],
    stream(),
    datagrams(),
    controls(L),
    %% Some stock builds give inconsistent results for binaries without a NUL.
    %% Report each result separately, including the empty binary.
    [out({binary_name, V}, change(T, {tcp, congestion}, V)) || V <- [<<"reno">>, <<"cubic">>, <<>>]],
    [close(S) || S <- [T, U, L]],
    out(closed, change(T, {tcp, cork}, true)),
    halt().

out(Key, Value) -> io:format("~w ~w~n", [Key, Value]).
open(D, T) -> {ok, S} = prim_socket:open(D, T, default, #{}), S.
close(S) -> ok = socket:close({'$socket', S}).

identify(D, T) ->
    S = open(D, T),
    [out({D, T, K}, {read_option(S, O), change(S, O, 0), change(S, O, K)})
     || K <- [domain, protocol], O <- [{socket, K}]],
    close(S).

read_option(S, O) ->
    Native = case O of {tcp, congestion} -> 16; _ -> integer end,
    {prim_socket:getopt(S, O), prim_socket:getopt_native(S, O, Native)}.
change(S, O, V) -> {prim_socket:setopt(S, O, V), read_option(S, O)}.
values(S, O, Vs) ->
    out({initial, O}, read_option(S, O)),
    [out({O, V}, change(S, O, V)) || V <- Vs],
    case erlang:function_exported(prim_socket, getopt, 3) of
        true -> out({getopt3, O}, prim_socket:getopt(S, O, ignored));
        false -> ok
    end.

priority(D) ->
    S = open(D, dgram),
    P = {socket, priority},
    out({D, tos}, {change(S, P, 3), prim_socket:setopt(S, {ip, tos}, 16), read_option(S, P),
                   prim_socket:setopt_native(S, {ip, 1}, 8), read_option(S, P),
                   change(S, P, 5), prim_socket:getopt_native(S, {ip, 1}, integer)}),
    close(S).

stream() ->
    L = open(inet, stream),
    ok = prim_socket:bind(L, #{family => inet, addr => loopback, port => 0}),
    ok = prim_socket:listen(L, 1),
    {ok, To} = prim_socket:sockname(L),
    A = open(inet, stream),
    ok = socket:connect({'$socket', A}, To),
    {ok, {'$socket', B}} = socket:accept({'$socket', L}),
    out(stream, {read_option(B, {socket, domain}), read_option(B, {socket, protocol}),
                 prim_socket:setopt(A, {tcp, cork}, true), prim_socket:send(A, <<"a">>, [], make_ref()),
                 prim_socket:recv(B, 1, [], zero), prim_socket:setopt(A, {tcp, cork}, false),
                 prim_socket:recv(B, 1, [], zero)}),
    [close(S) || S <- [A, B, L]].

datagrams() ->
    A = open(inet, dgram),
    B = open(inet, dgram),
    ok = prim_socket:bind(B, #{family => inet, addr => loopback, port => 0}),
    {ok, To} = prim_socket:sockname(B),
    ok = socket:connect({'$socket', A}, To),
    out(cork, {prim_socket:setopt(A, {udp, cork}, true),
               prim_socket:send(A, <<"a">>, [], make_ref()), prim_socket:recv(B, 8, [], zero),
               prim_socket:send(A, <<"b">>, [], make_ref()), prim_socket:setopt(A, {udp, cork}, false),
               prim_socket:recv(B, 8, [], zero), prim_socket:recv(B, 8, [], zero)}),
    [begin
         C = maps:merge(#{level => socket, type => Type}, Field),
         Msg = #{ctrl => [C], iov => [<<"x">>]},
         out({sendmsg, Type, I}, prim_socket:sendmsg(A, Msg, [], make_ref(), [<<"x">>]))
     end || Type <- [credentials, timestampns],
            {I, Field} <- lists:enumerate([#{data => <<0:32>>}, #{value => #{sec => 1, nsec => 2}}, #{value => false}])],
    close(A), close(B).

controls(B) ->
    A = open(local, dgram),
    To = #{family => local, path => <<0, "linux-named-options">>},
    ok = prim_socket:bind(B, To),
    [begin
         Result = prim_socket:setopt(B, {socket, K}, V),
         ok = prim_socket:sendto(A, <<"c">>, To, [], make_ref()),
         {ok, #{flags := Flags, iov := [<<"c">>], ctrl := Cs} = Msg} = prim_socket:recvmsg(B, 8, Size, [], zero),
         3 = map_size(Msg),
         out({recvmsg, I}, {Result, Flags, [control(C) || C <- Cs],
                            prim_socket:getopt(B, {socket, timestamp}),
                            prim_socket:getopt(B, {socket, timestampns})})
     end || {I, {K, V, Size}} <- lists:enumerate(
         [{passcred, true, 128}, {passcred, true, 1}, {timestampns, true, 128},
          {timestampns, true, 16}, {passcred, false, 128}, {timestamp, true, 128},
          {timestampns, true, 128}, {timestampns, false, 128}])],
    close(A).

%% Validate changing fields against their actual source before comparing.
control(#{level := socket, type := credentials, data := <<Pid:32/native, Uid:32/native, Gid:32/native>>} = C)
  when map_size(C) =:= 3 ->
    Pid = list_to_integer(os:getpid()),
    {credentials, sender, Uid, Gid};
control(#{level := socket, type := K, data := <<Sec:64/native-signed, Sub:64/native-signed>>, value := V} = C)
  when map_size(C) =:= 4, map_size(V) =:= 2, Sec > 0, Sub >= 0 ->
    case K of
        timestampns when Sub < 1000000000 -> #{sec := Sec, nsec := Sub} = V;
        timestamp when Sub < 1000000 -> #{sec := Sec, usec := Sub} = V
    end,
    {K, verified};
control(C) -> C.
