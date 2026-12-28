%% The same loopback exchanges on stock OTP and on a booted VM. Check the
%% kernel's association ids against later messages, never against constants.
-module(sctp).
-export([supported/0, unsupported/0]).
-include_lib("kernel/include/inet_sctp.hrl").
-define(IP, {127,0,0,1}).
-define(OTHER, {127,0,0,2}).
-define(WAIT, 3000).

registered_driver() ->
    {ok, Names} = erl_ddll:loaded_drivers(),
    lists:member("sctp_inet", Names).

unsupported() ->
    false = registered_driver(),
    {error,eprotonosupport} = gen_sctp:open(0,[{ip,?IP}]),
    io:put_chars("no SCTP driver\n").

supported() ->
    true = registered_driver(),
    pair(),
    io:put_chars("association, options, streams, delivery, shutdown and errors ok\n"),
    multi(),
    io:put_chars("bindx, connectx, names and peeloff ok\n"),
    records(),
    io:put_chars("record boundaries, subscriptions and list mode ok\n"),
    ipv6(),
    io:put_chars("IPv6 loopback ok\n"),
    errors(),
    io:put_chars("bindx add/remove, cant_assoc and stream accept error ok\n"),
    several(),
    io:put_chars("multiple associations, connect_init and abort ok\n").

open(Options) ->
    {ok,S} = gen_sctp:open(0,[{ip,?IP},{active,false}|Options]),
    S.

port(S) -> {ok,P} = inet:port(S), true = P > 0, P.
close(S) -> ok = gen_sctp:close(S), undefined = erlang:port_info(S).

