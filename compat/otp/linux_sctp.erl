%% Linux loopback, unprivileged. Compare complete output to stock OTP. I6/I7.
-module(linux_sctp).
-export([run/0]).

%% Record full, sorted terms. Check volatile wire fields against the peer
%% and the kernel control before replacing them with stable labels.
record(K,V) -> io:format("~w ~w~n",[K,canonical(V)]), V.
canonical(M) when is_map(M) -> {map,lists:sort([{K,canonical(V)}||{K,V}<-maps:to_list(M)])};
canonical(T) when is_tuple(T) -> list_to_tuple(lists:map(fun canonical/1,tuple_to_list(T)));
canonical(L) when is_list(L) -> lists:map(fun canonical/1,L);
canonical(X) -> X.
attempt(F) -> try F() catch C:R -> {exception,C,R} end.
-define(PROBE(K,E),record(K,attempt(fun()-> E end))).
new() -> erlang:function_exported(socket,peeloff,2).

run() ->
    record(options,lists:sort(socket:supports(options))),
    record(table,socket:table(options)),
    record(protocols,lists:sort(socket:supports(protocols))),
    record(reverse,socket:table(protocols)),
    record(flags,socket:table(msg_flags)),
    record(backend,maps:get(io_backend,prim_socket:info())),
    record(feature,{socket:is_supported(sctp),prim_socket:is_supported(sctp)}),
    [record({protocol,P},{socket:protocol(P),socket:is_supported(protocols,P)})||P<-[132,sctp,'SCTP',bogus]],
    [probe(D,T,P)||D<-[inet,inet6],T<-[stream,seqpacket,dgram],P<-[132,sctp,'SCTP',bogus]],
    [options(T,P)||{T,P}<-[{seqpacket,sctp},{stream,sctp},{stream,tcp}]],
    peek(),
    case new() of true -> multi(); false -> ok end,
    [pair(D,T)||D<-[inet,inet6],T<-[stream,seqpacket]],
    halt(0).

readback(S) ->
    {maps:with([domain,type,protocol,ctype],socket:info(S)),socket:getopt(S,{socket,protocol}),
     socket:getopt_native(S,{1,38},integer)}.
probe(D,T,P) ->
    K={probe,D,T,P},
    case attempt(fun()->socket:open(D,T,P) end) of
        {ok,S}->record(K,{readback(S),socket:close(S),socket:getopt(S,{sctp,nodelay}),socket:close(S)});
        E->record(K,E)
    end.

events() ->
    #{data_io=>true,association=>true,address=>false,send_failure=>false,peer_error=>false,
      shutdown=>true,partial_delivery=>false,adaptation_layer=>false,authentication=>false,sender_dry=>false}.
