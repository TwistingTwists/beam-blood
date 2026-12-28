%% Linux loopback only, in a fresh network namespace. Compare complete stdout
%% (including unsupported entries) with the same module on stock OTP. I6/I7.
-module(linux_ip_options).
-export([run/0]).

run() ->
    out(inventory, lists:sort(prim_socket:supports(options))),
    [options(D, L, Keys) || {D, L, Keys} <-
        [{inet, ip, [freebind, minttl, msfilter, mtu_discover, mtu, multicast_all, nodefrag,
                     pktoptions, recverr, recvorigdstaddr, router_alert, transparent]},
         {inet6, ipv6, [add_membership, addrform, authhdr, drop_membership, dstopts, flowinfo,
                        hoplimit, hopopts, mtu_discover, mtu, recverr, recvhoplimit, recvpktinfo,
                        router_alert, rthdr]}]],
    filter(), stream(), limits(), mapped(dgram), mapped(stream),
    [begin datagrams(D, L), errors(D, L) end || {D,L} <- [{inet,ip},{inet6,ipv6}]],
    halt().

out(K, V) -> io:format("~w ~w~n", [K,V]).
open(D, T) -> {ok, S} = prim_socket:open(D, T, default, #{}), S.
close(S) -> ok = socket:close({'$socket', S}).
read(S, O) -> {prim_socket:getopt(S, O), prim_socket:getopt_native(S, O, integer)}.
change(S, O, V) -> {prim_socket:setopt(S, O, V), read(S, O)}.

options(D, L, Keys) ->
    S = open(D, dgram),
    W = open(local, dgram),
    [begin
         O = {L,K},
         out({initial,O}, {prim_socket:is_supported(options, O), read(S, O)}),
         [out({O,I}, {V,change(S, O, V)}) || {I,V} <- lists:enumerate(values(K))],
         out({wrong,O}, change(W, O, hd(values(K)))),
         case erlang:function_exported(prim_socket, getopt, 3) of
             true -> out({getopt3,O}, prim_socket:getopt(S, O, ignored));
             false -> ok
         end
     end || K <- Keys],
    close(W), close(S),
    [out({closed,{L,K}}, change(S, {L,K}, hd(values(K)))) || K <- Keys].

values(mtu_discover) -> [dont, want, do, probe, omit, interface, default, -1, 0, 1, 2, 3, 4, 5, 6, true, 1 bsl 31];
values(addrform) -> [inet, inet6, local, unspec, 2, -1, 0, 1 bsl 31, true, foo];
values(msfilter) -> [null, #{}, true];
values(K) when K == add_membership; K == drop_membership ->
    G = #{multiaddr => {16#ff02,0,0,0,0,0,0,123}, interface => 1},
    [G, G, G#{interface := 0}, G#{interface := -1}, G#{interface := 1 bsl 31},
     G#{interface := 1 bsl 32}, G#{interface := 1.0}, maps:remove(interface,G), G#{multiaddr := loopback}, G#{multiaddr := {1,2,3,4}},
     G#{multiaddr := {65536,0,0,0,0,0,0,1}}, #{}, false];
values(K) when K == minttl; K == mtu; K == router_alert ->
    [1, 0, -1, 255, 256, 1280, 1500, (1 bsl 31)-1, 1 bsl 31, true, 1.0, "4"];
values(_) -> [true, false, 0, 1, -1, on, <<1>>].

bind(S, D, P) -> ok = prim_socket:bind(S, #{family => D, addr => loopback, port => P}).
connect(S, B) ->
    {ok, To} = prim_socket:sockname(B),
    ok = socket:connect({'$socket', S}, To).

filter() ->
    S = open(inet, dgram),
    G = #{multiaddr => {239,1,2,3}, interface => {127,0,0,1}},
    F = G#{mode => include, slist => [{127,0,0,1}]},
    O = {ip,msfilter},
    out(join, {change(S, O, F), prim_socket:setopt(S, {ip,add_membership}, G)}),
    [out({filter,I}, {V,prim_socket:setopt(S,O,V),
                       prim_socket:getopt_native(S, {ip,41}, <<239,1,2,3,127,0,0,1,0:32,3:32/native,0:96>>)})
     || {I,V} <- lists:enumerate(
         [F, F#{mode := exclude, slist := [{127,0,0,2},{127,0,0,3}]},
          F#{mode := invalid}, F#{slist := bad}, F#{slist := [bad]}, F#{slist := [loopback,bad]},
          F#{slist := [loopback|bad]}, F#{multiaddr := bad}, F#{interface := -1},
          maps:remove(slist, F), F#{mode := exclude, slist := []}, F#{slist := []}])],
    close(S).

stream() ->
    L = open(inet, stream),
    bind(L, inet, 23001),
    ok = prim_socket:listen(L, 1),
    A = open(inet, stream),
    connect(A, L),
    {ok, {'$socket', B}} = socket:accept({'$socket', L}),
    ok = prim_socket:setopt(A,{ip,tos},16),
    O = {ip,pktoptions},
    out(stream, {read(B,O), change(B,O,[]), read(B,{ip,mtu})}),
    [begin
         ok = prim_socket:setopt(B,{ip,K},true),
         ok = prim_socket:send(A,<<"x">>,[],make_ref()),
         out({packet,K}, {prim_socket:recv(B,1,[],zero), prim_socket:getopt(B,O),
                          prim_socket:getopt_native(B,{ip,9},128)})
     end || K <- [pktinfo,recvttl,recvtos]],
    [out({packet_room,N}, {prim_socket:setopt(B,{otp,rcvctrlbuf},N), prim_socket:getopt(B,O)})
     || N <- [1,16,32,48,49,50,52,72,73,74,1024]],
    [close(S) || S <- [A,B,L]].

mapped(T) ->
    B = open(inet, T),
    P = case T of dgram -> 23002; stream -> 23006 end,
    bind(B, inet, P),
    case T of stream -> ok = prim_socket:listen(B,1); dgram -> ok end,
    S = open(inet6, T),
    ok = prim_socket:setopt(S,{ipv6,v6only},false),
    ok = socket:connect({'$socket',S},#{family => inet6, addr => {0,0,0,0,0,65535,32512,1}, port => P}),
    R = case T of stream -> {ok,{'$socket',A}} = socket:accept({'$socket',B}), A; dgram -> B end,
    out({mapped,T}, {read(S,{socket,domain}), change(S,{ipv6,addrform},inet),
                 read(S,{socket,domain}), prim_socket:peername(S),
                 prim_socket:send(S,<<"m">>,[],make_ref()), prim_socket:recv(R,2,[],zero)}),
    out({native_form,T},{prim_socket:getopt_native(S,{ipv6,1},integer), prim_socket:setopt_native(S,{ipv6,1},2),read(S,{socket,domain})}),
    case T of stream -> close(R); dgram -> ok end,
    close(B), close(S).

datagrams(D, L) ->
    A = open(D, dgram), B = open(D, dgram),
    %% Disable Linux automatic flow labels so the received flowinfo is deterministic.
    case D of
        inet6 -> ok = prim_socket:setopt_native(A, {ipv6,70}, 0),
                 ok = prim_socket:setopt(A,{ipv6,tclass},32),
                 ok = prim_socket:setopt(A,{ipv6,unicast_hops},37);
        inet -> ok
    end,
    bind(A,D,23003), bind(B,D,23004), connect(A,B),
    out({mtu,D},{read(A,{L,mtu}),change(A,{L,mtu},1280)}),
    Keys = case D of
               inet -> [recvorigdstaddr];
               inet6 -> [recvhoplimit,recvpktinfo,flowinfo]
           end,
    [begin
         Setup = [prim_socket:setopt(B,{L,K},V) || K <- Keys],
         ok = prim_socket:send(A,<<"a">>,[],make_ref()),
         out({controls,D,N,V},{Setup,prim_socket:recvmsg(B,8,N,[],zero)})
     end || {N,V} <- [{256,true},{16,true},{18,true},{23,true},{24,true},{32,true},{42,true},{57,true},{58,true},{67,true},{81,true},{82,true},{256,false}]],
    close(A), close(B).

errors(D,L) ->
    S = open(D,dgram),
    To = #{family => D, addr => loopback, port => 23005},
    [begin
         V1 = prim_socket:setopt(S,{L,recverr},V),
         Send = prim_socket:sendto(S,<<"e">>,To,[],make_ref()),
         out({error_queue,D,N,V},{V1,Send,prim_socket:recvmsg(S,8,N,[errqueue],zero)})
     end || {N,V} <- [{256,true},{25,true},{32,true},{33,true},{34,true},{39,true},{40,true},{55,true},{56,true},{256,false}]],
    close(S).

limits() ->
    A = open(inet6,dgram), B = open(inet6,dgram),
    bind(B,inet6,23007), connect(A,B),
    out(local_error, {prim_socket:setopt(A,{ipv6,recverr},true),
                      prim_socket:setopt(A,{ipv6,mtu},1280),
                      prim_socket:setopt(A,{ipv6,mtu_discover},do),
                      prim_socket:send(A,<<0:12000>>,[],make_ref()),
                      prim_socket:recvmsg(A,16,256,[errqueue],zero)}),
    close(A), close(B),
    C = open(inet,dgram), D = open(inet,dgram),
    bind(D,inet,23008), connect(C,D),
    out(min_ttl, {prim_socket:setopt(C,{ip,ttl},12), prim_socket:setopt(D,{ip,minttl},13),
                  prim_socket:send(C,<<"b">>,[],make_ref()),prim_socket:recv(D,1,[],zero),
                  prim_socket:setopt(D,{ip,minttl},12),
                  prim_socket:send(C,<<"c">>,[],make_ref()),prim_socket:recv(D,1,[],zero)}),
    close(C), close(D).