up(S, P) ->
    {ok,{?IP,P,[],#sctp_assoc_change{state=comm_up,error=0,assoc_id=A}}} = gen_sctp:recv(S,?WAIT),
    true = A > 0, A.

pair() ->
    Init = #sctp_initmsg{num_ostreams=4,max_instreams=4},
    L = open([{sctp_initmsg,Init}]), P = port(L),
    {ok,{?IP,P}} = inet:sockname(L),
    ok = gen_sctp:listen(L,true),
    {error,eaddrinuse} = gen_sctp:open(P,[{ip,?IP}]),
    {error,timeout} = gen_sctp:recv(L,10),
    C = open([{sctp_initmsg,Init},{sctp_nodelay,true}]), Q = port(C),
    {ok,[{active,false},{sctp_nodelay,true},{sctp_initmsg,#sctp_initmsg{num_ostreams=4}},
         {sctp_events,#sctp_event_subscribe{data_io_event=true,shutdown_event=true}}]} =
        inet:getopts(C,[active,sctp_nodelay,sctp_initmsg,sctp_events]),
    {ok,#sctp_assoc_change{state=comm_up,assoc_id=A,outbound_streams=4,inbound_streams=4}} =
        gen_sctp:connect(C,?IP,P,[],?WAIT),
    B = up(L,Q),
    {ok,[{sctp_status,#sctp_status{assoc_id=A,state=established,instrms=4,outstrms=4,
                                   primary=#sctp_paddrinfo{address={?IP,P}}}}]} =
        inet:getopts(C,[{sctp_status,#sctp_status{assoc_id=A}}]),
    ok = gen_sctp:send(C,A,1,[<<"one">>,0,255]),
    {ok,{?IP,Q,[#sctp_sndrcvinfo{assoc_id=B,stream=1,ssn=0,ppid=0}],<<"one",0,255>>}} =
        gen_sctp:recv(L,?WAIT),
    ok = inet:setopts(C,[{active,once}]),
    ok = gen_sctp:send(L,#sctp_sndrcvinfo{assoc_id=B,stream=2,flags=[unordered],ppid=16#12345678},<<"two">>),
    receive
        {sctp,C,?IP,P,{[#sctp_sndrcvinfo{assoc_id=A,stream=2,flags=[unordered],ppid=16#12345678}],<<"two">>}} -> ok
    after ?WAIT -> error(no_reply) end,
    {ok,[{active,false}]} = inet:getopts(C,[active]),
    ok = inet:setopts(L,[{active,1}]),
    ok = gen_sctp:send(C,A,1,<<"three">>),
    receive {sctp,L,?IP,Q,{[#sctp_sndrcvinfo{stream=1,ssn=1,assoc_id=B}],<<"three">>}} -> ok
    after ?WAIT -> error(no_packet) end,
    receive {sctp_passive,L} -> ok after ?WAIT -> error(no_passive) end,
    {error,einval} = gen_sctp:send(C,A,99,<<"bad stream">>),
    ok = gen_sctp:eof(C,#sctp_assoc_change{assoc_id=A}),
    {ok,{?IP,Q,[],#sctp_shutdown_event{assoc_id=B}}} = gen_sctp:recv(L,?WAIT),
    {ok,{?IP,Q,[],#sctp_assoc_change{state=shutdown_comp,assoc_id=B}}} = gen_sctp:recv(L,?WAIT),
    {ok,{?IP,P,[],#sctp_assoc_change{state=shutdown_comp,assoc_id=A}}} = gen_sctp:recv(C,?WAIT),
    {error,epipe} = gen_sctp:send(L,B,1,<<"gone">>),
    close(C), close(L).

multi() ->
    L = open([{ip,?OTHER}]), P = port(L),
    {ok,Names} = inet:socknames(L),
    [{?IP,P},{?OTHER,P}] = lists:sort(Names),
    ok = gen_sctp:listen(L,5),
    C = open([]), Q = port(C),
    {ok,A} = gen_sctp:connectx_init(C,[?IP,?OTHER],P,[]),
    A = up(C,P), B = up(L,Q),
    {ok,Peers} = inet:peernames(C,A),
    [{?IP,P},{?OTHER,P}] = lists:sort(Peers),
    {ok,[{?IP,Q}]} = inet:peernames(L,B),
    {ok,S} = gen_sctp:peeloff(L,B),
    ok = gen_sctp:send(C,A,0,<<"peeled">>),
    {ok,{?IP,Q,[#sctp_sndrcvinfo{assoc_id=B}],<<"peeled">>}} = gen_sctp:recv(S,?WAIT),
    ok = gen_sctp:send(S,B,0,<<"return">>),
    {ok,{?IP,P,[#sctp_sndrcvinfo{assoc_id=A}],<<"return">>}} = gen_sctp:recv(C,?WAIT),
    close(S), close(C), close(L).

several() ->
    L = open([{active,true}]), P = port(L),
    ok = gen_sctp:listen(L,true),
    Link = fun() ->
        C = open([]), Q = port(C),
        ok = gen_sctp:connect_init(C,?IP,P,[]),
        A = up(C,P),
        receive {sctp,L,?IP,Q,{[],#sctp_assoc_change{state=comm_up,assoc_id=B}}} -> {C,A,B,Q}
        after ?WAIT -> error(no_up) end
    end,
    {C1,A1,B1,Q1} = Link(), {C2,A2,B2,_} = Link(),
    true = B1 =/= B2,
    ok = gen_sctp:abort(C1,#sctp_assoc_change{assoc_id=A1}),
    receive {sctp,L,?IP,Q1,{[],#sctp_assoc_change{state=comm_lost,assoc_id=B1}}} -> ok
    after ?WAIT -> error(no_abort) end,
    ok = gen_sctp:send(L,B2,0,<<"still up">>),
    {ok,{?IP,P,[#sctp_sndrcvinfo{assoc_id=A2}],<<"still up">>}} = gen_sctp:recv(C2,?WAIT),
    close(C1), close(C2), close(L).

%% Datagram boundaries must survive reads smaller than a user message.
records() ->
    L = open([{buffer,1024}]), P = port(L),
    ok = gen_sctp:listen(L,true),
    C = open([{active,once}]), Q = port(C),
    {ok,#sctp_assoc_change{assoc_id=A,state=comm_up}} = gen_sctp:connect(C,?IP,P,[],?WAIT),
    {ok,[{active,once}]} = inet:getopts(C,[active]),
    B = up(L,Q),
    Large = binary:copy(<<0,1,2,3,255>>,4096),
    ok = gen_sctp:send(C,A,0,Large),
    {ok,{?IP,Q,[#sctp_sndrcvinfo{assoc_id=B,stream=0}],Large}} = gen_sctp:recv(L,?WAIT),
    ok = inet:setopts(L,[{sctp_events,#sctp_event_subscribe{data_io_event=false}},{mode,list}]),
    ok = gen_sctp:send(C,A,0,<<"list">>),
    {ok,{?IP,Q,[],"list"}} = gen_sctp:recv(L,?WAIT),
    ok = inet:setopts(C,[{active,false}]),
    {error,timeout} = gen_sctp:recv(C,0),
    close(C), close(L).

ipv6() ->
    I = {0,0,0,0,0,0,0,1},
    Opts = [inet6,{ip,I},{active,false}],
    {ok,L} = gen_sctp:open(0,Opts), P = port(L),
    ok = gen_sctp:listen(L,true),
    {ok,C} = gen_sctp:open(0,Opts), Q = port(C),
    {ok,#sctp_assoc_change{assoc_id=A,state=comm_up}} = gen_sctp:connect(C,I,P,[],?WAIT),
    {ok,{I,Q,[],#sctp_assoc_change{assoc_id=B,state=comm_up}}} = gen_sctp:recv(L,?WAIT),
    ok = gen_sctp:send(L,B,0,<<"v6">>),
    {ok,{I,P,[#sctp_sndrcvinfo{assoc_id=A}],<<"v6">>}} = gen_sctp:recv(C,?WAIT),
    close(C), close(L).

errors() ->
    L = open([]), P = port(L),
    {ok,L} = prim_inet:bind(L,add,[{?OTHER,P}]),
    {ok,Names} = inet:socknames(L),
    [{?IP,P},{?OTHER,P}] = lists:sort(Names),
    {ok,L} = prim_inet:bind(L,remove,[{?OTHER,P}]),
    {ok,[{?IP,P}]} = inet:socknames(L),
    C = open([]),
    {error,#sctp_assoc_change{state=cant_assoc}} = gen_sctp:connect(C,?IP,P,[],?WAIT),
    close(C), close(L),
    %% Neither OTP release offers a TCP-style accept on an SCTP port.
    S = open([{type,stream}]),
    ok = gen_sctp:listen(S,5),
    {error,exbadport} = prim_inet:accept(S,100),
    close(S).