options(T,P) ->
    {ok,S}=socket:open(inet,T,P),
    K={T,P},
    ?PROBE({K,peek},socket:getopt(S,{socket,peek_off})),
    ?PROBE({K,peek_set},socket:setopt(S,{socket,peek_off},5)),
    ?PROBE({K,peek_bad},socket:setopt(S,{socket,peek_off},foo)),
    Ns=[adaption_layer,adaptation_layer,associnfo,auth_active_key,auth_chunk,auth_delete_key,auth_key,
        autoclose,context,default_send_param,default_send_params,delayed_ack_time,disable_fragments,events,
        explicit_eor,fragment_interleave,get_assoc_stats,get_peer_addr_info,hmac_ident,i_want_mapped_v4_addr,
        initmsg,local_auth_chunks,maxburst,maxseg,nodelay,partial_delivery,partial_delivery_point,
        peer_addr_params,peer_auth_chunks,primary_addr,reset_streams,rtoinfo,set_peer_primary_addr,status,
        use_ext_recvinfo,invalid],
    [begin
        ?PROBE({K,get,N},socket:getopt(S,{sctp,N})),
        ?PROBE({K,bad,N},socket:setopt(S,{sctp,N},bogus))
     end||N<-Ns],
    Init=#{num_outstreams=>4,max_instreams=>6,max_attempts=>3,max_init_timeo=>1200},
    Assoc=#{assoc_id=>0,asocmaxrxt=>8,number_peer_destinations=>0,peer_rwnd=>0,local_rwnd=>0,cookie_life=>55000},
    Values=[{initmsg,Init},{initmsg,maps:remove(max_attempts,Init)},{initmsg,Init#{num_outstreams=>-1}},
            {initmsg,Init#{num_outstreams=>65536}},{initmsg,Init#{num_outstreams=>1 bsl 32}},
            {associnfo,Assoc},{associnfo,maps:remove(cookie_life,Assoc)},{associnfo,Assoc#{peer_rwnd=>-1}},
            {nodelay,true},{nodelay,1},{nodelay,false},{disable_fragments,true},{disable_fragments,false},
            {maxseg,1200},{maxseg,1},{autoclose,20},{autoclose,1 bsl 40},{i_want_mapped_v4_addr,true},
            {events,#{}},{events,events()},{events,(events())#{address=>42}},
            {adaptation_layer,#{indication=>42}},{adaptation_layer,#{ind=>42}},
            {default_send_param,#{stream=>1,flags=>[],ppid=>42,context=>3,time_to_live=>4}},
            {default_send_param,#{stream=>2,assoc_id=>0}},{rtoinfo,#{assoc_id=>0,initial=>2000,max=>10000,min=>1000}}],
    [begin
        ?PROBE({K,set,I,N},socket:setopt(S,{sctp,N},V)),
        ?PROBE({K,read,I,N},socket:getopt(S,{sctp,N})),
        case N of events -> ?PROBE({K,events,I},socket:getopt_native(S,{132,11},14));_->ok end
     end||{I,{N,V}}<-lists:enumerate(Values)],
    ?PROBE({K,native_set},socket:setopt_native(S,{132,0},<<0:32,2000:32/native,10000:32/native,1000:32/native>>)),
    ?PROBE({K,native_get},socket:getopt_native(S,{132,0},<<0:128>>)),
    ok=socket:close(S).

loop(inet) -> #{family=>inet,addr=>{127,0,0,1},port=>0};
loop(inet6) -> #{family=>inet6,addr=>{0,0,0,0,0,0,0,1},port=>0}.

pair(D,T) ->
    K={D,T}, Addr=loop(D),
    {ok,L}=socket:open(D,T,sctp),{ok,C}=socket:open(D,T,132),
    E=case new() of true->(events())#{adaptation_layer=>true};false->events() end,
    [begin
        case new() of
            true -> record({K,Role,adapt},socket:setopt(S,{sctp,adaptation_layer},#{indication=>42}));
            false -> ok
        end,
        record({K,Role,events},socket:setopt(S,{sctp,events},E))
    end||{Role,S}<-[{server,L},{client,C}]],
    Multi=new() andalso T=:=seqpacket,
    Bind=case Multi of true -> attempt(fun()->socket:bind(L,[Addr],add) end);false->socket:bind(L,Addr) end,
    record({K,bind},Bind),
    case Bind of
        ok ->
            ok=socket:bind(C,Addr),ok=socket:listen(L,3),
            {ok,LA}=socket:sockname(L),{ok,CA}=socket:sockname(C),
            true=maps:get(port,LA)>0 andalso maps:get(port,CA)>0,
            ok=record({K,connect},socket:connect(C,case Multi of true->[LA];false->LA end,3000)),
            B=case T of stream->{ok,Accepted}=socket:accept(L,3000),Accepted;seqpacket->L end,
            record({K,association},{readback(C),readback(B)}),
            Has=socket:is_supported(sctp),
            CI=notify({K,client},C,LA,Has,assoc_change),
            BI=notify({K,server},B,CA,Has,assoc_change),
            case new() andalso Has of
                true ->
                    CI=notify({K,client},C,LA,Has,adaptation_event),
                    BI=notify({K,server},B,CA,Has,adaptation_event),
                    ?PROBE({K,bad_ctrl},socket:sendmsg(C,#{addr=>LA,iov=>[<<"bad">>],
                                 ctrl=>[#{level=>sctp,type=>sndrcv,value=>#{}}]},2000));
                false -> ok
            end,
            deliver({K,forward},C,B,LA,CA,CI,BI,<<"hello",0,255>>),
            deliver({K,reply},B,C,CA,LA,BI,CI,<<"reply",128,0>>),
            case Has andalso new() of
                true->association(K,B,BI,LA,CA);
                false->ok
            end,
            Dest=case Multi andalso Has of
                true ->
                    {ok,P}=socket:peeloff(B,BI),
                    record({K,peeled},{readback(P),maps:with([rstates,wstates],socket:info(P))}),
                    ok=socket:send(P,<<"peeled">>,2000),{ok,<<"peeled">>}=socket:recv(C,6,2000),
                    ok=socket:sendto(C,<<"again">>,LA,2000),{ok,<<"again">>}=socket:recv(P,5,2000),
                    record({K,peeled_data},ok),P;
                false -> B
            end,
            ok=socket:close(C),
            BI=notify({K,server},Dest,CA,Has,shutdown_event),
            ok=socket:close(Dest),
            case Dest=:=L of true->ok;false->ok=socket:close(L) end;
        _->socket:close(C),socket:close(L)
    end.

notify(_,_,_,false,_) -> 0;
notify(K,S,Peer,true,Kind) ->
    {ok,#{addr:=Peer,ctrl:=[]}=M}=socket:recvmsg(S,1024,1024,[],3000),
    {Id,Term}=case M of
        #{flags:=[eor,notification],notification:=#{type:=Kind,assoc_id:=I}=N} ->
            {I,(maps:remove(addr,M))#{notification=>N#{assoc_id=>checked}}};
        #{flags:=[eor,more],iov:=[<<16#8001:16/native,0:16,20:32/native,0:32,10:16/native,10:16/native,I:32/native>>]} when Kind=:=assoc_change ->
            {I,{raw,assoc_change,comm_up,10,10}};
        #{flags:=[eor,more],iov:=[<<16#8005:16/native,0:16,12:32/native,I:32/native>>]} when Kind=:=shutdown_event ->
            {I,{raw,shutdown_event}}
    end,
    true=Id>0,record({K,Kind},Term),Id.

deliver(K,From,To,Addr,Peer,FI,TI,Payload) ->
    Control=new() andalso FI>0,
    Flags=case K of {_,reply} -> [unordered]; _ -> [] end,
    FlagBits=case Flags of [] -> 0; _ -> 1 end,
    Send=case Control of
        true -> socket:sendmsg(From,#{addr=>Addr,iov=>[Payload],ctrl=>[#{level=>sctp,type=>sndrcv,
                         value=>#{assoc_id=>FI,stream=>2,ppid=>23,flags=>Flags}}]},2000);
        false -> socket:sendto(From,Payload,Addr,2000)
    end,
    ok=record({K,send},Send),
    {ok,#{addr:=Peer,iov:=[Payload],flags:=[eor],ctrl:=Cs}}=socket:recvmsg(To,1024,1024,[],3000),
    record({K,recv},Payload),
    Meta=case Cs of
        [] when TI=:=0 -> [];
        [#{level:=sctp,type:=1,data:= <<0:160,_:64,TI:32/native>>}] when not Control -> raw_sndrcv;
        [#{level:=sctp,type:=sndrcv,value:=V,
           data:= <<2:16/native,SSN:16/native,FlagBits:16/native,_:16,23:32,0:64,TSN:32/native,Cum:32/native,TI:32/native>>}] ->
            <<PPID:32/native>> = <<23:32>>,
            #{stream:=2,ssn:=SSN,tsn:=TSN,cum_tsn:=Cum,assoc_id:=TI,ppid:=PPID}=V,
            V#{tsn=>checked,cum_tsn=>checked,assoc_id=>checked}
    end,
    record({K,ctrl},Meta).

association(K,B,Id,LA,CA) ->
    {ok,[Local]}=socket:socknames(B,Id),
    {ok,[Remote]}=socket:peernames(B,Id),
    record({K,local},checked(Local,LA)),
    record({K,peer},checked(Remote,CA)),
    {ok,#{state:=established,assoc_id:=Id,primary:=Primary}=Status}=socket:getopt(B,{sctp,status},#{assoc_id=>Id}),
    {ok,Peer}=socket:getopt(B,{sctp,get_peer_addr_info},#{assoc_id=>Id,addr=>CA}),
    [begin
        #{address:=Returned,state:=active,assoc_id:=Id,cwnd:=CW,srtt:=RT,rto:=RTO,mtu:=MTU}=Info,
        true=CW>0 andalso RT>=0 andalso RTO>0 andalso MTU>0,
        record({K,Label},Info#{address=>checked(Returned,CA),assoc_id=>checked,cwnd=>checked,srtt=>checked,rto=>checked})
    end||{Label,Info}<-[{primary,Primary},{peer_info,Peer}]],
    record({K,status},Status#{primary=>checked,assoc_id=>checked,unacked_data=>maps:get(unacked_data,Status)>=0,rwnd=>maps:get(rwnd,Status)>0}),
    Stats=case socket:getopt(B,{sctp,get_assoc_stats}) of
        {ok,#{max_rto_addr:=RTOAddr,in_ordered_chunks:=In,out_unordered_chunks:=Out}=Map} when In>0,Out>0 ->
            maps:map(fun(max_rto_addr,_)->checked(RTOAddr,CA);('$esock_name',V)->V;(_,V)->is_integer(V) andalso V>=0 end,Map);
        Error->Error
    end,
    record({K,stats},Stats),
    ?PROBE({K,set_primary},socket:setopt(B,{sctp,primary_addr},#{assoc_id=>Id,addr=>CA})),
    ?PROBE({K,set_peer_primary},socket:setopt(B,{sctp,set_peer_primary_addr},#{assoc_id=>Id,addr=>LA})).

%% Linux includes the interface scope on some IPv6 SCTP address queries.
%% Keep scope, family, address and flow information in the comparison.
checked(Actual,Expected) ->
    Base=maps:remove(scope_id,Expected),
    Base=maps:remove(scope_id,Actual),
    Actual#{port=>checked}.

%% The Linux option number exists even though prim_socket explicitly
%% excludes peek_off from its public supports list.
peek() ->
    {ok,L}=socket:open(inet,stream,tcp),{ok,C}=socket:open(inet,stream,tcp),
    ok=socket:bind(L,loop(inet)),ok=socket:listen(L,1),{ok,A}=socket:sockname(L),
    ok=socket:connect(C,A,2000),{ok,S}=socket:accept(L,2000),
    ok=socket:send(C,<<"abcdef">>,2000),
    record(peek_set,socket:setopt(S,{socket,peek_off},2)),
    record(peek_data,socket:recv(S,2,[peek],1000)),
    record(peek_get,socket:getopt(S,{socket,peek_off})),
    {ok,<<"abcdef">>}=socket:recv(S,6,1000),
    [ok=socket:close(X)||X<-[S,C,L]].

multi() ->
    {ok,B}=socket:open(inet,seqpacket,sctp),
    A=loop(inet), A2=A#{addr=>{127,0,0,2}},
    ?PROBE(empty_bind,socket:bind(B,[],add)),
    ?PROBE(empty_connect,socket:connect(B,[],1000)),
    case ?PROBE(bind_many,socket:bind(B,[A,A2],add)) of
        ok ->
            {ok,[First,Second]}=socket:socknames(B,0),
            #{port:=Port}=First,true=Port>0,
            record(two_names,[checked(First,A#{port=>Port}),checked(Second,A2#{port=>Port})]),
            ok=record(remove,socket:bind(B,[A2],remove)),
            {ok,[First]}=socket:socknames(B,0),
            ?PROBE(no_peer,socket:peernames(B,0)),
            ?PROBE(no_peel,socket:peeloff(B,0)),
            ?PROBE(bad_status,socket:getopt(B,{sctp,status},#{assoc_id=>bad})),
            ?PROBE(bad_peer,socket:getopt(B,{sctp,get_peer_addr_info},#{assoc_id=>bad,addr=>A}));
        _->ok
    end,
    ok=socket:close(B),
    ?PROBE(closed_local,socket:socknames(B,0)),
    ?PROBE(closed_peer,socket:peernames(B,0)),
    ?PROBE(closed_peel,socket:peeloff(B,0)),
    ?PROBE(closed_bind,socket:bind(B,[A],add)).
